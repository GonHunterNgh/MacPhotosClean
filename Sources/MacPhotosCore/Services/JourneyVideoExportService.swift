import Foundation
@preconcurrency import AVFoundation
@preconcurrency import CoreImage
import CoreGraphics
import CoreMedia
import CoreText
import CoreVideo

private struct VideoSendableBox<Value>: @unchecked Sendable {
    let value: Value
}

public enum JourneyVideoExportError: LocalizedError, Sendable {
    case emptyPhotos
    case noValidPhotos
    case writerSetupFailed(String)
    case pixelBufferPoolUnavailable
    case frameAppendFailed(String)
    case writerFinishFailed(String)
    case audioMuxFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPhotos:
            return "Chưa có ảnh nào được chọn để tạo video."
        case .noValidPhotos:
            return "Không thể tải hình ảnh hợp lệ để xuất video."
        case .writerSetupFailed(let reason):
            return "Không thể khởi tạo bộ xuất video: \(reason)"
        case .pixelBufferPoolUnavailable:
            return "Không thể cấp phát bộ đệm khung hình video."
        case .frameAppendFailed(let reason):
            return "Lỗi ghi khung hình video: \(reason)"
        case .writerFinishFailed(let reason):
            return "Hoàn tất tệp video thất bại: \(reason)"
        case .audioMuxFailed(let reason):
            return "Không thể ghép nhạc nền vào video: \(reason)"
        }
    }
}

public final class JourneyVideoExportService: JourneyVideoExporting, Sendable {
    public init() {}

    // MARK: - Pure Testable Static Helpers

    public static func kenBurnsTransform(
        progress: Double,
        index: Int
    ) -> (scale: CGFloat, offsetX: CGFloat, offsetY: CGFloat) {
        let t = min(1.0, max(0.0, progress))
        // Smooth cosine ease-in-out curve in [0, 1]
        let eased = 0.5 - 0.5 * cos(t * .pi)
        let scale = CGFloat(1.0 + 0.07 * eased)
        let drift = CGFloat(0.025 * eased)

        let pattern = ((index % 4) + 4) % 4
        switch pattern {
        case 0:
            return (scale: scale, offsetX: drift, offsetY: drift * 0.4)
        case 1:
            return (scale: scale, offsetX: -drift, offsetY: -drift * 0.4)
        case 2:
            return (scale: scale, offsetX: drift * 0.6, offsetY: -drift * 0.6)
        default:
            return (scale: scale, offsetX: -drift * 0.6, offsetY: drift * 0.6)
        }
    }

    public static func numberedExportFilename(
        index: Int,
        date: Date?,
        ext: String
    ) -> String {
        let clampedIndex = max(1, index)
        let seq = String(format: "%03d", clampedIndex)

        let datePart: String
        if let date {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            datePart = formatter.string(from: date)
        } else {
            datePart = "undated"
        }

        let cleanedExt = ext
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
        let finalExt = cleanedExt.isEmpty ? "jpg" : cleanedExt

        return "\(seq)_\(datePart).\(finalExt)"
    }

    // MARK: - Hardware-Accelerated 1080p Slideshow Export

