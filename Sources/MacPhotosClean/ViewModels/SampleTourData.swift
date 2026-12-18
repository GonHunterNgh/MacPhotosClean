import Foundation
@preconcurrency import AppKit
import CoreGraphics
import CoreText
import MacPhotosCore

/// Complete in-memory sample dataset used ONLY while the Interactive Walkthrough runs on an unscanned library.
/// All IDs are prefixed with `sample://` and NEVER touch PhotoKit or SQLite.
public struct SampleTourPayload {
    public let allPhotos: [PhotoItem]
    public let junkItems: [JunkItem]
    public let emptyAlbums: [AlbumInfo]
    public let similarGroups: [SimilarGroup]
    public let personClusters: [PersonCluster]
    public let faceCandidates: [FaceCandidateCard]
    public let visualSearchQueryAssetID: String
    public let visualSearchQueryImage: NSImage?
    public let visualSearchMatches: [VisualSearchMatch]
    public let compressionCandidates: [PhotoItem]
    public let storageBreakdown: StorageBreakdown
    public let storyPickedPhotos: [PhotoItem]
    public let imagesByID: [String: NSImage]
    public let faceCropsByAsset: [String: [FaceCropRecord]]
}

public enum SampleTourData {
    public static let idPrefix = "sample://"

    public static func isSampleID(_ id: String) -> Bool {
        id.hasPrefix(idPrefix)
    }

