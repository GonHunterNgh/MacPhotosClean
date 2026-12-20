import Foundation
@preconcurrency import AppKit
import CoreGraphics

public enum PhotoAuthStatus: Sendable, Equatable {
    case notDetermined
    case authorized
    case limited
    case denied
    case restricted
}

public struct AlbumInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let count: Int

    public init(id: String, title: String, count: Int) {
        self.id = id
        self.title = title
        self.count = count
    }
}

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case vi
    case en

    public var id: String { rawValue }
}

public enum AutoMarkRule: String, CaseIterable, Identifiable, Codable, Sendable {
    case bestQuality
    case highestResolution
    case preferFavorites
    case preferRAW
    case preferNewest
    case preferOldest

    public var id: String { rawValue }

    public var displayNameVI: String {
        switch self {
        case .bestQuality: return "Đẹp nhất (AI + Mắt mở)"
        case .highestResolution: return "Độ phân giải cao nhất"
        case .preferFavorites: return "Ưu tiên Yêu thích"
        case .preferRAW: return "Ưu tiên RAW > JPEG"
        case .preferNewest: return "Ảnh mới nhất"
        case .preferOldest: return "Ảnh cũ nhất"
        }
    }

    public var displayNameEN: String {
        switch self {
        case .bestQuality: return "Best Quality (AI + Eyes Open)"
        case .highestResolution: return "Highest Resolution"
        case .preferFavorites: return "Prefer Favorites"
        case .preferRAW: return "Prefer RAW > JPEG"
        case .preferNewest: return "Newest First"
        case .preferOldest: return "Oldest First"
        }
    }
}

public struct StorageCategoryStat: Identifiable, Hashable, Sendable {
    public let id: String
    public let titleVI: String
    public let titleEN: String
    public let count: Int
    public let bytes: Int64
    public let colorKey: String

    public init(
        id: String,
        titleVI: String,
        titleEN: String,
        count: Int,
        bytes: Int64,
        colorKey: String
    ) {
        self.id = id
        self.titleVI = titleVI
        self.titleEN = titleEN
        self.count = count
        self.bytes = bytes
        self.colorKey = colorKey
    }
}

public struct StorageBreakdown: Sendable {
    public let totalScannedBytes: Int64
    public let reclaimableBytes: Int64
    public let categories: [StorageCategoryStat]
    public let topHeaviest: [PhotoItem]

    public init(
        totalScannedBytes: Int64,
        reclaimableBytes: Int64,
        categories: [StorageCategoryStat],
        topHeaviest: [PhotoItem]
    ) {
        self.totalScannedBytes = totalScannedBytes
        self.reclaimableBytes = reclaimableBytes
        self.categories = categories
        self.topHeaviest = topHeaviest
    }
}

public enum ScanScope: Hashable, Sendable {
    case lastDays(Int)
    case allPhotos
    case album(id: String, title: String)
    case dateRange(start: Date, end: Date)
    case folder(URL)
}

public enum JunkCategory: String, CaseIterable, Identifiable, Sendable {
    case screenshot
    case blurryOrLowQuality
    case largeVideo

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .screenshot:
            return "Ảnh chụp màn hình"
        case .blurryOrLowQuality:
            return "Ảnh mờ / điểm thấp"
        case .largeVideo:
            return "Video nặng"
        }
    }
}

public enum PhotoCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case people
    case food
    case travelNature
    case pets
    case documentsText
    case video
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .people:
            return "Người"
        case .food:
            return "Đồ ăn"
        case .travelNature:
            return "Du lịch & Cảnh"
        case .pets:
            return "Thú cưng"
        case .documentsText:
            return "Tài liệu & Chữ"
        case .video:
            return "Video"
        case .other:
            return "Khác"
        }
    }

    public var systemImage: String {
        switch self {
        case .people:
            return "person.2.fill"
        case .food:
            return "fork.knife"
        case .travelNature:
            return "mountain.2.fill"
        case .pets:
            return "pawprint.fill"
        case .documentsText:
            return "doc.text.fill"
        case .video:
            return "video.fill"
        case .other:
            return "photo.fill"
        }
    }
}