    public func exportVideo(
        photos: [PhotoItem],
        options: VideoExportOptions,
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?,
        progress: @escaping @Sendable (VideoExportProgress) -> Void
    ) async throws -> VideoExportResult {
        guard !photos.isEmpty else {
            throw JourneyVideoExportError.emptyPhotos
        }
        try Task.checkCancellation()

        let width = max(2, (options.width / 2) * 2)
        let height = max(2, (options.height / 2) * 2)
        let fps = max(1, Int(options.fps))
        let secondsPerPhoto = max(0.5, options.secondsPerPhoto)
        let framesPerPhoto = max(2, Int((secondsPerPhoto * Double(fps)).rounded()))

        let maxTransitionSeconds = secondsPerPhoto * 0.4
        let rawTransition = max(0.0, min(options.transitionDuration, maxTransitionSeconds))
        let transitionFrames = photos.count > 1
            ? min(framesPerPhoto / 2, Int((rawTransition * Double(fps)).rounded()))
            : 0

        let trimmedTitle = options.titleText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedSubtitle = options.subtitleText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let titleFrames = trimmedTitle.isEmpty ? 0 : Int((2.2 * Double(fps)).rounded())

        let estimatedTotalFrames = titleFrames
            + (photos.count * framesPerPhoto)
            - (max(0, photos.count - 1) * transitionFrames)

        let tempVideoURL = Self.makeTempURL(prefix: "macphotosclean-journey-video", ext: "mp4")
        let tempMuxedURL = Self.makeTempURL(prefix: "macphotosclean-journey-final", ext: "mp4")
        defer {
            try? FileManager.default.removeItem(at: tempVideoURL)
            try? FileManager.default.removeItem(at: tempMuxedURL)
        }

        let targetLoadSize = CGSize(width: width, height: height)
        let ciContext = CIContext(options: [.useSoftwareRenderer: false])
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "dd/MM/yyyy"
        let resources = Self.makeRenderResources(
            width: width,
            height: height,
            title: trimmedTitle.isEmpty ? nil : trimmedTitle,
            subtitle: trimmedSubtitle.isEmpty ? nil : trimmedSubtitle
        )
        let renderQueue = DispatchQueue(label: "com.macphotosclean.video.render", qos: .userInitiated)

        progress(
            VideoExportProgress(
                completedFrames: 0,
                totalFrames: max(1, estimatedTotalFrames),
                phase: "Đang khởi tạo bộ xuất video..."
            )
        )

        // Find the first loadable slide before creating the writer so empty/broken inputs fail cleanly.
        var photoCursor = 0
        var slideIndexCounter = 0

        func loadNextValidSlide() async throws -> PreparedSlide? {
            while photoCursor < photos.count {
                try Task.checkCancellation()
                let photo = photos[photoCursor]
                photoCursor += 1
                if let cgImage = await imageLoader(photo.id, targetLoadSize) {
                    let dateString: String?
                    if options.showDateOverlay, let creationDate = photo.creationDate {
                        dateString = dateFormatter.string(from: creationDate)
                    } else {
                        dateString = nil
                    }
                    let currentSlideIndex = slideIndexCounter
                    slideIndexCounter += 1
                    let backdrop = Self.makeAmbientBackdrop(
                        from: cgImage,
                        width: width,
                        height: height,
                        ciContext: ciContext
                    )
                    let dateOverlay = dateString.flatMap {
                        Self.makeDateOverlayImage(
                            text: $0,
                            width: width,
                            height: height,
                            resources: resources
                        )
                    }
                    return PreparedSlide(
                        foreground: cgImage,
                        background: backdrop,
                        dateOverlay: dateOverlay,
                        slideIndex: currentSlideIndex
                    )
                }
            }
            return nil
        }

        guard var currentSlide = try await loadNextValidSlide() else {
            throw JourneyVideoExportError.noValidPhotos
        }

        // Configure AVAssetWriter (H.264 hardware encoding for universal playback)
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: tempVideoURL, fileType: .mp4)
        } catch {
            throw JourneyVideoExportError.writerSetupFailed(error.localizedDescription)
        }

        let pixelCount = Double(width * height)
        let targetBitRate = max(2_000_000, Int((pixelCount / (1920.0 * 1080.0)) * 8_000_000.0))

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: targetBitRate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: fps * 2
            ]
        ]

        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        let sourceBufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: sourceBufferAttributes
        )

        guard writer.canAdd(writerInput) else {
            throw JourneyVideoExportError.writerSetupFailed("Không thể thêm luồng video H.264.")
        }
        writer.add(writerInput)

        guard writer.startWriting() else {
            throw JourneyVideoExportError.writerSetupFailed(writer.error?.localizedDescription ?? "Không rõ nguyên nhân")
        }
        writer.startSession(atSourceTime: .zero)

        guard let pixelBufferPool = adaptor.pixelBufferPool else {
            writer.cancelWriting()
            throw JourneyVideoExportError.pixelBufferPoolUnavailable
        }

        let poolBox = VideoSendableBox(value: pixelBufferPool)
        let adaptorBox = VideoSendableBox(value: adaptor)
        let resourcesBox = VideoSendableBox(value: resources)

        var globalFrameIndex = 0
        var renderedPhotoCount = 0

        func waitUntilReadyAndAppend(
            drawBlock: @escaping @Sendable (CGContext) -> Void
        ) async throws {
            if globalFrameIndex % 5 == 0 {
                try Task.checkCancellation()
            }

            while !writerInput.isReadyForMoreMediaData {
                try Task.checkCancellation()
                if writer.status != .writing {
                    throw JourneyVideoExportError.frameAppendFailed(
                        writer.error?.localizedDescription ?? "Bộ ghi video đã dừng bất thường."
                    )
                }
                try await Task.sleep(nanoseconds: 5_000_000)
            }

            let presentationTime = CMTime(value: CMTimeValue(globalFrameIndex), timescale: CMTimeScale(fps))
            let appendSuccess: Bool = try await withCheckedThrowingContinuation { continuation in
                renderQueue.async {
                    do {
                        let ok = try autoreleasepool { () -> Bool in
                            let pixelBuffer = try Self.makePixelBuffer(from: poolBox.value)
                            try Self.renderIntoPixelBuffer(
                                pixelBuffer,
                                width: width,
                                height: height,
                                colorSpace: resourcesBox.value.colorSpace,
                                draw: drawBlock
                            )
                            return adaptorBox.value.append(pixelBuffer, withPresentationTime: presentationTime)
                        }
                        continuation.resume(returning: ok)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }

            guard appendSuccess else {
                throw JourneyVideoExportError.frameAppendFailed(
                    writer.error?.localizedDescription ?? "Không thể ghi khung hình \(globalFrameIndex)."
                )
            }

            globalFrameIndex += 1
            if globalFrameIndex % 10 == 0 || globalFrameIndex == estimatedTotalFrames {
                progress(
                    VideoExportProgress(
                        completedFrames: min(globalFrameIndex, estimatedTotalFrames),
                        totalFrames: max(1, estimatedTotalFrames),
                        phase: "Đang kết xuất khung hình \(globalFrameIndex)/\(max(globalFrameIndex, estimatedTotalFrames))..."
                    )
                )
            }
        }

        do {
            // 1. Optional Opening Title Card (2.2s smooth fade in/out)
            if titleFrames > 0 {
                let fadeFrames = max(1, Int((0.45 * Double(fps)).rounded()))
                for f in 0..<titleFrames {
                    let opacity: CGFloat
                    if f < fadeFrames {
                        opacity = CGFloat(f + 1) / CGFloat(fadeFrames)
                    } else if f >= titleFrames - fadeFrames {
                        opacity = CGFloat(titleFrames - f) / CGFloat(fadeFrames)
                    } else {
                        opacity = 1.0
                    }

                    try await waitUntilReadyAndAppend { ctx in
                        Self.drawTitleCard(
                            in: ctx,
                            width: width,
                            height: height,
                            resources: resourcesBox.value,
                            opacity: opacity
                        )
                    }
                }
            }

            // 2. Streaming Slide Rendering with Ken Burns + Crossfade Transitions
            var isFirstSlide = true
            while true {
                try Task.checkCancellation()
                renderedPhotoCount += 1

                let nextSlide = try await loadNextValidSlide()
                let hasNext = nextSlide != nil
                let activeTransition = hasNext ? transitionFrames : 0

                let soloStart = isFirstSlide ? 0 : transitionFrames
                let soloEnd = max(soloStart, framesPerPhoto - activeTransition)

                for localFrame in soloStart..<soloEnd {
                    let localProgress = Double(localFrame) / Double(max(1, framesPerPhoto - 1))
                    let slideSnapshot = currentSlide
                    try await waitUntilReadyAndAppend { ctx in
                        Self.drawSlide(
                            slideSnapshot,
                            in: ctx,
                            width: width,
                            height: height,
                            progress: localProgress,
                            enableKenBurns: options.enableKenBurns,
                            alpha: 1.0,
                            resources: resourcesBox.value
                        )
                    }
                }

                if let upcomingSlide = nextSlide {
                    if activeTransition > 0 {
                        for k in 0..<activeTransition {
                            let linearAlpha = Double(k + 1) / Double(activeTransition + 1)
                            let smoothAlpha = CGFloat(0.5 - 0.5 * cos(linearAlpha * .pi))

                            let outgoingLocalFrame = (framesPerPhoto - activeTransition) + k
                            let outgoingProgress = Double(outgoingLocalFrame) / Double(max(1, framesPerPhoto - 1))
                            let incomingProgress = Double(k) / Double(max(1, framesPerPhoto - 1))

                            let outSlide = currentSlide
                            try await waitUntilReadyAndAppend { ctx in
                                Self.drawSlide(
                                    outSlide,
                                    in: ctx,
                                    width: width,
                                    height: height,
                                    progress: outgoingProgress,
                                    enableKenBurns: options.enableKenBurns,
                                    alpha: 1.0,
                                    resources: resourcesBox.value
                                )
                                Self.drawSlide(
                                    upcomingSlide,
                                    in: ctx,
                                    width: width,
                                    height: height,
                                    progress: incomingProgress,
                                    enableKenBurns: options.enableKenBurns,
                                    alpha: smoothAlpha,
                                    resources: resourcesBox.value
                                )
                            }
                        }
                    }

                    currentSlide = upcomingSlide
                    isFirstSlide = false
                } else {
                    break
                }
            }

            writerInput.markAsFinished()
            await writer.finishWriting()

            if writer.status != .completed {
                throw JourneyVideoExportError.writerFinishFailed(
                    writer.error?.localizedDescription ?? "Trạng thái ghi video: \(writer.status.rawValue)"
                )
            }
        } catch {
            if writer.status == .writing {
                writer.cancelWriting()
            }
            throw error
        }

        try Task.checkCancellation()

        // 3. Optional Background Audio Mux with Smooth 2-Second Fade-Out
        let readyOutputSourceURL: URL
        if let backgroundAudioURL = options.backgroundAudioURL {
            progress(
                VideoExportProgress(
                    completedFrames: max(1, estimatedTotalFrames),
                    totalFrames: max(1, estimatedTotalFrames),
                    phase: "Đang ghép nhạc nền..."
                )
            )
            try await Self.muxAudio(
                videoURL: tempVideoURL,
                audioURL: backgroundAudioURL,
                destinationURL: tempMuxedURL
            )
            readyOutputSourceURL = tempMuxedURL
        } else {
            readyOutputSourceURL = tempVideoURL
        }

        try Task.checkCancellation()

        // Move completed video atomically to requested destination
        let fm = FileManager.default
        let destinationDir = options.outputURL.deletingLastPathComponent()
        try fm.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: options.outputURL.path) {
            try fm.removeItem(at: options.outputURL)
        }
        try fm.moveItem(at: readyOutputSourceURL, to: options.outputURL)

        let fileSizeBytes = Self.fileSize(at: options.outputURL)
        let durationSeconds = Double(globalFrameIndex) / Double(fps)

        progress(
            VideoExportProgress(
                completedFrames: max(1, estimatedTotalFrames),
                totalFrames: max(1, estimatedTotalFrames),
                phase: "Hoàn tất xuất video"
            )
        )

        return VideoExportResult(
            outputURL: options.outputURL,
            photoCount: renderedPhotoCount,
            durationSeconds: durationSeconds,
            fileSizeBytes: fileSizeBytes
        )
    }

    // MARK: - Slide Preparation & Hoisted Render Resources

    private struct RenderResources {
        let colorSpace: CGColorSpace
        let charcoalGradient: CGGradient?
        let captionScrimGradient: CGGradient?
        let dateFont: CTFont
        let softShadowImage: CGImage?
        let titleCardOverlay: CGImage?
        let captionBandHeight: Int
    }

    private struct PreparedSlide: @unchecked Sendable {
        let foreground: CGImage
        let background: CGImage?
        let dateOverlay: CGImage?
        let slideIndex: Int
    }

    private static func makeRenderResources(
        width: Int,
        height: Int,
        title: String?,
        subtitle: String?
    ) -> RenderResources {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        let charcoalGradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1.0),
                CGColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1.0)
            ] as CFArray,
            locations: [0.0, 1.0]
        )

        let captionScrimGradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 0, green: 0, blue: 0, alpha: 0.0),
                CGColor(red: 0, green: 0, blue: 0, alpha: 0.42)
            ] as CFArray,
            locations: [0.0, 1.0]
        )

        let h = CGFloat(height)
        let dateFontSize = max(14.0, h * 0.026)
        let dateFont = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, dateFontSize, nil)

        // Pre-render a tiny reusable soft shadow texture ONCE per export (replaces expensive per-frame CPU blur).
        let softShadowImage: CGImage? = autoreleasepool {
            let size = 192
            let inset: CGFloat = 32
            guard let ctx = CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return nil
            }
            ctx.setShadow(
                offset: CGSize(width: 0, height: -4),
                blur: 18,
                color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45)
            )
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.85))
            ctx.fill(CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2))
            return ctx.makeImage()
        }

        // Pre-render opening title text layer ONCE so fade-in/out only blits a cached CGImage.
        let titleCardOverlay: CGImage?
        if let title, !title.isEmpty {
            titleCardOverlay = autoreleasepool {
                guard let ctx = CGContext(
                    data: nil,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else {
                    return nil
                }

                let w = CGFloat(width)
                let titleFontSize = max(24.0, h * 0.062)
                let titleFont = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, titleFontSize, nil)
                let titleAttrs: [CFString: Any] = [
                    kCTFontAttributeName: titleFont,
                    kCTForegroundColorAttributeName: CGColor(red: 0.96, green: 0.97, blue: 0.98, alpha: 1.0)
                ]
                if let attrTitle = CFAttributedStringCreate(nil, title as CFString, titleAttrs as CFDictionary) {
                    let line = CTLineCreateWithAttributedString(attrTitle)
                    let bounds = CTLineGetBoundsWithOptions(line, [])
                    let yOffset: CGFloat = (subtitle == nil || subtitle?.isEmpty == true) ? 0 : h * 0.032
                    ctx.textMatrix = .identity
                    ctx.textPosition = CGPoint(x: (w - bounds.width) * 0.5, y: (h - bounds.height) * 0.5 + yOffset)
                    CTLineDraw(line, ctx)
                }

                if let subtitle, !subtitle.isEmpty {
                    let subFontSize = max(16.0, h * 0.030)
                    let subFont = CTFontCreateWithName("HelveticaNeue" as CFString, subFontSize, nil)
                    let subAttrs: [CFString: Any] = [
                        kCTFontAttributeName: subFont,
                        kCTForegroundColorAttributeName: CGColor(red: 0.78, green: 0.80, blue: 0.84, alpha: 0.9)
                    ]
                    if let attrSub = CFAttributedStringCreate(nil, subtitle as CFString, subAttrs as CFDictionary) {
                        let line = CTLineCreateWithAttributedString(attrSub)
                        let bounds = CTLineGetBoundsWithOptions(line, [])
                        ctx.textMatrix = .identity
                        ctx.textPosition = CGPoint(x: (w - bounds.width) * 0.5, y: (h - bounds.height) * 0.5 - h * 0.042)
                        CTLineDraw(line, ctx)
                    }
                }

                return ctx.makeImage()
            }
        } else {
            titleCardOverlay = nil
        }

        let captionBandHeight = max(1, Int((h * 0.20).rounded()))
        return RenderResources(
            colorSpace: colorSpace,
            charcoalGradient: charcoalGradient,
            captionScrimGradient: captionScrimGradient,
            dateFont: dateFont,
            softShadowImage: softShadowImage,
            titleCardOverlay: titleCardOverlay,
            captionBandHeight: captionBandHeight
        )
    }

    private static func makeDateOverlayImage(
        text: String,
        width: Int,
        height: Int,
        resources: RenderResources
    ) -> CGImage? {
        autoreleasepool {
            let bandH = resources.captionBandHeight
            guard let ctx = CGContext(
                data: nil,
                width: width,
                height: bandH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: resources.colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return nil
            }

            let w = CGFloat(width)
            let h = CGFloat(height)

            if let scrim = resources.captionScrimGradient {
                ctx.drawLinearGradient(
                    scrim,
                    start: CGPoint(x: 0, y: h * 0.18),
                    end: CGPoint(x: 0, y: 0),
                    options: []
                )
            }

            let fontSize = max(14.0, h * 0.026)
            let attributes: [CFString: Any] = [
                kCTFontAttributeName: resources.dateFont,
                kCTForegroundColorAttributeName: CGColor(red: 1, green: 1, blue: 1, alpha: 0.92)
            ]
            guard let attrString = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary) else {
                return nil
            }
            let line = CTLineCreateWithAttributedString(attrString)
            let bounds = CTLineGetBoundsWithOptions(line, [])

            let padX = fontSize * 0.55
            let padY = fontSize * 0.30
            let originX = w * 0.038
            let originY = h * 0.044

            let pillRect = CGRect(
                x: originX - padX,
                y: originY - padY + bounds.origin.y,
                width: bounds.width + padX * 2,
                height: bounds.height + padY * 2
            )

            let pillPath = CGPath(
                roundedRect: pillRect,
                cornerWidth: 8,
                cornerHeight: 8,
                transform: nil
            )
            ctx.addPath(pillPath)
            ctx.setFillColor(CGColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 0.48))
            ctx.fillPath()

            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(x: originX, y: originY)
            CTLineDraw(line, ctx)
            return ctx.makeImage()
        }
    }

    private static func makeAmbientBackdrop(
        from image: CGImage,
        width: Int,
        height: Int,
        ciContext: CIContext
    ) -> CGImage? {
        autoreleasepool {
            let canvasSize = CGSize(width: width, height: height)
            let ciImage = CIImage(cgImage: image)
            let extent = ciImage.extent
            guard extent.width > 0, extent.height > 0 else { return nil }

            // Scale aspect-fill to cover canvas completely before blur
            let scale = max(canvasSize.width / extent.width, canvasSize.height / extent.height)
            let scaledWidth = extent.width * scale
            let scaledHeight = extent.height * scale
            let offsetX = (canvasSize.width - scaledWidth) * 0.5 - extent.origin.x * scale
            let offsetY = (canvasSize.height - scaledHeight) * 0.5 - extent.origin.y * scale

            let transformed = ciImage
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY))

            let blurRadius = max(24.0, Double(min(width, height)) * 0.032)
            let blurred = transformed
                .clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blurRadius])
                .cropped(to: CGRect(origin: .zero, size: canvasSize))

            // Darken softly so the foreground photo remains vivid and clear
            let darkOverlay = CIImage(color: CIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 0.58))
                .cropped(to: CGRect(origin: .zero, size: canvasSize))
            let composited = darkOverlay.composited(over: blurred)

            return ciContext.createCGImage(composited, from: CGRect(origin: .zero, size: canvasSize))
        }
    }

    private static func drawSlide(
        _ slide: PreparedSlide,
        in ctx: CGContext,
        width: Int,
        height: Int,
        progress: Double,
        enableKenBurns: Bool,
        alpha: CGFloat,
        resources: RenderResources
    ) {
        let canvasRect = CGRect(x: 0, y: 0, width: width, height: height)

        ctx.saveGState()
        defer { ctx.restoreGState() }

        let needsLayer = alpha < 0.999
        if needsLayer {
            ctx.setAlpha(alpha)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        defer {
            if needsLayer {
                ctx.endTransparencyLayer()
            }
        }

        // 1. Ambient blurred backdrop or rich charcoal gradient fallback
        if let background = slide.background {
            ctx.interpolationQuality = .medium
            ctx.draw(background, in: canvasRect)
        } else {
            drawCharcoalGradient(in: ctx, rect: canvasRect, gradient: resources.charcoalGradient)
        }

        // 2. Aspect-fit foreground with optional Ken Burns zoom + gentle pan
        let imgW = CGFloat(slide.foreground.width)
        let imgH = CGFloat(slide.foreground.height)
        guard imgW > 0, imgH > 0 else { return }

        let fitScale = min(canvasRect.width / imgW, canvasRect.height / imgH)
        let baseW = imgW * fitScale
        let baseH = imgH * fitScale

        let kbScale: CGFloat
        let kbOffsetX: CGFloat
        let kbOffsetY: CGFloat
        if enableKenBurns {
            let kb = kenBurnsTransform(progress: progress, index: slide.slideIndex)
            kbScale = kb.scale
            kbOffsetX = kb.offsetX * canvasRect.width
            kbOffsetY = kb.offsetY * canvasRect.height
        } else {
            kbScale = 1.0
            kbOffsetX = 0
            kbOffsetY = 0
        }

        let drawW = baseW * kbScale
        let drawH = baseH * kbScale
        let drawRect = CGRect(
            x: (canvasRect.width - drawW) * 0.5 + kbOffsetX,
            y: (canvasRect.height - drawH) * 0.5 + kbOffsetY,
            width: drawW,
            height: drawH
        )

        // Cheap pre-rendered lift shadow when portrait/narrow photo sits over the ambient backdrop
        let isLetterboxed = baseW < canvasRect.width * 0.96 || baseH < canvasRect.height * 0.96
        if isLetterboxed, let shadowImage = resources.softShadowImage {
            let padX = max(24.0, drawRect.width * 0.14)
            let padY = max(24.0, drawRect.height * 0.14)
            let shadowRect = CGRect(
                x: drawRect.minX - padX,
                y: drawRect.minY - padY - 6,
                width: drawRect.width + padX * 2,
                height: drawRect.height + padY * 2
            )
            ctx.interpolationQuality = .low
            ctx.draw(shadowImage, in: shadowRect)
        }

        ctx.interpolationQuality = .high
        ctx.draw(slide.foreground, in: drawRect)

        // 3. Optional pre-rendered bottom-left date caption overlay (zero per-frame CoreText)
        if let dateOverlay = slide.dateOverlay {
            let overlayRect = CGRect(x: 0, y: 0, width: width, height: resources.captionBandHeight)
            ctx.interpolationQuality = .medium
            ctx.draw(dateOverlay, in: overlayRect)
        }
    }

    private static func drawCharcoalGradient(
        in ctx: CGContext,
        rect: CGRect,
        gradient: CGGradient?
    ) {
        guard let gradient else {
            ctx.setFillColor(CGColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1.0))
            ctx.fill(rect)
            return
        }
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }

    private static func drawTitleCard(
        in ctx: CGContext,
        width: Int,
        height: Int,
        resources: RenderResources,
        opacity: CGFloat
    ) {
        let canvasRect = CGRect(x: 0, y: 0, width: width, height: height)
        drawCharcoalGradient(in: ctx, rect: canvasRect, gradient: resources.charcoalGradient)

        let clampedOpacity = min(1.0, max(0.0, opacity))
        guard clampedOpacity > 0.001, let titleOverlay = resources.titleCardOverlay else { return }

        ctx.saveGState()
        ctx.setAlpha(clampedOpacity)
        ctx.interpolationQuality = .medium
        ctx.draw(titleOverlay, in: canvasRect)
        ctx.restoreGState()
    }

    // MARK: - Pixel Buffer Helpers

    private static func makePixelBuffer(from pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        var bufferOut: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &bufferOut)
        guard status == kCVReturnSuccess, let pixelBuffer = bufferOut else {
            throw JourneyVideoExportError.pixelBufferPoolUnavailable
        }
        return pixelBuffer
    }

    private static func renderIntoPixelBuffer(
        _ pixelBuffer: CVPixelBuffer,
        width: Int,
        height: Int,
        colorSpace: CGColorSpace,
        draw: (CGContext) -> Void
    ) throws {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw JourneyVideoExportError.pixelBufferPoolUnavailable
        }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)

        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw JourneyVideoExportError.pixelBufferPoolUnavailable
        }

        draw(context)
    }

    // MARK: - Background Audio Muxing (2s Fade-Out)

    private static func muxAudio(
        videoURL: URL,
        audioURL: URL,
        destinationURL: URL
    ) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        guard let sourceVideoTrack = videoTracks.first else {
            throw JourneyVideoExportError.audioMuxFailed("Không tìm thấy luồng video để ghép nhạc.")
        }
        let videoDuration = try await videoAsset.load(.duration)
        guard videoDuration.isNumeric, videoDuration.seconds > 0 else {
            throw JourneyVideoExportError.audioMuxFailed("Thời lượng video không hợp lệ.")
        }

        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw JourneyVideoExportError.audioMuxFailed("Không thể tạo track video tổng hợp.")
        }
        try compVideoTrack.insertTimeRange(
            CMTimeRange(start: .zero, duration: videoDuration),
            of: sourceVideoTrack,
            at: .zero
        )

        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        guard let sourceAudioTrack = audioTracks.first else {
            throw JourneyVideoExportError.audioMuxFailed("Tệp nhạc nền không chứa luồng âm thanh hợp lệ.")
        }
        let audioDuration = try await audioAsset.load(.duration)
        guard audioDuration.isNumeric, audioDuration.seconds > 0.05 else {
            throw JourneyVideoExportError.audioMuxFailed("Thời lượng nhạc nền không hợp lệ.")
        }

        guard let compAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw JourneyVideoExportError.audioMuxFailed("Không thể tạo track âm thanh tổng hợp.")
        }

        // Loop audio cleanly if shorter than video, trimming strictly to videoDuration
        var cursor = CMTime.zero
        while cursor < videoDuration {
            let remaining = CMTimeSubtract(videoDuration, cursor)
            let chunkDuration = remaining < audioDuration ? remaining : audioDuration
            guard chunkDuration.isNumeric, chunkDuration > .zero else {
                break
            }
            try compAudioTrack.insertTimeRange(
                CMTimeRange(start: .zero, duration: chunkDuration),
                of: sourceAudioTrack,
                at: cursor
            )
            cursor = CMTimeAdd(cursor, chunkDuration)
        }

        // Apply smooth 2-second volume fade-out at the end
        let audioMix = AVMutableAudioMix()
        let mixParams = AVMutableAudioMixInputParameters(track: compAudioTrack)
        let fadeSeconds = min(2.0, max(0.2, videoDuration.seconds * 0.3))
        let fadeDuration = CMTime(seconds: fadeSeconds, preferredTimescale: 600)
        let fadeStart = CMTimeSubtract(videoDuration, fadeDuration)
        if fadeStart >= .zero {
            mixParams.setVolume(1.0, at: .zero)
            mixParams.setVolumeRamp(
                fromStartVolume: 1.0,
                toEndVolume: 0.0,
                timeRange: CMTimeRange(start: fadeStart, duration: fadeDuration)
            )
        }
        audioMix.inputParameters = [mixParams]

        guard let exportSession = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            throw JourneyVideoExportError.audioMuxFailed("Không thể khởi tạo phiên xuất video có nhạc nền.")
        }
        exportSession.audioMix = audioMix
        exportSession.shouldOptimizeForNetworkUse = true

        let sessionBox = VideoSendableBox(value: exportSession)
        try await withTaskCancellationHandler {
            try await sessionBox.value.export(to: destinationURL, as: .mp4)
        } onCancel: {
            sessionBox.value.cancelExport()
        }
    }

    // MARK: - File Helpers

    private static func makeTempURL(prefix: String, ext: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)")
            .appendingPathExtension(ext)
    }

    private static func fileSize(at url: URL) -> Int64 {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber
        else {
            return 0
        }
        return size.int64Value
    }
}
