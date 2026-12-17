import Foundation
@preconcurrency import Photos
@preconcurrency import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import os

private struct UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value
}

private final class PhotoKitRequestState<Value: Sendable>: @unchecked Sendable {
    private struct State {
        var continuation: CheckedContinuation<Value?, Never>?
        var requestID: PHImageRequestID?
        var finished: Bool = false
        var cancelled: Bool = false
    }

    private let lock = OSAllocatedUnfairLock(initialState: State())

    func install(continuation: CheckedContinuation<Value?, Never>) -> Bool {
        lock.withLock { state in
            if state.finished {
                return false
            }
            state.continuation = continuation
            return true
        }
    }

    func setRequestID(_ id: PHImageRequestID) -> Bool {
        lock.withLock { state in
            state.requestID = id
            return state.cancelled
        }
    }

    func finish(with value: Value?) {
        let continuation = lock.withLock { state -> CheckedContinuation<Value?, Never>? in
            guard !state.finished else { return nil }
            state.finished = true
            let cont = state.continuation
            state.continuation = nil
            return cont
        }
        continuation?.resume(returning: value)
    }

    func cancel() -> PHImageRequestID? {
        let (requestID, continuation) = lock.withLock { state -> (PHImageRequestID?, CheckedContinuation<Value?, Never>?) in
            state.cancelled = true
            let reqID = state.requestID
            if state.finished {
                return (reqID, nil)
            }
            state.finished = true
            let cont = state.continuation
            state.continuation = nil
            return (reqID, cont)
        }
        continuation?.resume(returning: nil)
        return requestID
    }
}

private enum CompressionError: LocalizedError {
    case assetNotFound
    case imageDataUnavailable
    case videoAssetUnavailable
    case imageDecodeFailed
    case heicDestinationFailed
    case videoExportSessionFailed
    case videoExportFailed(String)
    case creationFailed
    case cancelled

    var errorDescription: String? {
        switch self {
        case .assetNotFound:
            return "Không tìm thấy tệp trong thư viện Ảnh."
        case .imageDataUnavailable:
            return "Không thể tải dữ liệu gốc của ảnh."
        case .videoAssetUnavailable:
            return "Không thể tải video gốc từ thư viện Ảnh."
        case .imageDecodeFailed:
            return "Không thể giải mã ảnh gốc để nén."
        case .heicDestinationFailed:
            return "Không thể tạo tệp HEIC đầu ra."
        case .videoExportSessionFailed:
            return "Không thể khởi tạo bộ nén video phần cứng."
        case .videoExportFailed(let reason):
            return "Nén video thất bại: \(reason)"
        case .creationFailed:
            return "Không thể lưu bản nén vào thư viện Ảnh."
        case .cancelled:
            return "Đã dừng quá trình nén."
        }
    }
}

public final class MediaCompressionService: MediaCompressing, Sendable {
    public init() {}

    // MARK: - Pure Testable Static Helpers

    public static func shouldAcceptCompressedOutput(
        originalBytes: Int64,
        compressedBytes: Int64,
        minSavingsRatio: Double = 0.15
    ) -> Bool {
        guard originalBytes > 0, compressedBytes > 0, compressedBytes < originalBytes else {
            return false
        }
        let savingsRatio = Double(originalBytes - compressedBytes) / Double(originalBytes)
        return savingsRatio >= minSavingsRatio
    }

    public static func targetDimensions(
        width: Int,
        height: Int,
        maxLongestEdge: Int?
    ) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else {
            return (max(0, width), max(0, height))
        }
        guard let maxEdge = maxLongestEdge, maxEdge > 0 else {
            return (width, height)
        }
        let longest = max(width, height)
        guard longest > maxEdge else {
            return (width, height)
        }