public struct CodableRect: Hashable, Codable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ rect: CGRect) {
        self.x = Double(rect.origin.x)
        self.y = Double(rect.origin.y)
        self.width = Double(rect.size.width)
        self.height = Double(rect.size.height)
    }
}

public struct FaceSeed: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(assetID)#\(faceIndex)" }
    public let assetID: String
    public let faceIndex: Int
    public let boundingBox: CodableRect

    public var cgRect: CGRect { boundingBox.cgRect }

    public init(assetID: String, faceIndex: Int, boundingBox: CodableRect) {
        self.assetID = assetID
        self.faceIndex = faceIndex
        self.boundingBox = boundingBox
    }

    public init(assetID: String, faceIndex: Int, boundingBox: CGRect) {
        self.assetID = assetID
        self.faceIndex = faceIndex
        self.boundingBox = CodableRect(boundingBox)
    }
}

public struct SavedPersonGroup: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var seedFaces: [FaceSeed]
    public var negativeSeeds: [FaceSeed]
    public var includedAssetIDs: [String]
    public var excludedAssetIDs: [String]
    public var threshold: Float
    public var matchedAssetIDs: [String]

    public init(
        id: String = UUID().uuidString,
        name: String,
        seedFaces: [FaceSeed],
        negativeSeeds: [FaceSeed] = [],
        includedAssetIDs: [String] = [],
        excludedAssetIDs: [String] = [],
        threshold: Float = 0.48,
        matchedAssetIDs: [String] = []
    ) {
        self.id = id
        self.name = name
        self.seedFaces = seedFaces
        self.negativeSeeds = negativeSeeds
        self.includedAssetIDs = includedAssetIDs
        self.excludedAssetIDs = excludedAssetIDs
        self.threshold = threshold
        self.matchedAssetIDs = matchedAssetIDs
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, seedFaces, negativeSeeds, includedAssetIDs, excludedAssetIDs, threshold, matchedAssetIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.seedFaces = try container.decode([FaceSeed].self, forKey: .seedFaces)
        self.negativeSeeds = try container.decodeIfPresent([FaceSeed].self, forKey: .negativeSeeds) ?? []
        self.includedAssetIDs = try container.decodeIfPresent([String].self, forKey: .includedAssetIDs) ?? []
        self.excludedAssetIDs = try container.decodeIfPresent([String].self, forKey: .excludedAssetIDs) ?? []
        self.threshold = try container.decodeIfPresent(Float.self, forKey: .threshold) ?? 0.48
        self.matchedAssetIDs = try container.decodeIfPresent([String].self, forKey: .matchedAssetIDs) ?? []
    }
}

public struct FaceCandidateCard: Identifiable, Hashable, Sendable {
    public var id: String { seed.id }
    public let seed: FaceSeed
    public let photoCount: Int
    public let sourceClusterID: String?
    public let displayLabel: String

    public init(
        seed: FaceSeed,
        photoCount: Int,
        sourceClusterID: String? = nil,
        displayLabel: String
    ) {
        self.seed = seed
        self.photoCount = photoCount
        self.sourceClusterID = sourceClusterID
        self.displayLabel = displayLabel
    }
}

public struct FaceCropRecord: Hashable, Codable, Sendable {
    public let boundingBox: CGRect
    public let featurePrintData: Data
    public let embeddingVersion: Int

    public init(boundingBox: CGRect, featurePrintData: Data, embeddingVersion: Int = 1) {
        self.boundingBox = boundingBox
        self.featurePrintData = featurePrintData
        self.embeddingVersion = embeddingVersion
    }

