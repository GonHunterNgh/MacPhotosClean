import Foundation
import CoreGraphics
@preconcurrency import CoreML
import CoreVideo
@preconcurrency import Vision
import Accelerate

public final class FaceIdentityService: @unchecked Sendable {
    public static let shared = FaceIdentityService()
    public static let embeddingDimension = 512

    /// Standard InsightFace / ArcFace 5-point reference coordinates in 112x112 top-left space:
    /// [leftEye, rightEye, noseTip, leftMouthCorner, rightMouthCorner]
    public static let canonicalArcFacePoints112: [CGPoint] = [
        CGPoint(x: 38.2946, y: 51.6963),
        CGPoint(x: 73.5318, y: 51.5014),
        CGPoint(x: 56.0252, y: 71.7366),
        CGPoint(x: 41.5493, y: 92.3655),
        CGPoint(x: 70.7299, y: 92.2041)
    ]

    public let inputEdge: Int
    public let modelDisplayName: String
    public var isModelAvailable: Bool { model != nil }

    private let model: MLModel?
    private let inputFeatureName: String
    private let outputFeatureName: String

    public init(modelURL: URL? = nil) {
        let resolvedURL = modelURL ?? Self.resolveCompiledModelURL()
        let loadedMeta = resolvedURL.flatMap { Self.loadMetadata(near: $0) }

        var loadedModel: MLModel?
        if let url = resolvedURL {
            let config = MLModelConfiguration()
            config.computeUnits = .all
            loadedModel = try? MLModel(contentsOf: url, configuration: config)
        }

        self.model = loadedModel

        if let model = loadedModel {
            let desc = model.modelDescription
            if let explicitInput = loadedMeta?.inputName, desc.inputDescriptionsByName[explicitInput] != nil {
                self.inputFeatureName = explicitInput
            } else if desc.inputDescriptionsByName["face_image"] != nil {
                self.inputFeatureName = "face_image"
            } else {
                self.inputFeatureName = desc.inputDescriptionsByName.first(where: { $0.value.type == .image })?.key
                    ?? desc.inputDescriptionsByName.keys.first
                    ?? "face_image"
            }

            if let explicitOutput = loadedMeta?.outputName, desc.outputDescriptionsByName[explicitOutput] != nil {
                self.outputFeatureName = explicitOutput
            } else if desc.outputDescriptionsByName["embedding"] != nil {
                self.outputFeatureName = "embedding"
            } else {
                self.outputFeatureName = desc.outputDescriptionsByName.first(where: { $0.value.type == .multiArray })?.key
                    ?? desc.outputDescriptionsByName.keys.first
                    ?? "embedding"
            }

            if let imageConstraint = desc.inputDescriptionsByName[self.inputFeatureName]?.imageConstraint,
               imageConstraint.pixelsWide > 0 {
                self.inputEdge = imageConstraint.pixelsWide
            } else {
                self.inputEdge = loadedMeta?.inputEdge ?? 112
            }

            self.modelDisplayName = loadedMeta?.modelDisplayName ?? "ArcFace MobileFaceNet (512-D)"
        } else {
            self.inputFeatureName = "face_image"
            self.outputFeatureName = "embedding"
            self.inputEdge = loadedMeta?.inputEdge ?? 112
            self.modelDisplayName = loadedMeta?.modelDisplayName ?? "ArcFace MobileFaceNet (512-D)"
        }
    }

    // MARK: - Model Discovery

    private struct ModelMeta: Decodable {
        let modelDisplayName: String?
        let inputName: String?
        let outputName: String?
        let inputEdge: Int?

        private enum CodingKeys: String, CodingKey {
            case modelDisplayName = "model_display_name"
            case inputName = "input_name"
            case outputName = "output_name"
            case inputEdge = "input_edge"
        }
    }

