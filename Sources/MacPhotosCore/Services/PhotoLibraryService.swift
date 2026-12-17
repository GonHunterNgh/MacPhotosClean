import Foundation
@preconcurrency import AppKit
@preconcurrency import Photos
import CoreGraphics
import UniformTypeIdentifiers
import os

public enum PhotoLibraryError: LocalizedError, Sendable {
    case albumNotFound(String)
    case assetNotFound(String)
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .albumNotFound(let title):
            return "Không tìm thấy album \"\(title)\"."
        case .assetNotFound(let id):
            return "Không tìm thấy ảnh với mã \(id)."
        case .exportFailed(let reason):
            return "Xuất ảnh thất bại: \(reason)"
        }
    }
}

private final class PhotoLibraryChangeObserverProxy: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let onChange: @Sendable () -> Void

    init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        onChange()
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: false)

    func claim() -> Bool {
        lock.withLock { claimed in
            if claimed { return false }
            claimed = true
            return true
        }
    }
}

private final class ImageRequestState: @unchecked Sendable {
    private struct State {
        var continuation: CheckedContinuation<NSImage?, Never>?
        var requestID: PHImageRequestID?
        var finished: Bool = false
        var cancelled: Bool = false
    }

    private let lock = OSAllocatedUnfairLock(initialState: State())

    func install(continuation: CheckedContinuation<NSImage?, Never>) -> Bool {
        lock.withLock { state in
            if state.finished {
                return false
            }
            state.continuation = continuation
            return true
        }
    }

    /// Returns `true` ONLY when cancelled before `requestID` was stored (never on synchronous cache hits).
    func setRequestID(_ id: PHImageRequestID) -> Bool {
        lock.withLock { state in
            state.requestID = id
            return state.cancelled
        }
    }

    func finish(with image: NSImage?) {
        let continuation = lock.withLock { state -> CheckedContinuation<NSImage?, Never>? in
            guard !state.finished else { return nil }
            state.finished = true
            let cont = state.continuation
            state.continuation = nil
            return cont
        }
        continuation?.resume(returning: image)
    }

    func cancel() -> PHImageRequestID? {
        let (requestID, continuation) = lock.withLock { state -> (PHImageRequestID?, CheckedContinuation<NSImage?, Never>?) in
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

/// Bounded concurrency gate for thumbnail decoding (max 8 concurrent PhotoKit requests)
/// with immediate cancellation support for fast scrolling.
private actor ThumbnailConcurrencyGate {
    private let maxConcurrent: Int
    private var activeCount: Int = 0
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    init(maxConcurrent: Int = 8) {
        self.maxConcurrent = max(1, maxConcurrent)
    }

    func acquire() async -> Bool {
        if Task.isCancelled { return false }
        if activeCount < maxConcurrent {
            activeCount += 1
            return true
        }

        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                    return
                }
                if activeCount < maxConcurrent {
                    activeCount += 1
                    continuation.resume(returning: true)
                    return
                }
                waiters.append((waiterID, continuation))
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterID) }
        }
    }

    func release() {
        while !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.continuation.resume(returning: true)
            return
        }
        activeCount = max(0, activeCount - 1)
    }

    private func cancelWaiter(id: UUID) {
        if let index = waiters.firstIndex(where: { $0.id == id }) {
            let removed = waiters.remove(at: index)
            removed.continuation.resume(returning: false)
        }
    }
}

public final class PhotoLibraryService: PhotoLibraryProviding, @unchecked Sendable {
    private let imageManager: PHCachingImageManager
    private let assetCache = OSAllocatedUnfairLock<[String: PHAsset]>(initialState: [:])
    private let thumbnailGate = ThumbnailConcurrencyGate(maxConcurrent: 8)

    public init() {
        self.imageManager = PHCachingImageManager()
    }

    // MARK: - RAM PHAsset Resolution Cache