    private enum CodingKeys: String, CodingKey {
        case x, y, width, height, featurePrintData, embeddingVersion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let x = try container.decode(Double.self, forKey: .x)
        let y = try container.decode(Double.self, forKey: .y)
        let width = try container.decode(Double.self, forKey: .width)
        let height = try container.decode(Double.self, forKey: .height)
        self.boundingBox = CGRect(x: x, y: y, width: width, height: height)
        self.featurePrintData = try container.decode(Data.self, forKey: .featurePrintData)
        self.embeddingVersion = try container.decodeIfPresent(Int.self, forKey: .embeddingVersion) ?? 1
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Double(boundingBox.origin.x), forKey: .x)
        try container.encode(Double(boundingBox.origin.y), forKey: .y)
        try container.encode(Double(boundingBox.size.width), forKey: .width)
        try container.encode(Double(boundingBox.size.height), forKey: .height)
        try container.encode(featurePrintData, forKey: .featurePrintData)
        try container.encode(embeddingVersion, forKey: .embeddingVersion)
    }

    public static func == (lhs: FaceCropRecord, rhs: FaceCropRecord) -> Bool {
        lhs.boundingBox == rhs.boundingBox
            && lhs.featurePrintData == rhs.featurePrintData
            && lhs.embeddingVersion == rhs.embeddingVersion
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(Double(boundingBox.origin.x))
        hasher.combine(Double(boundingBox.origin.y))
        hasher.combine(Double(boundingBox.size.width))
        hasher.combine(Double(boundingBox.size.height))
        hasher.combine(featurePrintData)
        hasher.combine(embeddingVersion)
    }
}

public struct PersonCluster: Identifiable, Hashable, Sendable {
    public let id: String
    public var displayName: String
    public let representativeAssetID: String
    public let representativeFaceBox: CGRect
    public let assetIDs: [String]

    public var photoCount: Int { assetIDs.count }

    public init(
        id: String,
        displayName: String,
        representativeAssetID: String,
        representativeFaceBox: CGRect,
        assetIDs: [String]
    ) {
        self.id = id
        self.displayName = displayName
        self.representativeAssetID = representativeAssetID
        self.representativeFaceBox = representativeFaceBox
        self.assetIDs = assetIDs
    }

    public static func == (lhs: PersonCluster, rhs: PersonCluster) -> Bool {
        lhs.id == rhs.id
            && lhs.displayName == rhs.displayName
            && lhs.representativeAssetID == rhs.representativeAssetID
            && lhs.representativeFaceBox == rhs.representativeFaceBox
            && lhs.assetIDs == rhs.assetIDs
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(displayName)
        hasher.combine(representativeAssetID)
        hasher.combine(Double(representativeFaceBox.origin.x))
        hasher.combine(Double(representativeFaceBox.origin.y))
        hasher.combine(Double(representativeFaceBox.size.width))
        hasher.combine(Double(representativeFaceBox.size.height))
        hasher.combine(assetIDs)
    }
}

public struct VisualSearchMatch: Identifiable, Hashable, Sendable {
    public var id: String { photo.id }
    public let photo: PhotoItem
    public let distance: Float
    public let similarityPercent: Int

    public init(photo: PhotoItem, distance: Float, similarityPercent: Int) {
        self.photo = photo
        self.distance = distance
        self.similarityPercent = similarityPercent
    }
}

public enum CompressionPreset: String, CaseIterable, Identifiable, Sendable {
    case gentle
    case balanced
    case compact

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gentle:
            return "Nhẹ nhàng"
        case .balanced:
            return "Cân bằng"
        case .compact:
            return "Siêu nhẹ"
        }
    }

    public var subtitle: String {
        switch self {
        case .gentle:
            return "HEIC 85% giữ nguyên kích thước gốc · Video HEVC chất lượng cao nhất"
        case .balanced:
            return "HEIC 75% tối đa 4096px · Video HEVC 1080p (Khuyên dùng)"
        case .compact:
            return "HEIC 65% tối đa 2048px · Video 720p tiết kiệm dung lượng tối đa"
        }
    }

    public var heicQuality: CGFloat {
        switch self {
        case .gentle:
            return 0.85
        case .balanced:
            return 0.75
        case .compact:
            return 0.65
        }
    }

    public var maxPhotoEdge: Int? {
        switch self {
        case .gentle:
            return nil
        case .balanced:
            return 4096
        case .compact:
            return 2048
        }
    }
}

public struct CompressionPreviewResult: Sendable {
    public let assetID: String
    public let originalBytes: Int64
    public let compressedBytes: Int64
    public let savingsPercent: Double
    public let previewImageData: Data?
    public let skippedTooSmall: Bool
    public let isEstimated: Bool