    public static func buildPayload(lang: AppLanguage) -> SampleTourPayload {
        let now = Date()
        func hoursAgo(_ hours: Double) -> Date {
            now.addingTimeInterval(-hours * 3600)
        }

        let beachID = "\(idPrefix)beach-sunset"
        let coupleID = "\(idPrefix)couple-portrait"
        let minhID = "\(idPrefix)solo-minh"
        let linhID = "\(idPrefix)solo-linh"
        let burst1ID = "\(idPrefix)burst-1"
        let burst2ID = "\(idPrefix)burst-2"
        let burst3ID = "\(idPrefix)burst-3"
        let receiptID = "\(idPrefix)receipt-wifi"
        let blurryID = "\(idPrefix)blurry-night"
        let video4kID = "\(idPrefix)video-4k"
        let liveCafeID = "\(idPrefix)live-cafe"
        let rawMountainID = "\(idPrefix)raw-mountain"

        let beach = PhotoItem(
            id: beachID,
            creationDate: hoursAgo(48),
            pixelWidth: 4032,
            pixelHeight: 3024,
            isFavorite: true,
            estimatedFileSize: 4_850_000,
            qualityScore: 0.91,
            aestheticScore: 0.89,
            hasFaces: false,
            scoreBreakdown: PhotoScoreBreakdown(
                aestheticNorm: 0.92,
                sharpnessNorm: 0.88,
                faceCount: 0,
                resolutionNorm: 0.95,
                summaryTags: ["Hoàng hôn", "Ánh sáng đẹp"]
            ),
            categories: [.travelNature],
            rawLabels: ["beach", "ocean", "sunset", "sky", "coast"]
        )

        let couple = PhotoItem(
            id: coupleID,
            creationDate: hoursAgo(47.5),
            pixelWidth: 4032,
            pixelHeight: 3024,
            isFavorite: true,
            estimatedFileSize: 5_400_000,
            qualityScore: 0.93,
            aestheticScore: 0.90,
            faceQualityScore: 0.92,
            hasFaces: true,
            scoreBreakdown: PhotoScoreBreakdown(
                aestheticNorm: 0.91,
                sharpnessNorm: 0.92,
                faceQualityNorm: 0.93,
                faceSharpnessNorm: 0.91,
                eyesOpenScore: 0.96,
                hasClosedEyes: false,
                faceCount: 2,
                resolutionNorm: 0.95,
                summaryTags: ["Mặt nét", "Mắt mở"]
            ),
            categories: [.people, .travelNature],
            rawLabels: ["person", "portrait", "couple", "beach", "outdoor"]
        )

        let minh = PhotoItem(
            id: minhID,
            creationDate: hoursAgo(36),
            pixelWidth: 3024,
            pixelHeight: 4032,
            estimatedFileSize: 3_600_000,
            qualityScore: 0.89,
            aestheticScore: 0.86,
            faceQualityScore: 0.90,
            hasFaces: true,
            scoreBreakdown: PhotoScoreBreakdown(
                aestheticNorm: 0.86,
                sharpnessNorm: 0.90,
                faceQualityNorm: 0.91,
                faceSharpnessNorm: 0.89,
                eyesOpenScore: 0.95,
                hasClosedEyes: false,
                faceCount: 1,
                resolutionNorm: 0.92,
                summaryTags: ["Mặt nét", "Mắt mở"]
            ),
            categories: [.people],
            rawLabels: ["person", "portrait", "smile"]
        )

        let linh = PhotoItem(
            id: linhID,
            creationDate: hoursAgo(30),
            pixelWidth: 3024,
            pixelHeight: 4032,
            isFavorite: true,
            estimatedFileSize: 3_950_000,
            qualityScore: 0.92,
            aestheticScore: 0.90,
            faceQualityScore: 0.93,
            hasFaces: true,
            scoreBreakdown: PhotoScoreBreakdown(
                aestheticNorm: 0.91,
                sharpnessNorm: 0.91,
                faceQualityNorm: 0.94,
                faceSharpnessNorm: 0.92,
                eyesOpenScore: 0.97,
                hasClosedEyes: false,
                faceCount: 1,
                resolutionNorm: 0.92,
                summaryTags: ["Mặt nét", "Mắt mở"]
            ),
            categories: [.people],
            rawLabels: ["person", "portrait", "outdoor"]
        )

        let burst1 = PhotoItem(
            id: burst1ID,
            creationDate: hoursAgo(18),
            pixelWidth: 4032,
            pixelHeight: 3024,
            isFavorite: true,
            estimatedFileSize: 4_200_000,
            qualityScore: 0.88,
            aestheticScore: 0.87,
            faceQualityScore: 0.90,
            hasFaces: true,
            scoreBreakdown: PhotoScoreBreakdown(
                aestheticNorm: 0.88,
                sharpnessNorm: 0.90,
                faceQualityNorm: 0.91,
                faceSharpnessNorm: 0.90,
                eyesOpenScore: 0.96,
                hasClosedEyes: false,
                faceCount: 1,
                resolutionNorm: 0.95,
                summaryTags: ["Mặt nét", "Mắt mở"]
            ),
            categories: [.people],
            rawLabels: ["person", "portrait", "outdoor"]
        )

        let burst2 = PhotoItem(
            id: burst2ID,
            creationDate: hoursAgo(17.99),
            pixelWidth: 4032,
            pixelHeight: 3024,
            estimatedFileSize: 4_150_000,
            qualityScore: 0.72,
            aestheticScore: 0.74,
            faceQualityScore: 0.75,
            hasFaces: true,
            scoreBreakdown: PhotoScoreBreakdown(
                aestheticNorm: 0.74,
                sharpnessNorm: 0.71,
                faceQualityNorm: 0.75,
                faceSharpnessNorm: 0.72,
                eyesOpenScore: 0.85,
                hasClosedEyes: false,
                faceCount: 1,
                resolutionNorm: 0.95,
                summaryTags: ["Hơi rung"]
            ),
            categories: [.people],
            rawLabels: ["person", "portrait", "outdoor"]
        )

        let burst3 = PhotoItem(
            id: burst3ID,
            creationDate: hoursAgo(17.98),
            pixelWidth: 4032,
            pixelHeight: 3024,
            estimatedFileSize: 4_100_000,
            qualityScore: 0.46,
            aestheticScore: 0.58,
            faceQualityScore: 0.44,
            hasFaces: true,
            scoreBreakdown: PhotoScoreBreakdown(
                aestheticNorm: 0.58,
                sharpnessNorm: 0.62,
                faceQualityNorm: 0.45,
                faceSharpnessNorm: 0.60,
                eyesOpenScore: 0.12,
                hasClosedEyes: true,
                faceCount: 1,
                resolutionNorm: 0.95,
                summaryTags: ["Nhắm mắt"]
            ),
            categories: [.people],
            rawLabels: ["person", "portrait", "outdoor"]
        )

        let receipt = PhotoItem(
            id: receiptID,
            creationDate: hoursAgo(14),
            pixelWidth: 1170,
            pixelHeight: 2532,
            isScreenshot: true,
            estimatedFileSize: 1_950_000,
            qualityScore: 0.42,
            hasFaces: false,
            categories: [.documentsText],
            ocrText: "WiFi: StudioCafe / Pass: 20268888 — Hoa don #1042: 145,000 VND",
            rawLabels: ["document", "receipt", "text", "screenshot"]
        )

        let blurry = PhotoItem(
            id: blurryID,
            creationDate: hoursAgo(10),
            pixelWidth: 4032,
            pixelHeight: 3024,
            estimatedFileSize: 3_100_000,
            qualityScore: 0.21,
            hasFaces: false,
            scoreBreakdown: PhotoScoreBreakdown(
                aestheticNorm: 0.24,
                sharpnessNorm: 0.14,
                faceCount: 0,
                resolutionNorm: 0.90,
                exposurePenalty: 0.25,
                summaryTags: ["Ảnh mờ", "Thiếu sáng"]
            ),
            categories: [.other],
            rawLabels: ["night", "blur"]
        )

        let video4k = PhotoItem(
            id: video4kID,
            creationDate: hoursAgo(8),
            pixelWidth: 3840,
            pixelHeight: 2160,
            isVideo: true,
            duration: 94,
            estimatedFileSize: 420_000_000,
            qualityScore: 0.82,
            hasFaces: false,
            categories: [.video, .travelNature],
            rawLabels: ["video", "beach", "travel"]
        )

        let liveCafe = PhotoItem(
            id: liveCafeID,
            creationDate: hoursAgo(6),
            pixelWidth: 4032,
            pixelHeight: 3024,
            estimatedFileSize: 8_600_000,
            qualityScore: 0.86,
            aestheticScore: 0.85,
            hasFaces: false,
            categories: [.food],
            isLivePhoto: true,
            rawLabels: ["coffee", "cafe", "drink", "food", "table"]
        )

        let rawMountain = PhotoItem(
            id: rawMountainID,
            creationDate: hoursAgo(3),
            pixelWidth: 6000,
            pixelHeight: 4000,
            isFavorite: true,
            estimatedFileSize: 28_400_000,
            qualityScore: 0.90,
            aestheticScore: 0.91,
            hasFaces: false,
            categories: [.travelNature],
            isRAW: true,
            rawLabels: ["mountain", "sky", "nature", "landscape"]
        )

        let allPhotos = [
            rawMountain, liveCafe, video4k, blurry, receipt,
            burst1, burst2, burst3, linh, minh, couple, beach
        ]

        let junkItems: [JunkItem] = [
            JunkItem(
                photo: receipt,
                category: .screenshot,
                reason: L("Ảnh chụp màn hình (chứa chữ OCR Wi-Fi / hóa đơn)", "Screenshot (contains Wi-Fi / receipt OCR text)", lang: lang)
            ),
            JunkItem(
                photo: blurry,
                category: .blurryOrLowQuality,
                reason: L("Ảnh mờ / thiếu sáng (điểm 21%)", "Blurry / underexposed (score 21%)", lang: lang)
            ),
            JunkItem(
                photo: video4k,
                category: .largeVideo,
                reason: L("Video 4K dung lượng lớn (420 MB)", "Heavy 4K video (420 MB)", lang: lang)
            )
        ]

        let emptyAlbums: [AlbumInfo] = [
            AlbumInfo(id: "\(idPrefix)album-instagram", title: "Instagram", count: 0),
            AlbumInfo(id: "\(idPrefix)album-capcut", title: "CapCut", count: 0)
        ]

        let similarGroup = SimilarGroup(
            items: [burst1, burst2, burst3],
            recommendedKeepID: burst1ID,
            captureDate: burst1.creationDate
        )

        let minhBox = CGRect(x: 0.30, y: 0.42, width: 0.40, height: 0.40)
        let linhBox = CGRect(x: 0.30, y: 0.42, width: 0.40, height: 0.40)
        let coupleLeftBox = CGRect(x: 0.16, y: 0.42, width: 0.30, height: 0.36)
        let coupleRightBox = CGRect(x: 0.54, y: 0.42, width: 0.30, height: 0.36)

        let personClusters: [PersonCluster] = [
            PersonCluster(
                id: "\(idPrefix)person-linh",
                displayName: "Linh",
                representativeAssetID: linhID,
                representativeFaceBox: linhBox,
                assetIDs: [linhID, coupleID, burst1ID, burst2ID, burst3ID]
            ),
            PersonCluster(
                id: "\(idPrefix)person-minh",
                displayName: "Minh",
                representativeAssetID: minhID,
                representativeFaceBox: minhBox,
                assetIDs: [minhID, coupleID]
            )
        ]

        let faceCandidates: [FaceCandidateCard] = [
            FaceCandidateCard(
                seed: FaceSeed(assetID: linhID, faceIndex: 0, boundingBox: linhBox),
                photoCount: 5,
                sourceClusterID: "\(idPrefix)person-linh",
                displayLabel: "Linh"
            ),
            FaceCandidateCard(
                seed: FaceSeed(assetID: minhID, faceIndex: 0, boundingBox: minhBox),
                photoCount: 2,
                sourceClusterID: "\(idPrefix)person-minh",
                displayLabel: "Minh"
            ),
            FaceCandidateCard(
                seed: FaceSeed(assetID: coupleID, faceIndex: 0, boundingBox: coupleLeftBox),
                photoCount: 2,
                sourceClusterID: "\(idPrefix)person-minh",
                displayLabel: "Minh (Couple)"
            ),
            FaceCandidateCard(
                seed: FaceSeed(assetID: coupleID, faceIndex: 1, boundingBox: coupleRightBox),
                photoCount: 5,
                sourceClusterID: "\(idPrefix)person-linh",
                displayLabel: "Linh (Couple)"
            ),
            FaceCandidateCard(
                seed: FaceSeed(assetID: burst1ID, faceIndex: 0, boundingBox: linhBox),
                photoCount: 3,
                sourceClusterID: "\(idPrefix)person-linh",
                displayLabel: "Linh (Burst)"
            )
        ]

        let faceCropsByAsset: [String: [FaceCropRecord]] = [
            linhID: [FaceCropRecord(boundingBox: linhBox, featurePrintData: Data())],
            minhID: [FaceCropRecord(boundingBox: minhBox, featurePrintData: Data())],
            coupleID: [
                FaceCropRecord(boundingBox: coupleLeftBox, featurePrintData: Data()),
                FaceCropRecord(boundingBox: coupleRightBox, featurePrintData: Data())
            ],
            burst1ID: [FaceCropRecord(boundingBox: linhBox, featurePrintData: Data())],
            burst2ID: [FaceCropRecord(boundingBox: linhBox, featurePrintData: Data())],
            burst3ID: [FaceCropRecord(boundingBox: linhBox, featurePrintData: Data())]
        ]

        let imagesByID: [String: NSImage] = [
            beachID: renderSceneCard(
                topColor: (0.16, 0.24, 0.48),
                bottomColor: (0.93, 0.52, 0.31),
                accentColor: (0.99, 0.84, 0.48),
                title: "BEACH SUNSET",
                subtitle: "4032 x 3024 · Travel",
                style: .beach
            ),
            coupleID: renderSceneCard(
                topColor: (0.20, 0.34, 0.54),
                bottomColor: (0.48, 0.34, 0.62),
                accentColor: (0.96, 0.78, 0.66),
                title: "COUPLE PORTRAIT",
                subtitle: "2 Faces · 93%",
                style: .couple
            ),
            minhID: renderSceneCard(
                topColor: (0.18, 0.35, 0.46),
                bottomColor: (0.12, 0.22, 0.32),
                accentColor: (0.94, 0.78, 0.65),
                title: "MINH",
                subtitle: "Solo Portrait · 89%",
                style: .soloMale
            ),
            linhID: renderSceneCard(
                topColor: (0.44, 0.24, 0.48),
                bottomColor: (0.24, 0.16, 0.36),
                accentColor: (0.97, 0.80, 0.72),
                title: "LINH",
                subtitle: "Solo Portrait · 92%",
                style: .soloFemale
            ),
            burst1ID: renderSceneCard(
                topColor: (0.19, 0.44, 0.46),
                bottomColor: (0.15, 0.28, 0.36),
                accentColor: (0.98, 0.82, 0.72),
                title: "BURST #1 · BEST",
                subtitle: "Sharp · Eyes Open · 88%",
                style: .soloFemale
            ),
            burst2ID: renderSceneCard(
                topColor: (0.22, 0.40, 0.44),
                bottomColor: (0.17, 0.26, 0.34),
                accentColor: (0.94, 0.78, 0.69),
                title: "BURST #2",
                subtitle: "Slight Motion · 72%",
                style: .soloFemale
            ),
            burst3ID: renderSceneCard(
                topColor: (0.25, 0.34, 0.39),
                bottomColor: (0.18, 0.23, 0.30),
                accentColor: (0.86, 0.72, 0.64),
                title: "BURST #3",
                subtitle: "Closed Eyes · 46%",
                style: .closedEyes
            ),
            receiptID: renderSceneCard(
                topColor: (0.93, 0.94, 0.96),
                bottomColor: (0.86, 0.88, 0.92),
                accentColor: (0.25, 0.30, 0.40),
                title: "WiFi: StudioCafe",
                subtitle: "Pass: 20268888 · 145k",
                style: .receipt
            ),
            blurryID: renderSceneCard(
                topColor: (0.11, 0.12, 0.15),
                bottomColor: (0.06, 0.07, 0.09),
                accentColor: (0.38, 0.40, 0.46),
                title: "LOW LIGHT BLUR",
                subtitle: "Sharpness 14%",
                style: .blurry
            ),
            video4kID: renderSceneCard(
                topColor: (0.13, 0.22, 0.42),
                bottomColor: (0.08, 0.12, 0.24),
                accentColor: (0.48, 0.62, 0.98),
                title: "4K VIDEO · 1:34",
                subtitle: "420 MB · H.265 Ready",
                style: .video
            ),
            liveCafeID: renderSceneCard(
                topColor: (0.46, 0.30, 0.20),
                bottomColor: (0.26, 0.16, 0.11),
                accentColor: (0.96, 0.86, 0.72),
                title: "LIVE · CAFE",
                subtitle: "8.6 MB · Live Photo",
                style: .cafe
            ),
            rawMountainID: renderSceneCard(
                topColor: (0.18, 0.36, 0.56),
                bottomColor: (0.14, 0.26, 0.22),
                accentColor: (0.86, 0.93, 0.98),
                title: "ALPINE RAW",
                subtitle: "28.4 MB · 24MP DNG",
                style: .mountain
            )
        ]

        let visualSearchMatches: [VisualSearchMatch] = [
            VisualSearchMatch(photo: burst1, distance: 0.04, similarityPercent: 97),
            VisualSearchMatch(photo: burst2, distance: 0.16, similarityPercent: 88),
            VisualSearchMatch(photo: burst3, distance: 0.24, similarityPercent: 82),
            VisualSearchMatch(photo: linh, distance: 0.36, similarityPercent: 74)
        ]

        let compressionCandidates = [video4k, rawMountain, liveCafe, couple, beach]
        let storageBreakdown = VisionAnalyzerService.computeStorageBreakdown(
            items: allPhotos,
            junkItems: junkItems,
            similarGroups: [similarGroup]
        )
        let storyPickedPhotos = [beach, couple, minh, linh, burst1, liveCafe, rawMountain]

        return SampleTourPayload(
            allPhotos: allPhotos,
            junkItems: junkItems,
            emptyAlbums: emptyAlbums,
            similarGroups: [similarGroup],
            personClusters: personClusters,
            faceCandidates: faceCandidates,
            visualSearchQueryAssetID: burst1ID,
            visualSearchQueryImage: imagesByID[burst1ID],
            visualSearchMatches: visualSearchMatches,
            compressionCandidates: compressionCandidates,
            storageBreakdown: storageBreakdown,
            storyPickedPhotos: storyPickedPhotos,
            imagesByID: imagesByID,
            faceCropsByAsset: faceCropsByAsset
        )
    }