    private static func loadMetadata(near compiledModelURL: URL) -> ModelMeta? {
        let metaURL = compiledModelURL.deletingLastPathComponent().appendingPathComponent("model_meta.json")
        guard let data = try? Data(contentsOf: metaURL) else { return nil }
        return try? JSONDecoder().decode(ModelMeta.self, from: data)
    }

    private static func resolveCompiledModelURL() -> URL? {
        let fm = FileManager.default

        // 1. App bundle: Contents/Resources/Models/FaceIdentity.mlmodelc
        if let url = Bundle.main.url(
            forResource: "FaceIdentity",
            withExtension: "mlmodelc",
            subdirectory: "Models"
        ), fm.fileExists(atPath: url.path) {
            return url
        }

        // 2. App bundle root: Contents/Resources/FaceIdentity.mlmodelc
        if let url = Bundle.main.url(
            forResource: "FaceIdentity",
            withExtension: "mlmodelc"
        ), fm.fileExists(atPath: url.path) {
            return url
        }

        // 3. Package root relative to #filePath (works in `swift test` and CLI runs)
        let sourceFileURL = URL(fileURLWithPath: #filePath)
        let packageRootURL = sourceFileURL
            .deletingLastPathComponent() // Services
            .deletingLastPathComponent() // MacPhotosCore
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // repo root
        let workspaceModelURL = packageRootURL
            .appendingPathComponent("Resources")
            .appendingPathComponent("Models")
            .appendingPathComponent("FaceIdentity.mlmodelc")
        if fm.fileExists(atPath: workspaceModelURL.path) {
            return workspaceModelURL
        }

        // 4. Working directory fallback
        let cwdModelURL = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("Resources")
            .appendingPathComponent("Models")
            .appendingPathComponent("FaceIdentity.mlmodelc")
        if fm.fileExists(atPath: cwdModelURL.path) {
            return cwdModelURL
        }

        return nil
    }

    // MARK: - 5-Point Similarity Face Alignment

    /// Fits an orientation-preserving 2D similarity transform (uniform scale, rotation, translation)
    /// mapping `src[i]` -> `dst[i]` in least-squares sense.
    public static func fitSimilarityTransform(
        src: [CGPoint],
        dst: [CGPoint]
    ) -> CGAffineTransform? {
        let n = src.count
        guard n == dst.count, n >= 2 else { return nil }

        var meanSrcX = 0.0
        var meanSrcY = 0.0
        var meanDstX = 0.0
        var meanDstY = 0.0

        for i in 0..<n {
            meanSrcX += Double(src[i].x)
            meanSrcY += Double(src[i].y)
            meanDstX += Double(dst[i].x)
            meanDstY += Double(dst[i].y)
        }

        let invN = 1.0 / Double(n)
        meanSrcX *= invN
        meanSrcY *= invN
        meanDstX *= invN
        meanDstY *= invN

        var denom = 0.0
        var sumA = 0.0
        var sumB = 0.0

        for i in 0..<n {
            let ux = Double(src[i].x) - meanSrcX
            let uy = Double(src[i].y) - meanSrcY
            let vx = Double(dst[i].x) - meanDstX
            let vy = Double(dst[i].y) - meanDstY

            denom += ux * ux + uy * uy
            sumA += ux * vx + uy * vy
            sumB += ux * vy - uy * vx
        }

        guard denom > 1e-10, denom.isFinite else { return nil }

        let a = sumA / denom
        let b = sumB / denom
        let scaleSq = a * a + b * b
        guard scaleSq > 1e-10, scaleSq.isFinite else { return nil }

        let tx = meanDstX - (a * meanSrcX - b * meanSrcY)
        let ty = meanDstY - (b * meanSrcX + a * meanSrcY)
        guard tx.isFinite, ty.isFinite else { return nil }

        return CGAffineTransform(a: a, b: b, c: -b, d: a, tx: tx, ty: ty)
    }

    /// Aligns a detected face to the canonical ArcFace 5-point template using a 2D similarity transform.
    /// Falls back to a gently padded tight bounding-box crop if landmarks are unavailable.
    public static func alignFace(
        from cgImage: CGImage,
        faceObservation: VNFaceObservation,
        outputSize: Int
    ) -> CGImage? {
        guard outputSize > 0, cgImage.width > 0, cgImage.height > 0 else {
            return nil
        }

        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        let bbox = faceObservation.boundingBox

        if let landmarks = faceObservation.landmarks,
           let srcPointsBL = extractFiveKeypointsBottomLeft(
            landmarks: landmarks,
            boundingBox: bbox,
            imageWidth: imgW,
            imageHeight: imgH
           ) {
            let outF = CGFloat(outputSize)
            let scale = outF / 112.0
            // Convert top-left ArcFace reference coordinates to CGContext bottom-left coordinates.
            let dstPointsBL = canonicalArcFacePoints112.map { pt in
                CGPoint(x: pt.x * scale, y: outF - pt.y * scale)
            }

            if let transform = fitSimilarityTransform(src: srcPointsBL, dst: dstPointsBL),
               let aligned = renderTransformedFace(
                cgImage: cgImage,
                transform: transform,
                outputSize: outputSize
               ) {
                return aligned
            }
        }

        // Graceful fallback: 10% gently padded crop around faceObservation.boundingBox
        return fallbackTightCrop(from: cgImage, boundingBox: bbox, outputSize: outputSize)
    }

    private static func extractFiveKeypointsBottomLeft(
        landmarks: VNFaceLandmarks2D,
        boundingBox: CGRect,
        imageWidth: CGFloat,
        imageHeight: CGFloat
    ) -> [CGPoint]? {
        guard let leftEyeRegion = landmarks.leftEye, leftEyeRegion.pointCount > 0,
              let rightEyeRegion = landmarks.rightEye, rightEyeRegion.pointCount > 0,
              let outerLipsRegion = landmarks.outerLips, outerLipsRegion.pointCount >= 2
        else {
            return nil
        }

        func toImageBL(_ normalized: CGPoint) -> CGPoint {
            CGPoint(
                x: (boundingBox.minX + normalized.x * boundingBox.width) * imageWidth,
                y: (boundingBox.minY + normalized.y * boundingBox.height) * imageHeight
            )
        }

        func centroid(of region: VNFaceLandmarkRegion2D) -> CGPoint {
            let pts = region.normalizedPoints
            var sumX: CGFloat = 0
            var sumY: CGFloat = 0
            for pt in pts {
                sumX += pt.x
                sumY += pt.y
            }
            let count = CGFloat(max(1, pts.count))
            return toImageBL(CGPoint(x: sumX / count, y: sumY / count))
        }

        let leftEye = centroid(of: leftEyeRegion)
        let rightEye = centroid(of: rightEyeRegion)

        let nose: CGPoint
        if let noseRegion = landmarks.nose, noseRegion.pointCount > 0 {
            nose = centroid(of: noseRegion)
        } else if let noseCrest = landmarks.noseCrest, let tip = noseCrest.normalizedPoints.last {
            nose = toImageBL(tip)
        } else {
            return nil
        }

        // Project outerLips along eye-to-eye axis so corners remain accurate even on tilted heads.
        let axisX = rightEye.x - leftEye.x
        let axisY = rightEye.y - leftEye.y
        let axisLen = hypot(axisX, axisY)
        guard axisLen > 1e-3 else { return nil }
        let dirX = axisX / axisLen
        let dirY = axisY / axisLen

        let lipPointsBL = outerLipsRegion.normalizedPoints.map(toImageBL)
        var leftMouth = lipPointsBL[0]
        var rightMouth = lipPointsBL[0]
        var minProj = leftMouth.x * dirX + leftMouth.y * dirY
        var maxProj = minProj

        for pt in lipPointsBL.dropFirst() {
            let proj = pt.x * dirX + pt.y * dirY
            if proj < minProj {
                minProj = proj
                leftMouth = pt
            }
            if proj > maxProj {
                maxProj = proj
                rightMouth = pt
            }
        }

        return [leftEye, rightEye, nose, leftMouth, rightMouth]
    }

    private static func renderTransformedFace(
        cgImage: CGImage,
        transform: CGAffineTransform,
        outputSize: Int
    ) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: outputSize,
                height: outputSize,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }

        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: outputSize, height: outputSize))
        ctx.interpolationQuality = .high
        ctx.concatenate(transform)
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        return ctx.makeImage()
    }

    private static func fallbackTightCrop(
        from cgImage: CGImage,
        boundingBox: CGRect,
        outputSize: Int
    ) -> CGImage? {
        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)

        let padX = boundingBox.width * 0.10
        let padY = boundingBox.height * 0.10

        let normMinX = max(0, boundingBox.minX - padX)
        let normMaxX = min(1, boundingBox.maxX + padX)
        let normMinY = max(0, boundingBox.minY - padY)
        let normMaxY = min(1, boundingBox.maxY + padY)

        // Convert Vision bottom-left bbox to CGImage top-left crop rect
        let cropRect = CGRect(
            x: floor(normMinX * imgW),
            y: floor((1.0 - normMaxY) * imgH),
            width: max(1, ceil((normMaxX - normMinX) * imgW)),
            height: max(1, ceil((normMaxY - normMinY) * imgH))
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard cropRect.width >= 1, cropRect.height >= 1,
              let cropped = cgImage.cropping(to: cropRect)
        else {
            return nil
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: outputSize,
                height: outputSize,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: outputSize, height: outputSize))
        return ctx.makeImage()
    }

    // MARK: - CoreML Neural Engine Inference

    /// Runs CoreML inference on an aligned face image and returns a 2,048-byte packed
    /// L2-normalized 512-D Float32 embedding (`Data`).
    public func computeEmbeddingData(for alignedFace: CGImage) -> Data? {
        guard let model else { return nil }
        return autoreleasepool {
            guard let pixelBuffer = Self.makeBGRAPixelBuffer(
                from: alignedFace,
                width: inputEdge,
                height: inputEdge
            ) else {
                return nil
            }

            let featureValue = MLFeatureValue(pixelBuffer: pixelBuffer)
            guard let provider = try? MLDictionaryFeatureProvider(dictionary: [inputFeatureName: featureValue]),
                  let prediction = try? model.prediction(from: provider),
                  let multiArray = prediction.featureValue(for: outputFeatureName)?.multiArrayValue
            else {
                return nil
            }

            guard let rawVector = Self.extractFloatVector(from: multiArray),
                  rawVector.count == Self.embeddingDimension,
                  rawVector.allSatisfy(\.isFinite)
            else {
                return nil
            }

            let normalized = Self.l2Normalize(rawVector)
            var sumSq: Float = 0
            vDSP_svesq(normalized, 1, &sumSq, vDSP_Length(normalized.count))
            guard sumSq > 0.5, sumSq.isFinite else { return nil }

            return Self.packEmbedding(normalized)
        }
    }

    private static func makeBGRAPixelBuffer(
        from cgImage: CGImage,
        width: Int,
        height: Int
    ) -> CVPixelBuffer? {
        var pixelBufferOut: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]

        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBufferOut
        )
        guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else {
            return nil
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        else {
            return nil
        }

        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixelBuffer
    }

    private static func extractFloatVector(from multiArray: MLMultiArray) -> [Float]? {
        let count = multiArray.count
        guard count > 0 else { return nil }

        // Check whether the underlying storage is tightly packed (stride == 1 on innermost dim)
        let isContiguous: Bool = {
            let dims = multiArray.shape.map(\.intValue)
            let strides = multiArray.strides.map(\.intValue)
            guard dims.count == strides.count else { return false }
            var expectedStride = 1
            for i in stride(from: dims.count - 1, through: 0, by: -1) {
                if dims[i] > 1 && strides[i] != expectedStride {
                    return false
                }
                expectedStride *= max(1, dims[i])
            }
            return true
        }()

        if isContiguous {
            switch multiArray.dataType {
            case .float32:
                let ptr = multiArray.dataPointer.assumingMemoryBound(to: Float.self)
                return Array(UnsafeBufferPointer(start: ptr, count: count))
            case .float16:
                let ptr = multiArray.dataPointer.assumingMemoryBound(to: Float16.self)
                var result = [Float](repeating: 0, count: count)
                for i in 0..<count {
                    result[i] = Float(ptr[i])
                }
                return result
            case .double:
                let ptr = multiArray.dataPointer.assumingMemoryBound(to: Double.self)
                var result = [Float](repeating: 0, count: count)
                for i in 0..<count {
                    result[i] = Float(ptr[i])
                }
                return result
            default:
                break
            }
        }

        var fallback = [Float](repeating: 0, count: count)
        for i in 0..<count {
            fallback[i] = multiArray[i].floatValue
        }
        return fallback
    }

    // MARK: - Ultra-Fast vDSP Cosine Distance & Packing Helpers

    public static func l2Normalize(_ vector: [Float]) -> [Float] {
        guard !vector.isEmpty else { return [] }
        var sumSq: Float = 0
        vDSP_svesq(vector, 1, &sumSq, vDSP_Length(vector.count))
        let norm = sqrt(sumSq)
        guard norm > 1e-12, norm.isFinite else {
            return [Float](repeating: 0, count: vector.count)
        }
        var divisor = norm
        var normalized = [Float](repeating: 0, count: vector.count)
        vDSP_vsdiv(vector, 1, &divisor, &normalized, 1, vDSP_Length(vector.count))
        return normalized
    }

    public static func packEmbedding(_ vector: [Float]) -> Data {
        vector.withUnsafeBufferPointer { buffer in
            Data(buffer: buffer)
        }
    }

    public static func unpackEmbedding(_ data: Data) -> [Float]? {
        let stride = MemoryLayout<Float>.stride
        guard !data.isEmpty, data.count % stride == 0 else { return nil }
        let count = data.count / stride
        var vector = [Float](repeating: 0, count: count)
        vector.withUnsafeMutableBytes { dest in
            _ = data.copyBytes(to: dest)
        }
        return vector
    }

    /// Computes cosine distance (`1.0 - dot(a, b)`, clamped to `[0.0, 2.0]`) between two packed
    /// L2-normalized Float32 embeddings using `vDSP_dotpr`.
    public static func cosineDistance(_ a: Data, _ b: Data) -> Float? {
        let stride = MemoryLayout<Float>.stride
        guard a.count == b.count, a.count >= stride, a.count % stride == 0 else {
            return nil
        }

        let count = a.count / stride
        var dot: Float = 0

        let computedDirectly: Bool = a.withUnsafeBytes { rawA in
            b.withUnsafeBytes { rawB in
                guard let baseA = rawA.baseAddress, let baseB = rawB.baseAddress else {
                    return false
                }
                let alignMask = MemoryLayout<Float>.alignment - 1
                guard (Int(bitPattern: baseA) & alignMask) == 0,
                      (Int(bitPattern: baseB) & alignMask) == 0
                else {
                    return false
                }
                let ptrA = baseA.assumingMemoryBound(to: Float.self)
                let ptrB = baseB.assumingMemoryBound(to: Float.self)
                vDSP_dotpr(ptrA, 1, ptrB, 1, &dot, vDSP_Length(count))
                return true
            }
        }

        if !computedDirectly {
            guard let vecA = unpackEmbedding(a), let vecB = unpackEmbedding(b) else {
                return nil
            }
            vDSP_dotpr(vecA, 1, vecB, 1, &dot, vDSP_Length(count))
        }

        guard dot.isFinite else { return nil }
        return min(2.0, max(0.0, 1.0 - dot))
    }
}