    public init(
        assetID: String,
        originalBytes: Int64,
        compressedBytes: Int64,
        savingsPercent: Double,
        previewImageData: Data? = nil,
        skippedTooSmall: Bool = false,
        isEstimated: Bool = false
    ) {
        self.assetID = assetID
        self.originalBytes = originalBytes
        self.compressedBytes = compressedBytes
        self.savingsPercent = savingsPercent
        self.previewImageData = previewImageData
        self.skippedTooSmall = skippedTooSmall
        self.isEstimated = isEstimated
    }
}

public struct CompressionBatchProgress: Sendable {
    public let completed: Int
    public let total: Int
    public let currentAssetID: String
    public let phase: String

    public var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, Double(completed) / Double(total)))
    }

    public init(completed: Int, total: Int, currentAssetID: String, phase: String) {
        self.completed = completed
        self.total = total
        self.currentAssetID = currentAssetID
        self.phase = phase
    }
}

public struct CompressionBatchResult: Sendable {
    public let compressedCount: Int
    public let skippedLivePhotos: Int
    public let skippedMinimalSavings: Int
    public let failedCount: Int
    public let bytesBefore: Int64
    public let bytesAfter: Int64
    public let replacedOriginalIDs: [String]
    public let newAssetIDs: [String]

    public var savedBytes: Int64 {
        max(0, bytesBefore - bytesAfter)
    }

    public init(
        compressedCount: Int,
        skippedLivePhotos: Int,
        skippedMinimalSavings: Int,
        failedCount: Int,
        bytesBefore: Int64,
        bytesAfter: Int64,
        replacedOriginalIDs: [String],
        newAssetIDs: [String]
    ) {
        self.compressedCount = compressedCount
        self.skippedLivePhotos = skippedLivePhotos
        self.skippedMinimalSavings = skippedMinimalSavings
        self.failedCount = failedCount
        self.bytesBefore = bytesBefore
        self.bytesAfter = bytesAfter
        self.replacedOriginalIDs = replacedOriginalIDs
        self.newAssetIDs = newAssetIDs
    }
}

public protocol MediaCompressing: Sendable {
    func previewCompression(assetID: String, preset: CompressionPreset) async -> CompressionPreviewResult?
    func compressAndReplaceInPhotos(
        assetIDs: [String],
        preset: CompressionPreset,
        skipLivePhotos: Bool,
        minSavingsRatio: Double,
        progress: @escaping @Sendable (CompressionBatchProgress) -> Void
    ) async -> CompressionBatchResult
    func convertLivePhotosToStaticHEIC(
        assetIDs: [String],
        preset: CompressionPreset,
        minSavingsRatio: Double,
        progress: @escaping @Sendable (CompressionBatchProgress) -> Void
    ) async -> CompressionBatchResult
    func estimatedCompressedBytes(for item: PhotoItem, preset: CompressionPreset) -> Int64
}

public struct PhotoScoreBreakdown: Codable, Hashable, Sendable {
    public let aestheticNorm: Double
    public let sharpnessNorm: Double
    public let faceQualityNorm: Double?
    public let faceSharpnessNorm: Double?
    public let eyesOpenScore: Double?
    public let hasClosedEyes: Bool
    public let faceCount: Int
    public let resolutionNorm: Double
    public let exposurePenalty: Double
    public let summaryTags: [String]

    public init(
        aestheticNorm: Double,
        sharpnessNorm: Double,
        faceQualityNorm: Double? = nil,
        faceSharpnessNorm: Double? = nil,
        eyesOpenScore: Double? = nil,
        hasClosedEyes: Bool = false,
        faceCount: Int = 0,
        resolutionNorm: Double,
        exposurePenalty: Double = 0,
        summaryTags: [String] = []
    ) {
        self.aestheticNorm = aestheticNorm
        self.sharpnessNorm = sharpnessNorm
        self.faceQualityNorm = faceQualityNorm
        self.faceSharpnessNorm = faceSharpnessNorm
        self.eyesOpenScore = eyesOpenScore
        self.hasClosedEyes = hasClosedEyes
        self.faceCount = faceCount
        self.resolutionNorm = resolutionNorm
        self.exposurePenalty = exposurePenalty
        self.summaryTags = summaryTags
    }
}