        let scale = Double(maxEdge) / Double(longest)
        if width >= height {
            let scaledHeight = max(1, Int((Double(height) * scale).rounded()))
            return (maxEdge, scaledHeight)
        } else {
            let scaledWidth = max(1, Int((Double(width) * scale).rounded()))
            return (scaledWidth, maxEdge)
        }
    }

    public static func estimatedCompressedBytes(
        for item: PhotoItem,
        preset: CompressionPreset
    ) -> Int64 {
        let original = item.estimatedFileSize
        guard original > 0 else { return 0 }

        let longest = max(item.pixelWidth, item.pixelHeight)

        if item.isVideo {
            let factor: Double
            switch preset {
            case .gentle:
                factor = 0.65
            case .balanced:
                factor = longest > 1920 ? 0.35 : 0.48
            case .compact:
                if longest > 1920 {
                    factor = 0.20
                } else if longest > 1280 {
                    factor = 0.28
                } else {
                    factor = 0.36
                }
            }
            let estimated = Int64((Double(original) * factor).rounded())
            return max(1, min(original, estimated))
        }

        let baseFactor: Double
        switch preset {
        case .gentle:
            baseFactor = 0.68
        case .balanced:
            baseFactor = 0.50
        case .compact:
            baseFactor = 0.36
        }

        let areaScale: Double
        if item.pixelWidth > 0, item.pixelHeight > 0 {
            let target = targetDimensions(
                width: item.pixelWidth,
                height: item.pixelHeight,
                maxLongestEdge: preset.maxPhotoEdge
            )
            let originalPixels = Double(item.pixelWidth) * Double(item.pixelHeight)
            let targetPixels = Double(target.width) * Double(target.height)
            areaScale = pow(min(1.0, max(0.05, targetPixels / originalPixels)), 0.85)
        } else {
            areaScale = 1.0
        }

        let combinedFactor = max(0.12, min(0.92, baseFactor * areaScale))
        let estimated = Int64((Double(original) * combinedFactor).rounded())
        return max(1, min(original, estimated))
    }

    public func estimatedCompressedBytes(for item: PhotoItem, preset: CompressionPreset) -> Int64 {
        Self.estimatedCompressedBytes(for: item, preset: preset)
    }

    // MARK: - Preview Engine

    public func previewCompression(
        assetID: String,
        preset: CompressionPreset
    ) async -> CompressionPreviewResult? {
        if Task.isCancelled { return nil }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else {
            return nil
        }

        switch asset.mediaType {
        case .image:
            guard let originalData = await requestOriginalImageData(for: asset),
                  !originalData.isEmpty
            else {
                return nil
            }
            if Task.isCancelled { return nil }

            let originalBytes = Int64(originalData.count)
            let tempURL = Self.makeTempURL(ext: "heic")
            defer { try? FileManager.default.removeItem(at: tempURL) }

            do {
                try await Self.encodePhotoToHEIC(
                    imageData: originalData,
                    preset: preset,
                    destinationURL: tempURL
                )
                let compressedData = try Data(contentsOf: tempURL)
                let compressedBytes = Int64(compressedData.count)
                let savingsPercent = Self.savingsPercent(originalBytes: originalBytes, compressedBytes: compressedBytes)
                let accepted = Self.shouldAcceptCompressedOutput(
                    originalBytes: originalBytes,
                    compressedBytes: compressedBytes
                )

                return CompressionPreviewResult(
                    assetID: assetID,
                    originalBytes: originalBytes,
                    compressedBytes: compressedBytes,
                    savingsPercent: savingsPercent,
                    previewImageData: compressedData,
                    skippedTooSmall: !accepted,
                    isEstimated: false
                )
            } catch {
                return nil
            }

        case .video:
            let originalBytes = Self.exactFileSize(for: asset) ?? Self.fallbackVideoFileSize(for: asset)
            let syntheticItem = PhotoItem(
                id: assetID,
                creationDate: asset.creationDate,
                modificationDate: asset.modificationDate,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight,
                isVideo: true,
                duration: asset.duration,
                isScreenshot: false,
                isFavorite: asset.isFavorite,
                estimatedFileSize: originalBytes
            )
            let estimatedBytes = Self.estimatedCompressedBytes(for: syntheticItem, preset: preset)
            let savingsPercent = Self.savingsPercent(originalBytes: originalBytes, compressedBytes: estimatedBytes)
            let accepted = Self.shouldAcceptCompressedOutput(
                originalBytes: originalBytes,
                compressedBytes: estimatedBytes
            )

            return CompressionPreviewResult(
                assetID: assetID,
                originalBytes: originalBytes,
                compressedBytes: estimatedBytes,
                savingsPercent: savingsPercent,
                previewImageData: nil,
                skippedTooSmall: !accepted,
                isEstimated: true
            )

        default:
            return nil
        }
    }

    // MARK: - Safe Batch Replace in Apple Photos

    public func compressAndReplaceInPhotos(
        assetIDs: [String],
        preset: CompressionPreset,
        skipLivePhotos: Bool,
        minSavingsRatio: Double,
        progress: @escaping @Sendable (CompressionBatchProgress) -> Void
    ) async -> CompressionBatchResult {
        let total = assetIDs.count
        guard total > 0 else {
            return CompressionBatchResult(
                compressedCount: 0,
                skippedLivePhotos: 0,
                skippedMinimalSavings: 0,
                failedCount: 0,
                bytesBefore: 0,
                bytesAfter: 0,
                replacedOriginalIDs: [],
                newAssetIDs: []
            )
        }

        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: assetIDs, options: nil)
        var assetMap: [String: PHAsset] = [:]
        assetMap.reserveCapacity(fetchResult.count)
        fetchResult.enumerateObjects { asset, _, _ in
            assetMap[asset.localIdentifier] = asset
        }

        var compressedCount = 0
        var skippedLivePhotos = 0
        var skippedMinimalSavings = 0
        var failedCount = 0
        var bytesBefore: Int64 = 0
        var bytesAfter: Int64 = 0
        var replacedOriginalIDs: [String] = []
        var newAssetIDs: [String] = []
        var completed = 0

        for assetID in assetIDs {
            if Task.isCancelled {
                break
            }

            progress(
                CompressionBatchProgress(
                    completed: completed,
                    total: total,
                    currentAssetID: assetID,
                    phase: "Đang xử lý \(completed + 1)/\(total)..."
                )
            )

            guard let asset = assetMap[assetID] else {
                failedCount += 1
                completed += 1
                continue
            }

            if skipLivePhotos && asset.mediaSubtypes.contains(.photoLive) {
                skippedLivePhotos += 1
                completed += 1
                continue
            }

            let outcome = await compressAndReplaceSingleAsset(
                asset,
                preset: preset,
                minSavingsRatio: minSavingsRatio
            )

            switch outcome {
            case .replaced(let originalBytes, let compressedBytes, let newAssetID):
                compressedCount += 1
                bytesBefore += originalBytes
                bytesAfter += compressedBytes
                replacedOriginalIDs.append(assetID)
                newAssetIDs.append(newAssetID)
            case .skippedMinimalSavings:
                skippedMinimalSavings += 1
            case .failed:
                failedCount += 1
            case .cancelled:
                break
            }

            if Task.isCancelled {
                break
            }

            completed += 1
        }

        progress(
            CompressionBatchProgress(
                completed: completed,
                total: total,
                currentAssetID: "",
                phase: Task.isCancelled ? "Đã dừng nén" : "Hoàn tất nén \(compressedCount)/\(total) mục"
            )
        )

        return CompressionBatchResult(
            compressedCount: compressedCount,
            skippedLivePhotos: skippedLivePhotos,
            skippedMinimalSavings: skippedMinimalSavings,
            failedCount: failedCount,
            bytesBefore: bytesBefore,
            bytesAfter: bytesAfter,
            replacedOriginalIDs: replacedOriginalIDs,
            newAssetIDs: newAssetIDs
        )
    }

    private enum SingleAssetOutcome {
        case replaced(originalBytes: Int64, compressedBytes: Int64, newAssetID: String)
        case skippedMinimalSavings
        case failed
        case cancelled
    }

    private func compressAndReplaceSingleAsset(
        _ originalAsset: PHAsset,
        preset: CompressionPreset,
        minSavingsRatio: Double
    ) async -> SingleAssetOutcome {
        if Task.isCancelled { return .cancelled }

        let isVideo: Bool
        let originalBytes: Int64
        let tempURL: URL

        switch originalAsset.mediaType {
        case .image:
            isVideo = false
            guard let imageData = await requestOriginalImageData(for: originalAsset),
                  !imageData.isEmpty
            else {
                return Task.isCancelled ? .cancelled : .failed
            }
            if Task.isCancelled { return .cancelled }

            originalBytes = Int64(imageData.count)
            tempURL = Self.makeTempURL(ext: "heic")
            do {
                try await Self.encodePhotoToHEIC(
                    imageData: imageData,
                    preset: preset,
                    destinationURL: tempURL
                )
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
                return Task.isCancelled ? .cancelled : .failed
            }

        case .video:
            isVideo = true
            guard let avAssetBox = await requestAVAsset(for: originalAsset) else {
                return Task.isCancelled ? .cancelled : .failed
            }
            if Task.isCancelled { return .cancelled }

            let avAsset = avAssetBox.value
            let exactOriginal = Self.exactFileSize(for: originalAsset)
                ?? (avAsset as? AVURLAsset).flatMap { Self.fileSize(at: $0.url) }
                ?? Self.fallbackVideoFileSize(for: originalAsset)
            originalBytes = exactOriginal

            do {
                tempURL = try await Self.exportVideoToTempFile(avAsset: avAsset, preset: preset)
            } catch is CancellationError {
                return .cancelled
            } catch CompressionError.cancelled {
                return .cancelled
            } catch {
                return Task.isCancelled ? .cancelled : .failed
            }

        default:
            return .failed
        }

        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }

        if Task.isCancelled {
            return .cancelled
        }

        guard let compressedBytes = Self.fileSize(at: tempURL), compressedBytes > 0 else {
            return .failed
        }

        guard Self.shouldAcceptCompressedOutput(
            originalBytes: originalBytes,
            compressedBytes: compressedBytes,
            minSavingsRatio: minSavingsRatio
        ) else {
            return .skippedMinimalSavings
        }

        // Atomic 2-step PhotoKit replacement (ZERO data loss risk):
        // Step 0: Find all mutable user albums containing the original asset BEFORE replacing.
        let containingAlbums = Self.mutableUserAlbums(containing: originalAsset)
        let originalCreationDate = originalAsset.creationDate
        let originalLocation = originalAsset.location
        let originalIsFavorite = originalAsset.isFavorite

        // Step 1: Create compressed asset preserving metadata & user album memberships.
        let createdAssetIDLock = OSAllocatedUnfairLock<String?>(initialState: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let creationRequest = PHAssetCreationRequest.forAsset()
                let resourceType: PHAssetResourceType = isVideo ? .video : .photo
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = false
                creationRequest.addResource(with: resourceType, fileURL: tempURL, options: options)
                creationRequest.creationDate = originalCreationDate
                creationRequest.location = originalLocation
                creationRequest.isFavorite = originalIsFavorite

                if let placeholder = creationRequest.placeholderForCreatedAsset {
                    createdAssetIDLock.withLock { $0 = placeholder.localIdentifier }
                    for album in containingAlbums {
                        PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
                    }
                }
            }
        } catch {
            // Creation failed -> DO NOT touch the original asset!
            return .failed
        }

        guard let newAssetID = createdAssetIDLock.withLock({ $0 }), !newAssetID.isEmpty else {
            return .failed
        }

        // Step 2 (ONLY if Step 1 succeeded): Move heavy original to Apple Photos Recently Deleted (30 days).
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets([originalAsset] as NSArray)
            }
        } catch {
            // Original was not deleted (e.g., user declined deletion prompt); report failure without data loss.
            return .failed
        }

        return .replaced(
            originalBytes: originalBytes,
            compressedBytes: compressedBytes,
            newAssetID: newAssetID
        )
    }

    // MARK: - Hardware-Accelerated Photo Compression (ImageIO -> HEIC)

    private static func encodePhotoToHEIC(
        imageData: Data,
        preset: CompressionPreset,
        destinationURL: URL
    ) async throws {
        try await Task.detached(priority: .utility) {
            try autoreleasepool {
                guard !Task.isCancelled else {
                    throw CompressionError.cancelled
                }
                guard let source = CGImageSourceCreateWithData(imageData as CFData, nil) else {
                    throw CompressionError.imageDecodeFailed
                }

                let rawProperties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]) ?? [:]
                let rawWidth = (rawProperties[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
                let rawHeight = (rawProperties[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0

                let outputImage: CGImage
                var destinationProperties = rawProperties

                let needsResize: Bool
                let resizeMaxEdge: Int?
                if let maxEdge = preset.maxPhotoEdge, maxEdge > 0 {
                    if rawWidth > 0 && rawHeight > 0 {
                        let target = targetDimensions(width: rawWidth, height: rawHeight, maxLongestEdge: maxEdge)
                        needsResize = target.width < rawWidth || target.height < rawHeight
                        resizeMaxEdge = max(target.width, target.height)
                    } else {
                        needsResize = true
                        resizeMaxEdge = maxEdge
                    }
                } else {
                    needsResize = false
                    resizeMaxEdge = nil
                }

                if needsResize, let maxEdge = resizeMaxEdge {
                    let thumbnailOptions: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: maxEdge,
                        kCGImageSourceShouldCacheImmediately: true
                    ]
                    guard let resized = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
                        throw CompressionError.imageDecodeFailed
                    }
                    outputImage = resized

                    // Orientation was baked into pixels by kCGImageSourceCreateThumbnailWithTransform = true.
                    destinationProperties[kCGImagePropertyOrientation as String] = 1
                    destinationProperties.removeValue(forKey: kCGImagePropertyPixelWidth as String)
                    destinationProperties.removeValue(forKey: kCGImagePropertyPixelHeight as String)

                    if var tiff = destinationProperties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
                        tiff[kCGImagePropertyTIFFOrientation as String] = 1
                        destinationProperties[kCGImagePropertyTIFFDictionary as String] = tiff
                    }
                    if var exif = destinationProperties[kCGImagePropertyExifDictionary as String] as? [String: Any] {
                        exif[kCGImagePropertyExifPixelXDimension as String] = resized.width
                        exif[kCGImagePropertyExifPixelYDimension as String] = resized.height
                        destinationProperties[kCGImagePropertyExifDictionary as String] = exif
                    }
                } else {
                    guard let fullImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                        throw CompressionError.imageDecodeFailed
                    }
                    outputImage = fullImage
                }

                guard !Task.isCancelled else {
                    throw CompressionError.cancelled
                }

                destinationProperties[kCGImageDestinationLossyCompressionQuality as String] = preset.heicQuality

                guard let destination = CGImageDestinationCreateWithURL(
                    destinationURL as CFURL,
                    UTType.heic.identifier as CFString,
                    1,
                    nil
                ) else {
                    throw CompressionError.heicDestinationFailed
                }

                CGImageDestinationAddImage(destination, outputImage, destinationProperties as CFDictionary)
                guard CGImageDestinationFinalize(destination) else {
                    throw CompressionError.heicDestinationFailed
                }
            }
        }.value
    }

    // MARK: - Hardware-Accelerated Video Compression (AVAssetExportSession -> HEVC)

    private static func exportVideoToTempFile(
        avAsset: AVAsset,
        preset: CompressionPreset
    ) async throws -> URL {
        guard !Task.isCancelled else {
            throw CompressionError.cancelled
        }

        let candidatePresets: [String]
        switch preset {
        case .gentle:
            candidatePresets = [
                AVAssetExportPresetHEVCHighestQuality,
                AVAssetExportPresetHighestQuality
            ]
        case .balanced:
            candidatePresets = [
                AVAssetExportPresetHEVC1920x1080,
                AVAssetExportPreset1920x1080
            ]
        case .compact:
            candidatePresets = [
                AVAssetExportPreset1280x720,
                AVAssetExportPresetMediumQuality
            ]
        }

        let candidateFileTypes: [(type: AVFileType, ext: String)] = [
            (.mp4, "mp4"),
            (.mov, "mov")
        ]

        var selectedPreset: String?
        var selectedFileType: (type: AVFileType, ext: String)?

        outer: for exportPreset in candidatePresets {
            for candidate in candidateFileTypes {
                if await AVAssetExportSession.compatibility(
                    ofExportPreset: exportPreset,
                    with: avAsset,
                    outputFileType: candidate.type
                ) {
                    selectedPreset = exportPreset
                    selectedFileType = candidate
                    break outer
                }
            }
        }

        guard let exportPreset = selectedPreset,
              let fileTypeInfo = selectedFileType,
              let exportSession = AVAssetExportSession(asset: avAsset, presetName: exportPreset)
        else {
            throw CompressionError.videoExportSessionFailed
        }

        let tempURL = makeTempURL(ext: fileTypeInfo.ext)
        exportSession.shouldOptimizeForNetworkUse = true
        let sessionBox = UncheckedSendableBox(value: exportSession)

        do {
            try await withTaskCancellationHandler {
                try await sessionBox.value.export(to: tempURL, as: fileTypeInfo.type)
            } onCancel: {
                sessionBox.value.cancelExport()
            }
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: tempURL)
                throw CompressionError.cancelled
            }
            return tempURL
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            if Task.isCancelled || error is CancellationError {
                throw CompressionError.cancelled
            }
            throw CompressionError.videoExportFailed(error.localizedDescription)
        }
    }

    // MARK: - PhotoKit Async Loaders (Single-Resume Continuation Guards)

    private func requestOriginalImageData(for asset: PHAsset) async -> Data? {
        if Task.isCancelled { return nil }
        let state = PhotoKitRequestState<Data>()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                guard state.install(continuation: continuation) else {
                    continuation.resume(returning: nil)
                    return
                }

                let options = PHImageRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.version = .current
                options.isNetworkAccessAllowed = true
                options.isSynchronous = false

                let requestID = PHImageManager.default().requestImageDataAndOrientation(
                    for: asset,
                    options: options
                ) { data, _, _, info in
                    let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                    let hasError = info?[PHImageErrorKey] != nil
                    if isCancelled || hasError {
                        state.finish(with: nil)
                    } else {
                        state.finish(with: data)
                    }
                }

                if state.setRequestID(requestID) {
                    PHImageManager.default().cancelImageRequest(requestID)
                }
            }
        } onCancel: {
            if let requestID = state.cancel() {
                PHImageManager.default().cancelImageRequest(requestID)
            }
        }
    }

    private func requestAVAsset(for asset: PHAsset) async -> UncheckedSendableBox<AVAsset>? {
        if Task.isCancelled { return nil }
        let state = PhotoKitRequestState<UncheckedSendableBox<AVAsset>>()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<UncheckedSendableBox<AVAsset>?, Never>) in
                guard state.install(continuation: continuation) else {
                    continuation.resume(returning: nil)
                    return
                }

                let options = PHVideoRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.version = .current
                options.isNetworkAccessAllowed = true

                let requestID = PHImageManager.default().requestAVAsset(
                    forVideo: asset,
                    options: options
                ) { avAsset, _, info in
                    let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                    let hasError = info?[PHImageErrorKey] != nil
                    if isCancelled || hasError {
                        state.finish(with: nil)
                    } else if let avAsset {
                        state.finish(with: UncheckedSendableBox(value: avAsset))
                    } else {
                        state.finish(with: nil)
                    }
                }

                if state.setRequestID(requestID) {
                    PHImageManager.default().cancelImageRequest(requestID)
                }
            }
        } onCancel: {
            if let requestID = state.cancel() {
                PHImageManager.default().cancelImageRequest(requestID)
            }
        }
    }

    // MARK: - Helpers

    private static func mutableUserAlbums(containing asset: PHAsset) -> [PHAssetCollection] {
        var albums: [PHAssetCollection] = []
        let collections = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
        collections.enumerateObjects { collection, _, _ in
            if collection.canPerform(.addContent) {
                albums.append(collection)
            }
        }
        return albums
    }

    private static func makeTempURL(ext: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("macphotosclean-compress-\(UUID().uuidString)")
            .appendingPathExtension(ext)
    }

    private static func fileSize(at url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber
        else {
            return nil
        }
        return size.int64Value
    }

    private static func exactFileSize(for asset: PHAsset) -> Int64? {
        let resources = PHAssetResource.assetResources(for: asset)
        let preferredTypes: [PHAssetResourceType] = asset.mediaType == .video
            ? [.fullSizeVideo, .video]
            : [.fullSizePhoto, .photo]

        guard let primary = preferredTypes.lazy.compactMap({ type in
            resources.first(where: { $0.type == type })
        }).first ?? resources.first else {
            return nil
        }

        if let size = primary.value(forKey: "fileSize") as? Int64, size > 0 {
            return size
        }
        if let number = primary.value(forKey: "fileSize") as? NSNumber, number.int64Value > 0 {
            return number.int64Value
        }
        return nil
    }

    private static func fallbackVideoFileSize(for asset: PHAsset) -> Int64 {
        let seconds = max(asset.duration, 1.0)
        let pixels = max(asset.pixelWidth * asset.pixelHeight, 1280 * 720)
        let bytesPerSecond: Double = pixels >= 3840 * 2160 ? 5_000_000 : 1_800_000
        return Int64(seconds * bytesPerSecond)
    }

    private static func savingsPercent(originalBytes: Int64, compressedBytes: Int64) -> Double {
        guard originalBytes > 0 else { return 0 }
        return max(0, (Double(originalBytes - compressedBytes) / Double(originalBytes)) * 100.0)
    }
}
