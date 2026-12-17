import Foundation
@preconcurrency import AppKit
@preconcurrency import AVFoundation
import CoreGraphics
import ImageIO
import os

public final class FolderScannerService: Sendable {
    public static let supportedImageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "bmp",
        "dng", "cr2", "cr3", "nef", "arw", "raf"
    ]
    public static let rawExtensions: Set<String> = [
        "dng", "cr2", "cr3", "nef", "arw", "raf"
    ]
    public static let supportedVideoExtensions: Set<String> = [
        "mp4", "mov", "m4v"
    ]

    public init() {}

    /// Recursively scans an external folder or drive for supported photos & videos without decoding full images.
    public func scanFolder(at directoryURL: URL) async -> [PhotoItem] {
        await Task.detached(priority: .userInitiated) {
            let rootURL = directoryURL.standardizedFileURL
            let resourceKeys: [URLResourceKey] = [
                .isRegularFileKey,
                .fileSizeKey,
                .creationDateKey,
                .contentModificationDateKey
            ]

            guard let enumerator = FileManager.default.enumerator(
                at: rootURL,
                includingPropertiesForKeys: resourceKeys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else {
                return []
            }

            var candidateURLs: [URL] = []
            while let nextObject = enumerator.nextObject() {
                if Task.isCancelled { break }
                guard let url = nextObject as? URL else { continue }
                let ext = url.pathExtension.lowercased()
                guard Self.supportedImageExtensions.contains(ext)
                        || Self.supportedVideoExtensions.contains(ext)
                else {
                    continue
                }
                candidateURLs.append(url.standardizedFileURL)
            }

            var items: [PhotoItem] = []
            items.reserveCapacity(candidateURLs.count)

            for fileURL in candidateURLs {
                if Task.isCancelled { break }
                guard let values = try? fileURL.resourceValues(forKeys: Set(resourceKeys)),
                      values.isRegularFile == true
                else {
                    continue
                }

                let ext = fileURL.pathExtension.lowercased()
                let isVideo = Self.supportedVideoExtensions.contains(ext)
                let isRAW = Self.rawExtensions.contains(ext)
                let fileSize = Int64(values.fileSize ?? 0)
                let creationDate = values.creationDate ?? values.contentModificationDate
                let modificationDate = values.contentModificationDate ?? values.creationDate

                var pixelWidth = 0
                var pixelHeight = 0
                var duration: TimeInterval = 0

                if isVideo {
                    let meta = await Self.readVideoMetadata(at: fileURL)
                    pixelWidth = meta.width
                    pixelHeight = meta.height
                    duration = meta.duration
                } else {
                    let dims = Self.readImageDimensions(at: fileURL)
                    pixelWidth = dims.width
                    pixelHeight = dims.height
                }

                items.append(
                    PhotoItem(
                        id: fileURL.absoluteString,
                        creationDate: creationDate,
                        modificationDate: modificationDate,
                        pixelWidth: pixelWidth,
                        pixelHeight: pixelHeight,
                        isVideo: isVideo,
                        duration: duration,
                        isScreenshot: false,
                        isFavorite: false,
                        estimatedFileSize: fileSize,
                        categories: isVideo ? [.video] : [],
                        isLivePhoto: false,
                        isRAW: isRAW,
                        fileURL: fileURL
                    )
                )
            }

            items.sort { lhs, rhs in
                let d1 = lhs.creationDate ?? lhs.modificationDate ?? .distantPast
                let d2 = rhs.creationDate ?? rhs.modificationDate ?? .distantPast
                if d1 != d2 { return d1 > d2 }
                return lhs.id < rhs.id
            }

            return items
        }.value
    }

    /// Loads a downscaled `CGImage` thumbnail directly via ImageIO (never decodes full 48MP images).
    public func loadCGImage(at url: URL, maxDimension: CGFloat) -> CGImage? {
        autoreleasepool {
            let maxEdge = max(1, Int(maxDimension.rounded()))
            let ext = url.pathExtension.lowercased()

            if Self.supportedVideoExtensions.contains(ext) {
                return Self.loadVideoThumbnailSync(at: url, maxEdge: maxEdge)
            }

            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                return nil
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxEdge,
                kCGImageSourceShouldCacheImmediately: true
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
    }

    public func loadNSImage(at url: URL, maxDimension: CGFloat) -> NSImage? {
        guard let cgImage = loadCGImage(at: url, maxDimension: maxDimension) else {
            return nil
        }
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
    }

    /// Moves external files safely to macOS Trash (reversible — NEVER permanently deletes).
    @discardableResult
    public func trashFiles(at urls: [URL]) throws -> Int {
        let fm = FileManager.default
        var trashedCount = 0
        for url in urls {
            let target = url.standardizedFileURL
            guard fm.fileExists(atPath: target.path) else { continue }
            try fm.trashItem(at: target, resultingItemURL: nil)
            trashedCount += 1
        }
        return trashedCount
    }

    // MARK: - Metadata Helpers

    private static func readImageDimensions(at url: URL) -> (width: Int, height: Int) {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
            else {
                return (0, 0)
            }
            let rawWidth = (props[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
            let rawHeight = (props[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
            let orientation = (props[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
            // Orientations 5..8 represent 90° / 270° rotations where displayed width & height swap.
            if orientation >= 5 && orientation <= 8 {
                return (rawHeight, rawWidth)
            }
            return (rawWidth, rawHeight)
        }
    }

    private static func loadVideoThumbnailSync(at url: URL, maxEdge: Int) -> CGImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxEdge, height: maxEdge)

        func capture(at time: CMTime) -> CGImage? {
            let semaphore = DispatchSemaphore(value: 0)
            let resultLock = OSAllocatedUnfairLock<CGImage?>(initialState: nil)
            generator.generateCGImageAsynchronously(for: time) { cgImage, _, _ in
                resultLock.withLock { $0 = cgImage }
                semaphore.signal()
            }
            _ = semaphore.wait(timeout: .now() + .seconds(5))
            return resultLock.withLock { $0 }
        }

        if let cg = capture(at: CMTime(seconds: 0.5, preferredTimescale: 600)) {
            return cg
        }
        return capture(at: .zero)
    }

    private static func readVideoMetadata(at url: URL) async -> (width: Int, height: Int, duration: TimeInterval) {
        let asset = AVURLAsset(url: url)
        let durationTime = (try? await asset.load(.duration)) ?? .zero
        let seconds = (durationTime.isNumeric && durationTime.seconds > 0) ? durationTime.seconds : 0

        guard let track = (try? await asset.loadTracks(withMediaType: .video))?.first else {
            return (0, 0, seconds)
        }
        let naturalSize = (try? await track.load(.naturalSize)) ?? .zero
        let transform = (try? await track.load(.preferredTransform)) ?? .identity
        let transformed = naturalSize.applying(transform)
        return (Int(abs(transformed.width).rounded()), Int(abs(transformed.height).rounded()), seconds)
    }
}