public struct ScanOptions: Hashable, Sendable {
    public var similarityThreshold: Float
    public var includeCrossDayDuplicates: Bool
    public var maxConcurrency: Int

    public init(
        similarityThreshold: Float = 0.34,
        includeCrossDayDuplicates: Bool = false,
        maxConcurrency: Int = 3
    ) {
        self.similarityThreshold = similarityThreshold
        self.includeCrossDayDuplicates = includeCrossDayDuplicates
        self.maxConcurrency = maxConcurrency
    }
}

public struct CacheStats: Sendable, Equatable {
    public let entryCount: Int
    public let databaseSizeBytes: Int64

    public init(entryCount: Int, databaseSizeBytes: Int64) {
        self.entryCount = entryCount
        self.databaseSizeBytes = databaseSizeBytes
    }
}

public struct CachedPhotoAnalysis: Sendable {
    public let assetID: String
    public let cacheVersion: Int
    public let modificationTimestamp: Double?
    public let stage1Done: Bool
    public let stage2Done: Bool
    public let featurePrintData: Data?
    public let aestheticScore: Double?
    public let isUtility: Bool
    public let laplacianVariance: Double
    public let meanLuma: Double
    public let lumaStdDev: Double
    public let qualityScore: Double
    public let faceQualityScore: Double?
    public let hasFaces: Bool
    public let scoreBreakdown: PhotoScoreBreakdown?
    public let categories: [PhotoCategory]
    public let faceCrops: [FaceCropRecord]
    public let ocrText: String?
    public let rawLabels: [String]

    public init(
        assetID: String,
        cacheVersion: Int,
        modificationTimestamp: Double? = nil,
        stage1Done: Bool,
        stage2Done: Bool = false,
        featurePrintData: Data? = nil,
        aestheticScore: Double? = nil,
        isUtility: Bool = false,
        laplacianVariance: Double = 0,
        meanLuma: Double = 0.5,
        lumaStdDev: Double = 0,
        qualityScore: Double = 0,
        faceQualityScore: Double? = nil,
        hasFaces: Bool = false,
        scoreBreakdown: PhotoScoreBreakdown? = nil,
        categories: [PhotoCategory] = [],
        faceCrops: [FaceCropRecord] = [],
        ocrText: String? = nil,
        rawLabels: [String] = []
    ) {
        self.assetID = assetID
        self.cacheVersion = cacheVersion
        self.modificationTimestamp = modificationTimestamp
        self.stage1Done = stage1Done
        self.stage2Done = stage2Done
        self.featurePrintData = featurePrintData
        self.aestheticScore = aestheticScore
        self.isUtility = isUtility
        self.laplacianVariance = laplacianVariance
        self.meanLuma = meanLuma
        self.lumaStdDev = lumaStdDev
        self.qualityScore = qualityScore
        self.faceQualityScore = faceQualityScore
        self.hasFaces = hasFaces
        self.scoreBreakdown = scoreBreakdown
        self.categories = categories
        self.faceCrops = faceCrops
        self.ocrText = ocrText
        self.rawLabels = rawLabels
    }
}

public protocol AnalysisCaching: Sendable {
    func loadEntries(for assetIDs: [String]) async -> [String: CachedPhotoAnalysis]
    func upsertEntries(_ entries: [CachedPhotoAnalysis]) async
    func deleteEntries(for assetIDs: [String]) async
    func clearAll() async
    func stats() async -> CacheStats
    func loadAllFeaturePrints() async -> [String: Data]
    func loadAllFaceCrops() async -> [String: [FaceCropRecord]]
    func loadPersonNames() async -> [String: String]
    func savePersonName(clusterID: String, name: String) async
    func loadSavedPeople() async -> [SavedPersonGroup]
    func savePersonGroup(_ group: SavedPersonGroup) async
    func deletePersonGroup(id: String) async
    func pruneStaleEntries(validAssetIDs: Set<String>?, currentVersion: Int) async
}