    // MARK: - Stylized Vector CoreGraphics Renderer (Fast, Zero Disk I/O, Crisp Retina)

    private enum SceneStyle {
        case beach
        case couple
        case soloMale
        case soloFemale
        case closedEyes
        case receipt
        case blurry
        case video
        case cafe
        case mountain
    }

    private static func renderSceneCard(
        topColor: (CGFloat, CGFloat, CGFloat),
        bottomColor: (CGFloat, CGFloat, CGFloat),
        accentColor: (CGFloat, CGFloat, CGFloat),
        title: String,
        subtitle: String,
        style: SceneStyle
    ) -> NSImage {
        let width = 360
        let height = 280
        let w = CGFloat(width)
        let h = CGFloat(height)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return NSImage(size: NSSize(width: w, height: h))
        }

        // Background gradient
        let c1 = CGColor(colorSpace: colorSpace, components: [topColor.0, topColor.1, topColor.2, 1])!
        let c2 = CGColor(colorSpace: colorSpace, components: [bottomColor.0, bottomColor.1, bottomColor.2, 1])!
        if let grad = CGGradient(colorsSpace: colorSpace, colors: [c2, c1] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: h), options: [])
        }

        let accent = CGColor(colorSpace: colorSpace, components: [accentColor.0, accentColor.1, accentColor.2, 0.92])!

        switch style {
        case .beach:
            // Sun disc + ocean horizon + wave bands
            ctx.setFillColor(accent)
            ctx.fillEllipse(in: CGRect(x: w * 0.56, y: h * 0.44, width: 72, height: 72))
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.10, 0.25, 0.42, 0.85])!)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h * 0.42))
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.98, 0.72, 0.42, 0.45])!)
            ctx.fill(CGRect(x: w * 0.48, y: h * 0.30, width: 120, height: 8))
            ctx.fill(CGRect(x: w * 0.54, y: h * 0.20, width: 80, height: 6))

        case .mountain:
            // Layered mountain peaks + sun
            ctx.setFillColor(accent)
            ctx.fillEllipse(in: CGRect(x: w * 0.72, y: h * 0.68, width: 42, height: 42))
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.16, 0.26, 0.34, 0.92])!)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: 0, y: 0))
            ctx.addLine(to: CGPoint(x: w * 0.35, y: h * 0.66))
            ctx.addLine(to: CGPoint(x: w * 0.70, y: 0))
            ctx.closePath()
            ctx.fillPath()
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.10, 0.20, 0.24, 0.95])!)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: w * 0.30, y: 0))
            ctx.addLine(to: CGPoint(x: w * 0.72, y: h * 0.58))
            ctx.addLine(to: CGPoint(x: w, y: 0))
            ctx.closePath()
            ctx.fillPath()

        case .couple:
            drawStylizedPortrait(in: ctx, colorSpace: colorSpace, centerX: w * 0.34, headY: h * 0.60, radius: 34, skin: accent, closedEyes: false)
            drawStylizedPortrait(in: ctx, colorSpace: colorSpace, centerX: w * 0.66, headY: h * 0.58, radius: 34, skin: accent, closedEyes: false)

        case .soloMale, .soloFemale:
            drawStylizedPortrait(in: ctx, colorSpace: colorSpace, centerX: w * 0.50, headY: h * 0.60, radius: 44, skin: accent, closedEyes: false)

        case .closedEyes:
            drawStylizedPortrait(in: ctx, colorSpace: colorSpace, centerX: w * 0.50, headY: h * 0.60, radius: 44, skin: accent, closedEyes: true)

        case .receipt:
            // Paper card with clean text lines
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.96])!)
            let card = CGRect(x: 42, y: 62, width: w - 84, height: h - 92)
            ctx.fill(card)
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.22, 0.26, 0.36, 0.80])!)
            ctx.fill(CGRect(x: 64, y: h - 72, width: 150, height: 10))
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.46, 0.50, 0.60, 0.55])!)
            ctx.fill(CGRect(x: 64, y: h - 98, width: 200, height: 7))
            ctx.fill(CGRect(x: 64, y: h - 118, width: 175, height: 7))
            ctx.fill(CGRect(x: 64, y: h - 138, width: 210, height: 7))
            ctx.fill(CGRect(x: 64, y: h - 166, width: 130, height: 9))

        case .blurry:
            // Soft unfocused bokeh circles
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.55, 0.58, 0.66, 0.22])!)
            ctx.fillEllipse(in: CGRect(x: 50, y: 110, width: 110, height: 110))
            ctx.fillEllipse(in: CGRect(x: 160, y: 80, width: 140, height: 140))
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.75, 0.66, 0.52, 0.16])!)
            ctx.fillEllipse(in: CGRect(x: 110, y: 120, width: 90, height: 90))

        case .video:
            // Clean cinema play badge
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.16])!)
            ctx.fillEllipse(in: CGRect(x: w * 0.5 - 38, y: h * 0.56 - 38, width: 76, height: 76))
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.92])!)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: w * 0.5 - 12, y: h * 0.56 - 18))
            ctx.addLine(to: CGPoint(x: w * 0.5 + 22, y: h * 0.56))
            ctx.addLine(to: CGPoint(x: w * 0.5 - 12, y: h * 0.56 + 18))
            ctx.closePath()
            ctx.fillPath()

        case .cafe:
            // Minimal latte cup from top view
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.96, 0.94, 0.90, 0.92])!)
            ctx.fillEllipse(in: CGRect(x: w * 0.5 - 52, y: h * 0.56 - 52, width: 104, height: 104))
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.52, 0.34, 0.20, 0.95])!)
            ctx.fillEllipse(in: CGRect(x: w * 0.5 - 40, y: h * 0.56 - 40, width: 80, height: 80))
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.96, 0.90, 0.82, 0.85])!)
            ctx.fillEllipse(in: CGRect(x: w * 0.5 - 16, y: h * 0.56 - 12, width: 32, height: 24))
        }

        // Bottom scrim + crisp label
        let scrim = CGColor(colorSpace: colorSpace, components: [0.04, 0.05, 0.09, 0.72])!
        ctx.setFillColor(scrim)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: 54))

        drawText(title, in: ctx, x: 14, y: 28, fontSize: 13, bold: true, colorSpace: colorSpace, alpha: 0.96)
        drawText(subtitle, in: ctx, x: 14, y: 11, fontSize: 10.5, bold: false, colorSpace: colorSpace, alpha: 0.78)

        guard let cgImage = ctx.makeImage() else {
            return NSImage(size: NSSize(width: w, height: h))
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: w, height: h))
    }

    private static func drawStylizedPortrait(
        in ctx: CGContext,
        colorSpace: CGColorSpace,
        centerX: CGFloat,
        headY: CGFloat,
        radius: CGFloat,
        skin: CGColor,
        closedEyes: Bool
    ) {
        // Shoulders
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.22])!)
        ctx.fillEllipse(in: CGRect(x: centerX - radius * 1.45, y: headY - radius * 2.55, width: radius * 2.9, height: radius * 1.85))
        // Head
        ctx.setFillColor(skin)
        ctx.fillEllipse(in: CGRect(x: centerX - radius, y: headY - radius, width: radius * 2, height: radius * 2))
        // Eyes
        let eyeColor = CGColor(colorSpace: colorSpace, components: [0.14, 0.14, 0.18, 0.85])!
        ctx.setFillColor(eyeColor)
        ctx.setStrokeColor(eyeColor)
        let eyeY = headY + radius * 0.10
        let eyeOffset = radius * 0.34
        if closedEyes {
            ctx.setLineWidth(2.5)
            ctx.move(to: CGPoint(x: centerX - eyeOffset - 6, y: eyeY))
            ctx.addLine(to: CGPoint(x: centerX - eyeOffset + 6, y: eyeY))
            ctx.move(to: CGPoint(x: centerX + eyeOffset - 6, y: eyeY))
            ctx.addLine(to: CGPoint(x: centerX + eyeOffset + 6, y: eyeY))
            ctx.strokePath()
        } else {
            ctx.fillEllipse(in: CGRect(x: centerX - eyeOffset - 4, y: eyeY - 4, width: 8, height: 8))
            ctx.fillEllipse(in: CGRect(x: centerX + eyeOffset - 4, y: eyeY - 4, width: 8, height: 8))
        }
    }

    private static func drawText(
        _ text: String,
        in ctx: CGContext,
        x: CGFloat,
        y: CGFloat,
        fontSize: CGFloat,
        bold: Bool,
        colorSpace: CGColorSpace,
        alpha: CGFloat
    ) {
        let font = CTFontCreateWithName((bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString, fontSize, nil)
        let color = CGColor(colorSpace: colorSpace, components: [1, 1, 1, alpha])!
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        ctx.saveGState()
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