    private func resolveAsset(id: String) -> PHAsset? {
        if let cached = assetCache.withLock({ $0[id] }) {
            return cached
        }
        guard let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            return nil
        }
        assetCache.withLock { $0[id] = fetched }
        return fetched
    }

    private func cacheAssets(_ map: [String: PHAsset]) {
        guard !map.isEmpty else { return }
        assetCache.withLock { cache in
            for (key, value) in map {
                cache[key] = value
            }
        }
    }

    private func evictAssets(ids: [String]) {
        guard !ids.isEmpty else { return }
        assetCache.withLock { cache in
            for id in ids {
                cache.removeValue(forKey: id)
            }
        }
    }

    // MARK: - Authorization

    public func authorizationStatus() -> PhotoAuthStatus {
        Self.mapAuthStatus(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    public func requestAuthorization() async -> PhotoAuthStatus {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return Self.mapAuthStatus(status)
    }

    private static func mapAuthStatus(_ status: PHAuthorizationStatus) -> PhotoAuthStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .limited: return .limited
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }

    // MARK: - Fetching Albums & Empty Albums

    public func fetchAlbums() async -> [AlbumInfo] {
        await Task.detached(priority: .userInitiated) {
            var results: [AlbumInfo] = []
            let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
            collections.enumerateObjects { collection, _, _ in
                let count = PHAsset.fetchAssets(in: collection, options: nil).count
                guard count > 0 else { return }
                let title = (collection.localizedTitle?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { $0.isEmpty ? nil : $0 } ?? "Không tên"
                results.append(AlbumInfo(id: collection.localIdentifier, title: title, count: count))
            }
            results.sort { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            return results
        }.value
    }

    public func fetchEmptyAlbums() async -> [AlbumInfo] {
        await Task.detached(priority: .userInitiated) {
            var results: [AlbumInfo] = []
            let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            collections.enumerateObjects { collection, _, _ in
                let count = PHAsset.fetchAssets(in: collection, options: nil).count
                guard count == 0 else { return }
                let title = (collection.localizedTitle?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { $0.isEmpty ? nil : $0 } ?? "Không tên"
                results.append(AlbumInfo(id: collection.localIdentifier, title: title, count: 0))
            }
            results.sort { lhs, rhs in
                lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            return results
        }.value
    }

    public func deleteEmptyAlbums(ids: [String]) async throws -> Int {
        guard !ids.isEmpty else { return 0 }
        let fetched = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: ids, options: nil)
        var confirmedEmpty: [PHAssetCollection] = []
        fetched.enumerateObjects { collection, _, _ in
            guard collection.assetCollectionType == .album else { return }
            let count = PHAsset.fetchAssets(in: collection, options: nil).count
            if count == 0 {
                confirmedEmpty.append(collection)
            }
        }
        guard !confirmedEmpty.isEmpty else { return 0 }

        let toDelete = confirmedEmpty
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.deleteAssetCollections(toDelete as NSArray)
        }
        return toDelete.count
    }

    // MARK: - Fetching Assets & On-Demand Exact File Sizes

    public func fetchAssets(scope: ScanScope) async -> [PhotoItem] {
        await Task.detached(priority: .userInitiated) { [weak self] in
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]

            let fetchResult: PHFetchResult<PHAsset>
            switch scope {
            case .lastDays(let days):
                let clampedDays = max(1, days)
                let startDate = Calendar.current.date(byAdding: .day, value: -clampedDays, to: Date()) ?? Date()
                options.predicate = NSPredicate(format: "creationDate >= %@", startDate as NSDate)
                fetchResult = PHAsset.fetchAssets(with: options)
            case .allPhotos:
                fetchResult = PHAsset.fetchAssets(with: options)
            case .dateRange(let start, let end):
                options.predicate = NSPredicate(
                    format: "creationDate >= %@ AND creationDate <= %@",
                    start as NSDate,
                    end as NSDate
                )
                fetchResult = PHAsset.fetchAssets(with: options)
            case .album(let id, _):
                guard let collection = PHAssetCollection.fetchAssetCollections(
                    withLocalIdentifiers: [id],
                    options: nil
                ).firstObject else {
                    return []
                }
                fetchResult = PHAsset.fetchAssets(in: collection, options: options)
            case .folder:
                // External folders are scanned directly by FolderScannerService
                return []
            }

            // O(1) smart-album lookup for RAW asset IDs (zero per-asset XPC overhead!)
            var rawAssetIDs = Set<String>()
            if let rawCollection = PHAssetCollection.fetchAssetCollections(
                with: .smartAlbum,
                subtype: .smartAlbumRAW,
                options: nil
            ).firstObject {
                let rawResult = PHAsset.fetchAssets(in: rawCollection, options: nil)
                rawAssetIDs.reserveCapacity(rawResult.count)
                rawResult.enumerateObjects { asset, _, _ in
                    rawAssetIDs.insert(asset.localIdentifier)
                }
            }

            let totalCount = fetchResult.count
            var items: [PhotoItem] = []
            items.reserveCapacity(totalCount)
            var fetchedAssetMap: [String: PHAsset] = [:]
            fetchedAssetMap.reserveCapacity(totalCount)

            fetchResult.enumerateObjects { asset, _, _ in
                autoreleasepool {
                    let isVideo = asset.mediaType == .video
                    let isScreenshot = asset.mediaSubtypes.contains(.photoScreenshot)
                    let isLivePhoto = asset.mediaSubtypes.contains(.photoLive)
                    let isRAW = rawAssetIDs.contains(asset.localIdentifier)

                    // Only query PHAssetResource for videos here; photos use instant pixel-based estimate
                    // (exact photo sizes are loaded on-demand via fetchExactFileSizes for Compression tab).
                    let fileSize: Int64
                    if isVideo {
                        fileSize = Self.exactFileSize(for: asset) ?? Self.estimatedFileSize(for: asset)
                    } else {
                        fileSize = Self.estimatedFileSize(for: asset)
                    }

                    fetchedAssetMap[asset.localIdentifier] = asset
                    items.append(
                        PhotoItem(
                            id: asset.localIdentifier,
                            creationDate: asset.creationDate,
                            modificationDate: asset.modificationDate,
                            pixelWidth: asset.pixelWidth,
                            pixelHeight: asset.pixelHeight,
                            isVideo: isVideo,
                            duration: asset.duration,
                            isScreenshot: isScreenshot,
                            isFavorite: asset.isFavorite,
                            estimatedFileSize: fileSize,
                            categories: isVideo ? [.video] : [],
                            isLivePhoto: isLivePhoto,
                            isRAW: isRAW
                        )
                    )
                }
            }

            self?.cacheAssets(fetchedAssetMap)
            return items
        }.value
    }

    public func fetchExactFileSizes(ids: [String]) async -> [String: Int64] {
        guard !ids.isEmpty else { return [:] }
        return await Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return [:] }
            let (cachedResolved, missingIDs): ([String: PHAsset], [String]) = self.assetCache.withLock { cache in
                var found: [String: PHAsset] = [:]
                var missing: [String] = []
                for id in ids {
                    if let asset = cache[id] {
                        found[id] = asset
                    } else {
                        missing.append(id)
                    }
                }
                return (found, missing)
            }
            var resolved = cachedResolved

            if !missingIDs.isEmpty {
                let fetched = PHAsset.fetchAssets(withLocalIdentifiers: missingIDs, options: nil)
                var newlyCached: [String: PHAsset] = [:]
                fetched.enumerateObjects { asset, _, _ in
                    resolved[asset.localIdentifier] = asset
                    newlyCached[asset.localIdentifier] = asset
                }
                self.cacheAssets(newlyCached)
            }

            var sizes: [String: Int64] = [:]
            sizes.reserveCapacity(resolved.count)

            for id in ids {
                if Task.isCancelled { break }
                guard let asset = resolved[id] else { continue }
                autoreleasepool {
                    sizes[id] = Self.exactFileSize(for: asset) ?? Self.estimatedFileSize(for: asset)
                }
            }

            return sizes
        }.value
    }

    private static func exactFileSize(for asset: PHAsset) -> Int64? {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let primary = resources.first(where: {
            $0.type == .photo || $0.type == .fullSizePhoto || $0.type == .video || $0.type == .fullSizeVideo
        }) ?? resources.first else {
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

    private static func estimatedFileSize(for asset: PHAsset) -> Int64 {
        if asset.mediaType == .video {
            let seconds = max(asset.duration, 1.0)
            let pixels = max(asset.pixelWidth * asset.pixelHeight, 1280 * 720)
            let bytesPerSecond: Double = pixels >= 3840 * 2160 ? 5_000_000 : 1_800_000
            return Int64(seconds * bytesPerSecond)
        }
        let pixels = Int64(max(asset.pixelWidth, 0)) * Int64(max(asset.pixelHeight, 0))
        if pixels > 0 {
            return max(150_000, pixels / 3)
        }
        return 1_500_000
    }

    // MARK: - Image Loading

    public func loadThumbnail(assetID: String, targetSize: CGSize) async -> NSImage? {
        guard await thumbnailGate.acquire() else { return nil }
        let image = await requestImage(
            assetID: assetID,
            targetSize: targetSize,
            contentMode: .aspectFill,
            resizeMode: .fast
        )
        await thumbnailGate.release()
        return image
    }

    public func startCachingThumbnails(assetIDs: [String], targetSize: CGSize) {
        guard !assetIDs.isEmpty else { return }
        let assets: [PHAsset] = assetCache.withLock { cache in
            assetIDs.compactMap { cache[$0] }
        }
        guard !assets.isEmpty else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        imageManager.startCachingImages(for: assets, targetSize: targetSize, contentMode: .aspectFill, options: options)
    }

    public func stopCachingThumbnails(assetIDs: [String], targetSize: CGSize) {
        guard !assetIDs.isEmpty else { return }
        let assets: [PHAsset] = assetCache.withLock { cache in
            assetIDs.compactMap { cache[$0] }
        }
        guard !assets.isEmpty else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        imageManager.stopCachingImages(for: assets, targetSize: targetSize, contentMode: .aspectFill, options: options)
    }

    public func loadFullImage(assetID: String, maxDimension: CGFloat) async -> NSImage? {
        let dimension = max(64, maxDimension)
        return await requestImage(
            assetID: assetID,
            targetSize: CGSize(width: dimension, height: dimension),
            contentMode: .aspectFit,
            resizeMode: .exact
        )
    }

    public func loadCGImage(assetID: String, targetSize: CGSize) async -> CGImage? {
        let maxRequestedDimension = max(targetSize.width, targetSize.height)
        let resizeMode: PHImageRequestOptionsResizeMode = maxRequestedDimension <= 768 ? .fast : .exact

        guard let nsImage = await requestImage(
            assetID: assetID,
            targetSize: targetSize,
            contentMode: .aspectFit,
            resizeMode: resizeMode
        ) else {
            return nil
        }

        return autoreleasepool {
            let sourceCG: CGImage?
            if let cg = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                sourceCG = cg
            } else {
                let width = max(1, Int(nsImage.size.width))
                let height = max(1, Int(nsImage.size.height))
                sourceCG = Self.renderNSImageToCGImage(nsImage, width: width, height: height)
            }

            guard let cg = sourceCG else { return nil }

            // Safety cap: if PhotoKit fell back to a huge full-res image for a small analysis request, downscale immediately
            let maxAllowed = max(Int((maxRequestedDimension * 2.0).rounded()), 1280)
            let longestSide = max(cg.width, cg.height)
            if maxRequestedDimension <= 768 && longestSide > maxAllowed && maxRequestedDimension > 0 {
                let scale = maxRequestedDimension / CGFloat(longestSide)
                let dstW = max(1, Int((CGFloat(cg.width) * scale).rounded()))
                let dstH = max(1, Int((CGFloat(cg.height) * scale).rounded()))
                return Self.downscaleCGImage(cg, width: dstW, height: dstH) ?? cg
            }

            return cg
        }
    }

    private static func renderNSImageToCGImage(_ nsImage: NSImage, width: Int, height: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }
        let graphicsContext = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext
        nsImage.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    private static func downscaleCGImage(_ cgImage: CGImage, width: Int, height: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private func requestImage(
        assetID: String,
        targetSize: CGSize,
        contentMode: PHImageContentMode,
        resizeMode: PHImageRequestOptionsResizeMode
    ) async -> NSImage? {
        if Task.isCancelled { return nil }
        guard let asset = resolveAsset(id: assetID) else {
            return nil
        }

        let state = ImageRequestState()
        let manager = self.imageManager

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<NSImage?, Never>) in
                guard state.install(continuation: continuation) else {
                    continuation.resume(returning: nil)
                    return
                }

                let options = PHImageRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.resizeMode = resizeMode
                options.isNetworkAccessAllowed = true
                options.isSynchronous = false

                let requestID = manager.requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: contentMode,
                    options: options
                ) { image, info in
                    let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                    let hasError = info?[PHImageErrorKey] != nil

                    if isDegraded && !isCancelled && !hasError {
                        return
                    }

                    state.finish(with: isCancelled ? nil : image)
                }

                if state.setRequestID(requestID) {
                    manager.cancelImageRequest(requestID)
                }
            }
        } onCancel: {
            if let requestID = state.cancel() {
                manager.cancelImageRequest(requestID)
            }
        }
    }

    // MARK: - Safe Deletion & Metadata Merge

    public func deleteAssets(ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else { return }

        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
        evictAssets(ids: ids)
    }

    public func mergeMetadata(from sourceIDs: [String], into targetID: String) async throws {
        let filteredSourceIDs = sourceIDs.filter { $0 != targetID }
        guard !filteredSourceIDs.isEmpty else { return }
        guard let targetAsset = resolveAsset(id: targetID) else { return }

        let sourceFetch = PHAsset.fetchAssets(withLocalIdentifiers: filteredSourceIDs, options: nil)
        var sourceAssets: [PHAsset] = []
        sourceAssets.reserveCapacity(sourceFetch.count)
        sourceFetch.enumerateObjects { asset, _, _ in
            sourceAssets.append(asset)
        }
        guard !sourceAssets.isEmpty else { return }

        let shouldMarkFavorite = !targetAsset.isFavorite && sourceAssets.contains(where: \.isFavorite)

        // Collect all mutable user albums containing any source asset
        var albumsByID: [String: PHAssetCollection] = [:]
        for source in sourceAssets {
            let containing = PHAssetCollection.fetchAssetCollectionsContaining(
                source,
                with: .album,
                options: nil
            )
            containing.enumerateObjects { collection, _, _ in
                if collection.canPerform(.addContent) {
                    albumsByID[collection.localIdentifier] = collection
                }
            }
        }
        let targetAlbums = Array(albumsByID.values)

        guard shouldMarkFavorite || !targetAlbums.isEmpty else { return }

        try await PHPhotoLibrary.shared().performChanges {
            if shouldMarkFavorite {
                let assetRequest = PHAssetChangeRequest(for: targetAsset)
                assetRequest.isFavorite = true
            }
            for album in targetAlbums {
                PHAssetCollectionChangeRequest(for: album)?.addAssets([targetAsset] as NSArray)
            }
        }
    }

    public func observeLibraryChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let proxy = PhotoLibraryChangeObserverProxy {
                continuation.yield(())
            }
            PHPhotoLibrary.shared().register(proxy)
            continuation.onTermination = { _ in
                PHPhotoLibrary.shared().unregisterChangeObserver(proxy)
            }
        }
    }

    // MARK: - Curated Album Management

    public func addAssetsToAlbum(ids: [String], albumTitle: String) async throws {
        guard !ids.isEmpty else { return }
        let trimmedTitle = albumTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetTitle = trimmedTitle.isEmpty ? "Best Moments" : trimmedTitle
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else { return }

        let existingAlbum = findAlbum(named: targetTitle)
        try await PHPhotoLibrary.shared().performChanges {
            if let collection = existingAlbum {
                PHAssetCollectionChangeRequest(for: collection)?.addAssets(assets)
            } else {
                let createRequest = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: targetTitle)
                createRequest.addAssets(assets)
            }
        }
    }

    public func removeAssetsFromAlbum(ids: [String], albumTitle: String) async throws {
        guard !ids.isEmpty else { return }
        guard let collection = findAlbum(named: albumTitle) else { return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else { return }

        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: collection)?.removeAssets(assets)
        }
    }

    public func fetchAssetIDs(inAlbumTitle: String) async -> Set<String> {
        await Task.detached(priority: .userInitiated) { [weak self] in
            guard let self, let collection = self.findAlbum(named: inAlbumTitle) else {
                return Set<String>()
            }
            var ids = Set<String>()
            var cachedMap: [String: PHAsset] = [:]
            let fetchResult = PHAsset.fetchAssets(in: collection, options: nil)
            ids.reserveCapacity(fetchResult.count)
            cachedMap.reserveCapacity(fetchResult.count)
            fetchResult.enumerateObjects { asset, _, _ in
                ids.insert(asset.localIdentifier)
                cachedMap[asset.localIdentifier] = asset
            }
            self.cacheAssets(cachedMap)
            return ids
        }.value
    }

    private func findAlbum(named title: String) -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localizedTitle == %@", title)
        let result = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .albumRegular,
            options: options
        )
        return result.firstObject
    }

    // MARK: - Full-Resolution Export

    public func exportAssets(ids: [String], to directory: URL) async throws -> [URL] {
        guard !ids.isEmpty else { return [] }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var assetMap: [String: PHAsset] = [:]
        fetchResult.enumerateObjects { asset, _, _ in
            assetMap[asset.localIdentifier] = asset
        }

        var exportedURLs: [URL] = []
        exportedURLs.reserveCapacity(ids.count)

        for id in ids {
            if Task.isCancelled { break }
            guard let asset = assetMap[id] else { continue }
            let url = try await exportSingleAsset(asset, to: directory, preferredFilenameOverride: nil)
            exportedURLs.append(url)
        }

        return exportedURLs
    }

    public func exportNumberedPhotos(photos: [PhotoItem], to directory: URL) async throws -> [URL] {
        guard !photos.isEmpty else { return [] }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let ids = photos.map(\.id)
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var assetMap: [String: PHAsset] = [:]
        fetchResult.enumerateObjects { asset, _, _ in
            assetMap[asset.localIdentifier] = asset
        }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"

        var exportedURLs: [URL] = []
        exportedURLs.reserveCapacity(photos.count)

        for (index, photo) in photos.enumerated() {
            if Task.isCancelled { break }
            guard let asset = assetMap[photo.id] else { continue }
            let seq = String(format: "%03d", index + 1)
            let datePart = (photo.creationDate ?? asset.creationDate).map { dateFormatter.string(from: $0) } ?? "undated"
            let stem = "\(seq)_\(datePart)"
            let url = try await exportSingleAsset(asset, to: directory, preferredFilenameOverride: stem)
            exportedURLs.append(url)
        }

        return exportedURLs
    }

    private func exportSingleAsset(_ asset: PHAsset, to directory: URL, preferredFilenameOverride: String?) async throws -> URL {
        let resources = PHAssetResource.assetResources(for: asset)
        let preferredTypes: [PHAssetResourceType] = asset.mediaType == .video
            ? [.fullSizeVideo, .video]
            : [.fullSizePhoto, .photo]

        if let resource = preferredTypes.lazy.compactMap({ type in
            resources.first(where: { $0.type == type })
        }).first ?? resources.first {
            let safeName: String
            if let overrideStem = preferredFilenameOverride {
                let rawExt = (resource.originalFilename as NSString).pathExtension.lowercased()
                let ext = rawExt.isEmpty ? (asset.mediaType == .video ? "mov" : "jpg") : rawExt
                safeName = Self.sanitizedFilename("\(overrideStem).\(ext)", fallbackBase: "\(overrideStem).jpg")
            } else {
                safeName = Self.sanitizedFilename(resource.originalFilename, fallbackBase: asset.localIdentifier)
            }
            let destination = Self.uniqueDestinationURL(in: directory, preferredFilename: safeName)

            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true

            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let once = OnceFlag()
                PHAssetResourceManager.default().writeData(for: resource, toFile: destination, options: options) { error in
                    guard once.claim() else { return }
                    if let error {
                        continuation.resume(throwing: PhotoLibraryError.exportFailed(error.localizedDescription))
                    } else {
                        continuation.resume()
                    }
                }
            }
            return destination
        }

        // Fallback for image assets when PHAssetResource is unavailable
        let (data, uti) = try await requestOriginalImageData(for: asset)
        let ext = uti.flatMap { UTType($0)?.preferredFilenameExtension } ?? "jpg"
        let baseName: String
        if let overrideStem = preferredFilenameOverride {
            baseName = Self.sanitizedFilename("\(overrideStem).\(ext)", fallbackBase: "\(overrideStem).\(ext)")
        } else {
            baseName = Self.sanitizedFilename("\(asset.localIdentifier).\(ext)", fallbackBase: "photo.\(ext)")
        }
        let destination = Self.uniqueDestinationURL(in: directory, preferredFilename: baseName)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    private func requestOriginalImageData(for asset: PHAsset) async throws -> (Data, String?) {
        let manager = self.imageManager
        return try await withCheckedThrowingContinuation { continuation in
            let once = OnceFlag()
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false
            options.version = .current

            manager.requestImageDataAndOrientation(for: asset, options: options) { data, dataUTI, _, info in
                guard once.claim() else { return }
                if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: PhotoLibraryError.exportFailed(error.localizedDescription))
                } else if let data {
                    continuation.resume(returning: (data, dataUTI))
                } else {
                    continuation.resume(throwing: PhotoLibraryError.exportFailed("Không thể đọc dữ liệu gốc của ảnh."))
                }
            }
        }
    }

    private static func sanitizedFilename(_ raw: String, fallbackBase: String) -> String {
        let candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = candidate.isEmpty ? fallbackBase : candidate
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = base.components(separatedBy: invalid).joined(separator: "_")
        return cleaned.isEmpty ? "photo.jpg" : cleaned
    }

    private static func uniqueDestinationURL(in directory: URL, preferredFilename: String) -> URL {
        let fm = FileManager.default
        let initial = directory.appendingPathComponent(preferredFilename)
        if !fm.fileExists(atPath: initial.path) {
            return initial
        }
        let stem = initial.deletingPathExtension().lastPathComponent
        let ext = initial.pathExtension
        var index = 1
        while true {
            let nextName = ext.isEmpty ? "\(stem)-\(index)" : "\(stem)-\(index).\(ext)"
            let candidate = directory.appendingPathComponent(nextName)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }
}