public extension AnalysisCaching {
    func pruneStaleEntries(validAssetIDs: Set<String>?, currentVersion: Int) async {}
}

public struct PhotoItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let creationDate: Date?
    public let modificationDate: Date?
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let isVideo: Bool
    public let duration: TimeInterval
    public let isScreenshot: Bool
    public let isFavorite: Bool
    public let estimatedFileSize: Int64
    public var qualityScore: Double
    public var aestheticScore: Double?
    public var faceQualityScore: Double?
    public var hasFaces: Bool
    public var scoreBreakdown: PhotoScoreBreakdown?
    public var categories: [PhotoCategory]
    public var isLivePhoto: Bool
    public var isRAW: Bool
    public var ocrText: String?
    public var rawLabels: [String]
    public var fileURL: URL?

    public init(
        id: String,
        creationDate: Date? = nil,
        modificationDate: Date? = nil,
        pixelWidth: Int = 0,
        pixelHeight: Int = 0,
        isVideo: Bool = false,
        duration: TimeInterval = 0,
        isScreenshot: Bool = false,
        isFavorite: Bool = false,
        estimatedFileSize: Int64 = 0,
        qualityScore: Double = 0,
        aestheticScore: Double? = nil,
        faceQualityScore: Double? = nil,
        hasFaces: Bool = false,
        scoreBreakdown: PhotoScoreBreakdown? = nil,
        categories: [PhotoCategory] = [],
        isLivePhoto: Bool = false,
        isRAW: Bool = false,
        ocrText: String? = nil,
        rawLabels: [String] = [],
        fileURL: URL? = nil
    ) {
        self.id = id
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.isVideo = isVideo
        self.duration = duration
        self.isScreenshot = isScreenshot
        self.isFavorite = isFavorite
        self.estimatedFileSize = estimatedFileSize
        self.qualityScore = qualityScore
        self.aestheticScore = aestheticScore
        self.faceQualityScore = faceQualityScore
        self.hasFaces = hasFaces
        self.scoreBreakdown = scoreBreakdown
        self.categories = categories
        self.isLivePhoto = isLivePhoto
        self.isRAW = isRAW
        self.ocrText = ocrText
        self.rawLabels = rawLabels
        self.fileURL = fileURL
    }
}

public struct JunkItem: Identifiable, Hashable, Sendable {
    public var id: String { photo.id }
    public let photo: PhotoItem
    public let category: JunkCategory
    public let reason: String

    public init(photo: PhotoItem, category: JunkCategory, reason: String) {
        self.photo = photo
        self.category = category
        self.reason = reason
    }
}

public struct SimilarGroup: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var items: [PhotoItem]
    public var recommendedKeepID: String
    public var captureDate: Date?

    public init(
        id: UUID = UUID(),
        items: [PhotoItem],
        recommendedKeepID: String,
        captureDate: Date? = nil
    ) {
        self.id = id
        self.items = items
        self.recommendedKeepID = recommendedKeepID
        self.captureDate = captureDate
    }
}

public struct ScanProgress: Sendable {
    public let phase: String
    public let completed: Int
    public let total: Int

    public var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, Double(completed) / Double(total)))
    }

    public init(phase: String, completed: Int, total: Int) {
        self.phase = phase
        self.completed = completed
        self.total = total
    }
}

public struct ScanResult: Sendable {
    public let totalScanned: Int
    public let junkItems: [JunkItem]
    public let similarGroups: [SimilarGroup]
    public let durationSeconds: Double
    public let cachedHitsCount: Int
    public let newlyAnalyzedCount: Int
    public let reclusteredFromCache: Bool
    public let allScannedPhotos: [PhotoItem]
    public let personClusters: [PersonCluster]

    public init(
        totalScanned: Int,
        junkItems: [JunkItem],
        similarGroups: [SimilarGroup],
        durationSeconds: Double,
        cachedHitsCount: Int = 0,
        newlyAnalyzedCount: Int = 0,
        reclusteredFromCache: Bool = false,
        allScannedPhotos: [PhotoItem] = [],
        personClusters: [PersonCluster] = []
    ) {
        self.totalScanned = totalScanned
        self.junkItems = junkItems
        self.similarGroups = similarGroups
        self.durationSeconds = durationSeconds
        self.cachedHitsCount = cachedHitsCount
        self.newlyAnalyzedCount = newlyAnalyzedCount
        self.reclusteredFromCache = reclusteredFromCache
        self.allScannedPhotos = allScannedPhotos
        self.personClusters = personClusters
    }
}

public enum PeopleMatchMode: String, CaseIterable, Identifiable, Sendable {
    case allSelected
    case anySelected

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .allSelected:
            return "Chụp chung tất cả"
        case .anySelected:
            return "Bất kỳ người nào"
        }
    }
}

public struct StoryAutoPickOptions: Hashable, Sendable {
    public var targetCount: Int
    public var selectedPersonIDs: Set<String>
    public var peopleMatchMode: PeopleMatchMode
    public var selectedCategories: Set<PhotoCategory>
    public var dateRange: ClosedRange<Date>?
    public var excludeClosedEyes: Bool
    public var excludeJunkIDs: Set<String>
    public var includeSameTripPhotos: Bool

    public init(
        targetCount: Int = 30,
        selectedPersonIDs: Set<String> = [],
        peopleMatchMode: PeopleMatchMode = .allSelected,
        selectedCategories: Set<PhotoCategory> = [],
        dateRange: ClosedRange<Date>? = nil,
        excludeClosedEyes: Bool = true,
        excludeJunkIDs: Set<String> = [],
        includeSameTripPhotos: Bool = true
    ) {
        self.targetCount = targetCount
        self.selectedPersonIDs = selectedPersonIDs
        self.peopleMatchMode = peopleMatchMode
        self.selectedCategories = selectedCategories
        self.dateRange = dateRange
        self.excludeClosedEyes = excludeClosedEyes
        self.excludeJunkIDs = excludeJunkIDs
        self.includeSameTripPhotos = includeSameTripPhotos
    }
}

public struct VideoExportOptions: Hashable, Sendable {
    public var outputURL: URL
    public var secondsPerPhoto: Double
    public var transitionDuration: Double
    public var width: Int
    public var height: Int
    public var fps: Int32
    public var enableKenBurns: Bool
    public var showDateOverlay: Bool
    public var titleText: String?
    public var subtitleText: String?
    public var backgroundAudioURL: URL?

    public init(
        outputURL: URL,
        secondsPerPhoto: Double = 3.0,
        transitionDuration: Double = 0.6,
        width: Int = 1920,
        height: Int = 1080,
        fps: Int32 = 30,
        enableKenBurns: Bool = true,
        showDateOverlay: Bool = true,
        titleText: String? = nil,
        subtitleText: String? = nil,
        backgroundAudioURL: URL? = nil
    ) {
        self.outputURL = outputURL
        self.secondsPerPhoto = secondsPerPhoto
        self.transitionDuration = transitionDuration
        self.width = width
        self.height = height
        self.fps = fps
        self.enableKenBurns = enableKenBurns
        self.showDateOverlay = showDateOverlay
        self.titleText = titleText
        self.subtitleText = subtitleText
        self.backgroundAudioURL = backgroundAudioURL
    }
}

public struct VideoExportProgress: Sendable {
    public let completedFrames: Int
    public let totalFrames: Int
    public let phase: String

    public var fraction: Double {
        guard totalFrames > 0 else { return 0 }
        return min(1.0, max(0.0, Double(completedFrames) / Double(totalFrames)))
    }

    public init(completedFrames: Int, totalFrames: Int, phase: String) {
        self.completedFrames = completedFrames
        self.totalFrames = totalFrames
        self.phase = phase
    }
}

public struct VideoExportResult: Sendable {
    public let outputURL: URL
    public let photoCount: Int
    public let durationSeconds: Double
    public let fileSizeBytes: Int64

    public init(
        outputURL: URL,
        photoCount: Int,
        durationSeconds: Double,
        fileSizeBytes: Int64
    ) {
        self.outputURL = outputURL
        self.photoCount = photoCount
        self.durationSeconds = durationSeconds
        self.fileSizeBytes = fileSizeBytes
    }
}

public protocol JourneyVideoExporting: Sendable {
    func exportVideo(
        photos: [PhotoItem],
        options: VideoExportOptions,
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?,
        progress: @escaping @Sendable (VideoExportProgress) -> Void
    ) async throws -> VideoExportResult
}

public protocol PhotoLibraryProviding: Sendable {
    func authorizationStatus() -> PhotoAuthStatus
    func requestAuthorization() async -> PhotoAuthStatus
    func fetchAlbums() async -> [AlbumInfo]
    func fetchEmptyAlbums() async -> [AlbumInfo]
    func deleteEmptyAlbums(ids: [String]) async throws -> Int
    func fetchExactFileSizes(ids: [String]) async -> [String: Int64]
    func fetchAssets(scope: ScanScope) async -> [PhotoItem]
    func loadThumbnail(assetID: String, targetSize: CGSize) async -> NSImage?
    func loadFullImage(assetID: String, maxDimension: CGFloat) async -> NSImage?
    func loadCGImage(assetID: String, targetSize: CGSize) async -> CGImage?
    func startCachingThumbnails(assetIDs: [String], targetSize: CGSize)
    func stopCachingThumbnails(assetIDs: [String], targetSize: CGSize)
    func deleteAssets(ids: [String]) async throws
    func mergeMetadata(from sourceIDs: [String], into targetID: String) async throws
    func observeLibraryChanges() -> AsyncStream<Void>
    func addAssetsToAlbum(ids: [String], albumTitle: String) async throws
    func removeAssetsFromAlbum(ids: [String], albumTitle: String) async throws
    func fetchAssetIDs(inAlbumTitle: String) async -> Set<String>
    func exportAssets(ids: [String], to directory: URL) async throws -> [URL]
    func exportNumberedPhotos(photos: [PhotoItem], to directory: URL) async throws -> [URL]
}

public protocol VisionAnalyzing: Sendable {
    func analyze(
        items: [PhotoItem],
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?,
        options: ScanOptions,
        progress: @escaping @Sendable (ScanProgress) -> Void
    ) async -> ScanResult

    func analyze(
        items: [PhotoItem],
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?,
        similarityThreshold: Float,
        progress: @escaping @Sendable (ScanProgress) -> Void
    ) async -> ScanResult

    func findSimilarPhotos(
        to queryImage: CGImage,
        candidates: [PhotoItem],
        maxDistance: Float,
        maxResults: Int
    ) async -> [VisualSearchMatch]

    func findSimilarPhotos(
        toAssetID: String,
        candidates: [PhotoItem],
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?,
        maxDistance: Float,
        maxResults: Int
    ) async -> [VisualSearchMatch]

    func matchPhotosForFaceSeeds(
        seedFaces: [FaceSeed],
        negativeSeeds: [FaceSeed],
        candidates: [PhotoItem],
        excludedAssetIDs: Set<String>,
        includedAssetIDs: Set<String>,
        threshold: Float,
        soloFaceOnly: Bool
    ) async -> [VisualSearchMatch]
}

public extension VisionAnalyzing {
    func matchPhotosForFaceSeeds(
        seedFaces: [FaceSeed],
        candidates: [PhotoItem],
        excludedAssetIDs: Set<String>,
        includedAssetIDs: Set<String>,
        threshold: Float
    ) async -> [VisualSearchMatch] {
        await matchPhotosForFaceSeeds(
            seedFaces: seedFaces,
            negativeSeeds: [],
            candidates: candidates,
            excludedAssetIDs: excludedAssetIDs,
            includedAssetIDs: includedAssetIDs,
            threshold: threshold,
            soloFaceOnly: false
        )
    }

    func analyze(
        items: [PhotoItem],
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?,
        similarityThreshold: Float,
        progress: @escaping @Sendable (ScanProgress) -> Void
    ) async -> ScanResult {
        await analyze(
            items: items,
            imageLoader: imageLoader,
            options: ScanOptions(similarityThreshold: similarityThreshold),
            progress: progress
        )
    }
}
