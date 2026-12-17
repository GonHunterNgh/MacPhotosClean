import Foundation
@preconcurrency import AppKit
import Observation
import MacPhotosCore

public enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case library
    case people
    case visualSearch
    case junk
    case similar
    case compression
    case storyPicker

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .library: return "Thư viện"
        case .people: return "Chọn People"
        case .visualSearch: return "Tìm ảnh tương tự"
        case .junk: return "Dọn rác"
        case .similar: return "Ảnh tương tự"
        case .compression: return "Nén & Tiết kiệm"
        case .storyPicker: return "Chọn ảnh & Video"
        }
    }

    public var systemImage: String {
        switch self {
        case .library: return "photo.on.rectangle"
        case .people: return "person.2.crop.square.stack"
        case .visualSearch: return "magnifyingglass"
        case .junk: return "trash"
        case .similar: return "square.stack.3d.up"
        case .compression: return "arrow.down.right.and.arrow.up.left"
        case .storyPicker: return "film.stack"
        }
    }
}

public enum LibrarySubMode: String, CaseIterable, Identifiable, Sendable {
    case all = "Tất cả"
    case category = "Chủ đề"
    case people = "Người"

    public var id: String { rawValue }
}

public enum LibrarySort: String, CaseIterable, Identifiable, Sendable {
    case newest = "Mới nhất"
    case oldest = "Cũ nhất"
    case largest = "Nặng nhất"

    public var id: String { rawValue }
}

public enum CompressionFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Tất cả"
    case videos = "Video nặng"
    case photos = "Ảnh nặng"

    public var id: String { rawValue }
}

public enum ScopeOption: Hashable, Identifiable, Sendable {
    case last30Days
    case last90Days
    case lastYear
    case allPhotos
    case album(id: String, title: String)

    public var id: String {
        switch self {
        case .last30Days: return "days_30"
        case .last90Days: return "days_90"
        case .lastYear: return "days_365"
        case .allPhotos: return "all"
        case .album(let id, _): return "album_\(id)"
        }
    }

    public var label: String {
        switch self {
        case .last30Days: return "30 ngày gần đây"
        case .last90Days: return "90 ngày gần đây"
        case .lastYear: return "1 năm gần đây"
        case .allPhotos: return "Tất cả ảnh"
        case .album(_, let title): return "Album: \(title)"
        }
    }

    public func toScanScope() -> ScanScope {
        switch self {
        case .last30Days: return .lastDays(30)
        case .last90Days: return .lastDays(90)
        case .lastYear: return .lastDays(365)
        case .allPhotos: return .allPhotos
        case .album(let id, let title): return .album(id: id, title: title)
        }
    }
}

public enum SimilarityPreset: String, CaseIterable, Identifiable, Sendable {
    case tight
    case medium
    case wide

    public var id: String { rawValue }

    public var threshold: Float {
        switch self {
        case .tight: return 0.45
        case .medium: return 0.65
        case .wide: return 0.85
        }
    }

    public var label: String {
        switch self {
        case .tight: return "Chặt (rất giống)"
        case .medium: return "Vừa (khuyên dùng)"
        case .wide: return "Rộng (cùng bối cảnh)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .tight: return "Chặt"
        case .medium: return "Vừa"
        case .wide: return "Rộng"
        }
    }
}

public enum JunkFilter: Hashable, Identifiable, Sendable {
    case all
    case category(JunkCategory)

    public var id: String {
        switch self {
        case .all: return "all"
        case .category(let cat): return cat.rawValue
        }
    }

    public var title: String {
        switch self {
        case .all: return "Tất cả"
        case .category(let cat): return cat.displayName
        }
    }

    public static var allOptions: [JunkFilter] {
        [.all, .category(.screenshot), .category(.blurryOrLowQuality), .category(.largeVideo)]
    }
}

public enum SimilarViewMode: String, CaseIterable, Identifiable, Sendable {
    case allGroups = "Toàn bộ nhóm"
    case focus = "Từng nhóm"

    public var id: String { rawValue }
}

public enum SimilarGroupFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Tất cả"
    case withFaces = "Có khuôn mặt"
    case withClosedEyes = "Có ảnh nhắm mắt"

    public var id: String { rawValue }
}

public struct ToastMessage: Equatable, Identifiable, Sendable {
    public let id = UUID()
    public let text: String
    public let isError: Bool

    public init(text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }
}

public struct ExportSummary: Equatable, Sendable {
    public let exportedCount: Int
    public let directoryURL: URL
}

public enum Formatters {
    public static func fileSize(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    public static func dateTime(_ date: Date?) -> String {
        guard let date else { return "Không rõ ngày" }
        return date.formatted(
            .dateTime
                .day(.twoDigits)
                .month(.twoDigits)
                .year()
                .hour(.twoDigits(amPM: .omitted))
                .minute(.twoDigits)
        )
    }

    public static func dateOnly(_ date: Date?) -> String {
        guard let date else { return "Không rõ ngày" }
        return date.formatted(
            .dateTime
                .day(.twoDigits)
                .month(.twoDigits)
                .year()
        )
    }

    public static func timeOnly(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(
            .dateTime
                .hour(.twoDigits(amPM: .omitted))
                .minute(.twoDigits)
                .second(.twoDigits)
        )
    }
}

@MainActor
@Observable
public final class AppViewModel {
    private enum PrefKey {
        static let scopeKind = "macphotosclean.lastScopeKind"
        static let scopeAlbumID = "macphotosclean.lastScopeAlbumID"
        static let scopeAlbumTitle = "macphotosclean.lastScopeAlbumTitle"
        static let similarityPreset = "macphotosclean.lastSimilarityPreset"
        static let includeCrossDayDuplicates = "macphotosclean.includeCrossDayDuplicates"
        static let pickedAlbumName = "macphotosclean.pickedAlbumName"
    }

    @ObservationIgnored private let photoLibrary: PhotoLibraryProviding
    @ObservationIgnored private let cacheStore: any AnalysisCaching
    @ObservationIgnored private let analyzer: VisionAnalyzing
    @ObservationIgnored private let compressor: any MediaCompressing
    @ObservationIgnored private let videoExporter: any JourneyVideoExporting
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let thumbnailCache: NSCache<NSString, NSImage>
    @ObservationIgnored private var inFlightThumbnails: [String: Task<NSImage?, Never>] = [:]
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var visualSearchTask: Task<[VisualSearchMatch], Never>?
    @ObservationIgnored private var peopleMatchTask: Task<[VisualSearchMatch], Never>?
    @ObservationIgnored private var compressionTask: Task<Void, Never>?
    @ObservationIgnored private var videoExportTask: Task<Void, Never>?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    @ObservationIgnored private var didBootstrapThisSession = false
    @ObservationIgnored private var isAdjustingScopeInternally = false
    @ObservationIgnored private var similarLastClickedByGroup: [UUID: String] = [:]
    @ObservationIgnored private var didLoadExactCompressionSizes = false
    @ObservationIgnored private var cachedFaceCropsByAsset: [String: [FaceCropRecord]] = [:]

    // MARK: - Auth & Configuration
    public var authStatus: PhotoAuthStatus = .notDetermined
    public var albums: [AlbumInfo] = []
    public var emptyAlbums: [AlbumInfo] = []
    public var selectedScope: ScopeOption = .last30Days
    public var similarityPreset: SimilarityPreset = .medium
    public var includeCrossDayDuplicates: Bool = false
    public var selectedTab: AppTab = .library

    // MARK: - Persistent Cache State
    public var cacheStats: CacheStats = CacheStats(entryCount: 0, databaseSizeBytes: 0)

    // MARK: - Scan State
    public var isScanning: Bool = false
    public var scanProgress: ScanProgress = ScanProgress(phase: "", completed: 0, total: 0)
    public var hasScannedOnce: Bool = false
    public var totalScannedCount: Int = 0
    public var lastScanDuration: Double?

    // MARK: - Library Browser Tab (0ms cached filtering)
    public var allPhotos: [PhotoItem] = []
    public var personClusters: [PersonCluster] = []
    public var cachedFilteredLibraryPhotos: [PhotoItem] = []
    public var selectedLibraryIDs: Set<String> = []
    public var libraryLastClickedID: String?
    public var librarySubMode: LibrarySubMode = .all {
        didSet { if oldValue != librarySubMode { rebuildFilteredLibraryPhotos() } }
    }
    public var selectedCategory: PhotoCategory? {
        didSet { if oldValue != selectedCategory { rebuildFilteredLibraryPhotos() } }
    }
    public var selectedPersonID: String? {
        didSet { if oldValue != selectedPersonID { rebuildFilteredLibraryPhotos() } }
    }
    public var librarySort: LibrarySort = .newest {
        didSet { if oldValue != librarySort { rebuildFilteredLibraryPhotos() } }
    }
    public var libraryVideosOnly: Bool = false {
        didSet { if oldValue != libraryVideosOnly { rebuildFilteredLibraryPhotos() } }
    }
    public var libraryUnfavoritedOnly: Bool = false {
        didSet { if oldValue != libraryUnfavoritedOnly { rebuildFilteredLibraryPhotos() } }
    }

    // MARK: - Interactive People Linker ("Chọn People": A -> A+B -> A+B+C)
    public var savedPeople: [SavedPersonGroup] = []
    public var allFaceCandidates: [FaceCandidateCard] = []
    public var isLoadingFaceCandidates: Bool = false
    public var activePersonGroupID: String?
    public var activePersonName: String = ""
    public var activePersonSeeds: [FaceSeed] = []
    public var activePersonIncludedIDs: Set<String> = []
    public var activePersonExcludedIDs: Set<String> = []
    public var activePersonThreshold: Float = 0.42
    public var activePersonMatches: [VisualSearchMatch] = []
    public var unmatchedPhotosWithFaces: [PhotoItem] = []
    public var isMatchingPeople: Bool = false

    // MARK: - Junk Tab
    public var junkItems: [JunkItem] = []
    public var selectedJunkIDs: Set<String> = []
    public var junkFilter: JunkFilter = .all
    public var focusedJunkID: String?

    // MARK: - Similar Picker Tab
    public var similarGroups: [SimilarGroup] = []
    public var similarViewMode: SimilarViewMode = .allGroups
    public var similarGroupFilter: SimilarGroupFilter = .all
    public var currentGroupIndex: Int = 0
    public var keptSelectionByGroup: [UUID: Set<String>] = [:]
    public var highlightedPhotoIndex: Int = 0
    public var totalGroupsAtScanStart: Int = 0
    public var resolvedGroupsCount: Int = 0

    // MARK: - Reverse Visual Search Tab
    public var visualSearchQueryImage: NSImage?
    public var visualSearchQueryAssetID: String?
    public var visualSearchThreshold: Double = 0.65
    public var visualSearchMatches: [VisualSearchMatch] = []
    public var isSearchingVisual: Bool = false
    public var selectedVisualSearchIDs: Set<String> = []

    // MARK: - Compression Tab
    public var compressionFilter: CompressionFilter = .all
    public var compressionPreset: CompressionPreset = .balanced
    public var skipLivePhotosInCompression: Bool = true
    public var compressionCandidates: [PhotoItem] = []
    public var exactFileSizesByID: [String: Int64] = [:]
    public var selectedCompressionIDs: Set<String> = []
    public var isLoadingCompressionSizes: Bool = false
    public var isCompressing: Bool = false
    public var compressionProgress: CompressionBatchProgress?
    public var compressionPreview: CompressionPreviewResult?
    public var compressionPreviewOriginalImage: NSImage?
    public var isLoadingCompressionPreview: Bool = false
    public var lastCompressionResult: CompressionBatchResult?

    // MARK: - Story Picker & Journey Video Maker Tab
    public var pickedAlbumName: String = "Best Moments"
    public var storyPickedIDs: Set<String> = []
    public var storyPickedPhotos: [PhotoItem] = []
    public var storySelectedPersonIDs: Set<String> = []
    public var storyPeopleMatchMode: PeopleMatchMode = .allSelected
    public var storyTargetCount: Int = 30
    public var storyExcludeClosedEyes: Bool = true
    public var storyVideoSecondsPerPhoto: Double = 3.0
    public var storyVideoEnableKenBurns: Bool = true
    public var storyVideoShowDate: Bool = true
    public var storyVideoTitle: String = ""
    public var storyVideoSubtitle: String = ""
    public var storyVideoMusicURL: URL?
    public var isExportingVideo: Bool = false
    public var videoExportProgress: VideoExportProgress?
    public var lastExportedVideoResult: VideoExportResult?
    public var isSyncingStoryAlbum: Bool = false
    public var isExportingNumberedPhotos: Bool = false
    public var lastExportResult: ExportSummary?

    // MARK: - Session Stats & Feedback
    public var deletedCountThisSession: Int = 0
    public var freedBytesThisSession: Int64 = 0
    public var isPerformingAction: Bool = false
    public var toastMessage: ToastMessage?
    public var errorAlertMessage: String?

    // MARK: - Preview / Modal Sheets
    public var previewPhoto: PhotoItem?
    public var previewComparisonGroup: SimilarGroup?

    public init(
        photoLibrary: PhotoLibraryProviding = PhotoLibraryService(),
        cacheStore: any AnalysisCaching = AnalysisCacheStore(),
        analyzer: VisionAnalyzing? = nil,
        compressor: any MediaCompressing = MediaCompressionService(),
        videoExporter: any JourneyVideoExporting = JourneyVideoExportService(),
        defaults: UserDefaults = .standard
    ) {
        self.photoLibrary = photoLibrary
        self.cacheStore = cacheStore
        self.analyzer = analyzer ?? VisionAnalyzerService(cache: cacheStore)
        self.compressor = compressor
        self.videoExporter = videoExporter
        self.defaults = defaults

        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 650
        cache.totalCostLimit = 240 * 1024 * 1024
        self.thumbnailCache = cache

        self.authStatus = photoLibrary.authorizationStatus()
        loadPersistedPreferences()
    }

    // MARK: - Preference Persistence

    private func loadPersistedPreferences() {
        if let rawPreset = defaults.string(forKey: PrefKey.similarityPreset),
           let preset = SimilarityPreset(rawValue: rawPreset) {
            similarityPreset = preset
        }
        if defaults.object(forKey: PrefKey.includeCrossDayDuplicates) != nil {
            includeCrossDayDuplicates = defaults.bool(forKey: PrefKey.includeCrossDayDuplicates)
        }
        if let savedAlbumName = defaults.string(forKey: PrefKey.pickedAlbumName),
           !savedAlbumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pickedAlbumName = savedAlbumName
        }
        if let kind = defaults.string(forKey: PrefKey.scopeKind) {
            switch kind {
            case "last30Days":
                selectedScope = .last30Days
            case "last90Days":
                selectedScope = .last90Days
            case "lastYear":
                selectedScope = .lastYear
            case "allPhotos":
                selectedScope = .allPhotos
            case "album":
                if let albumID = defaults.string(forKey: PrefKey.scopeAlbumID), !albumID.isEmpty {
                    let title = defaults.string(forKey: PrefKey.scopeAlbumTitle) ?? "Album"
                    selectedScope = .album(id: albumID, title: title)
                }
            default:
                break
            }
        }
    }

    public func persistScanPreferences() {
        guard !isAdjustingScopeInternally else { return }
        defaults.set(similarityPreset.rawValue, forKey: PrefKey.similarityPreset)
        defaults.set(includeCrossDayDuplicates, forKey: PrefKey.includeCrossDayDuplicates)
        let trimmedAlbum = pickedAlbumName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAlbum.isEmpty {
            defaults.set(trimmedAlbum, forKey: PrefKey.pickedAlbumName)
        }
        switch selectedScope {
        case .last30Days:
            defaults.set("last30Days", forKey: PrefKey.scopeKind)
        case .last90Days:
            defaults.set("last90Days", forKey: PrefKey.scopeKind)
        case .lastYear:
            defaults.set("lastYear", forKey: PrefKey.scopeKind)
        case .allPhotos:
            defaults.set("allPhotos", forKey: PrefKey.scopeKind)
        case .album(let id, let title):
            defaults.set("album", forKey: PrefKey.scopeKind)
            defaults.set(id, forKey: PrefKey.scopeAlbumID)
            defaults.set(title, forKey: PrefKey.scopeAlbumTitle)
        }
    }

    /// Re-clusters instantly from SQLite cache when user changes similarity sensitivity or cross-day toggle.
    public func handleScanOptionChanged() {
        persistScanPreferences()
        guard didBootstrapThisSession, hasScannedOnce, !isScanning, isAuthorized else { return }
        startScan()
    }

    // MARK: - Computed Properties

    public var isAuthorized: Bool {
        authStatus == .authorized || authStatus == .limited
    }

    public var effectivePickedAlbumName: String {
        let trimmed = pickedAlbumName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Best Moments" : trimmed
    }

    /// Saved custom people appear FIRST (with exact user-linked matches & names), followed by auto-detected micro-clusters.
    public var effectivePersonClusters: [PersonCluster] {
        var combined: [PersonCluster] = []
        var savedIDs: Set<String> = []
        let validPhotoIDs = Set(allPhotos.map(\.id))

        for group in savedPeople {
            guard let firstSeed = group.seedFaces.first else { continue }
            let matched = validPhotoIDs.isEmpty
                ? group.matchedAssetIDs
                : group.matchedAssetIDs.filter { validPhotoIDs.contains($0) }
            let assetList = matched.isEmpty ? Array(Set(group.seedFaces.map(\.assetID))) : matched
            let clusterID = "saved_\(group.id)"
            savedIDs.insert(clusterID)
            combined.append(
                PersonCluster(
                    id: clusterID,
                    displayName: group.name,
                    representativeAssetID: firstSeed.assetID,
                    representativeFaceBox: firstSeed.cgRect,
                    assetIDs: assetList
                )
            )
        }

        for cluster in personClusters where !savedIDs.contains(cluster.id) {
            combined.append(cluster)
        }
        return combined
    }

    // MARK: Library Computed (0ms Cached)

    public var filteredLibraryPhotos: [PhotoItem] {
        cachedFilteredLibraryPhotos
    }

    public func rebuildFilteredLibraryPhotos() {
        var result = allPhotos

        switch librarySubMode {
        case .all:
            break
        case .category:
            if let cat = selectedCategory {
                result = result.filter { item in
                    if item.categories.isEmpty {
                        return item.isVideo ? cat == .video : cat == .other
                    }
                    return item.categories.contains(cat)
                }
            }
        case .people:
            if let personID = selectedPersonID,
               let cluster = effectivePersonClusters.first(where: { $0.id == personID }) {
                let idSet = Set(cluster.assetIDs)
                result = result.filter { idSet.contains($0.id) }
            }
        }

        if libraryVideosOnly {
            result = result.filter(\.isVideo)
        }
        if libraryUnfavoritedOnly {
            result = result.filter { !$0.isFavorite }
        }

        switch librarySort {
        case .newest:
            result.sort { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        case .oldest:
            result.sort { ($0.creationDate ?? .distantFuture) < ($1.creationDate ?? .distantFuture) }
        case .largest:
            result.sort { exactFileSize(for: $0) > exactFileSize(for: $1) }
        }

        cachedFilteredLibraryPhotos = result
    }

    public func libraryCount(for category: PhotoCategory) -> Int {
        allPhotos.reduce(into: 0) { count, item in
            let matches: Bool
            if item.categories.isEmpty {
                matches = item.isVideo ? (category == .video) : (category == .other)
            } else {
                matches = item.categories.contains(category)
            }
            if matches { count += 1 }
        }
    }

    // MARK: Junk Computed

    public var filteredJunkItems: [JunkItem] {
        switch junkFilter {
        case .all:
            return junkItems
        case .category(let cat):
            return junkItems.filter { $0.category == cat }
        }
    }

    public func junkCount(for filter: JunkFilter) -> Int {
        switch filter {
        case .all:
            return junkItems.count
        case .category(let cat):
            return junkItems.filter { $0.category == cat }.count
        }
    }

    public var selectedJunkBytes: Int64 {
        junkItems
            .filter { selectedJunkIDs.contains($0.id) }
            .reduce(Int64(0)) { $0 + max(0, $1.photo.estimatedFileSize) }
    }

    // MARK: Similar Computed

    public var currentGroup: SimilarGroup? {
        guard similarGroups.indices.contains(currentGroupIndex) else { return nil }
        return similarGroups[currentGroupIndex]
    }

    public var filteredSimilarGroups: [SimilarGroup] {
        switch similarGroupFilter {
        case .all:
            return similarGroups
        case .withFaces:
            return similarGroups.filter { group in
                group.items.contains { $0.hasFaces || ($0.scoreBreakdown?.faceCount ?? 0) > 0 }
            }
        case .withClosedEyes:
            return similarGroups.filter { group in
                group.items.contains { $0.scoreBreakdown?.hasClosedEyes == true }
            }
        }
    }

    public func similarGroupCount(for filter: SimilarGroupFilter) -> Int {
        switch filter {
        case .all:
            return similarGroups.count
        case .withFaces:
            return similarGroups.filter { group in
                group.items.contains { $0.hasFaces || ($0.scoreBreakdown?.faceCount ?? 0) > 0 }
            }.count
        case .withClosedEyes:
            return similarGroups.filter { group in
                group.items.contains { $0.scoreBreakdown?.hasClosedEyes == true }
            }.count
        }
    }

    public var allGroupsSelectionSummary: (keptCount: Int, deleteCount: Int, freedBytes: Int64) {
        var keptIDsSet: Set<String> = []
        var deleteItemsByID: [String: PhotoItem] = [:]

        for group in similarGroups {
            let kept = keptIDs(for: group)
            keptIDsSet.formUnion(kept)
            for item in group.items where !kept.contains(item.id) {
                deleteItemsByID[item.id] = item
            }
        }
        for keptID in keptIDsSet {
            deleteItemsByID.removeValue(forKey: keptID)
        }

        let freedBytes = deleteItemsByID.values.reduce(Int64(0)) { $0 + max(0, $1.estimatedFileSize) }
        return (keptIDsSet.count, deleteItemsByID.count, freedBytes)
    }

    public var quickCleanAllSummary: (keepCount: Int, deleteCount: Int, freedBytes: Int64) {
        var keep = 0
        var deleteCount = 0
        var bytes: Int64 = 0
        for group in similarGroups {
            let bestID = group.recommendedKeepID
            for item in group.items {
                if item.id == bestID {
                    keep += 1
                } else {
                    deleteCount += 1
                    bytes += max(0, item.estimatedFileSize)
                }
            }
        }
        return (keep, deleteCount, bytes)
    }

    // MARK: Compression Computed

    public var filteredCompressionCandidates: [PhotoItem] {
        let base: [PhotoItem]
        switch compressionFilter {
        case .all:
            base = compressionCandidates
        case .videos:
            base = compressionCandidates.filter(\.isVideo)
        case .photos:
            base = compressionCandidates.filter { !$0.isVideo }
        }
        return base.sorted { exactFileSize(for: $0) > exactFileSize(for: $1) }
    }

    public func exactFileSize(for item: PhotoItem) -> Int64 {
        exactFileSizesByID[item.id] ?? item.estimatedFileSize
    }

    public func estimatedCompressedBytes(for item: PhotoItem) -> Int64 {
        let exactBytes = exactFileSize(for: item)
        let sizedItem: PhotoItem
        if exactBytes != item.estimatedFileSize {
            sizedItem = PhotoItem(
                id: item.id,
                creationDate: item.creationDate,
                modificationDate: item.modificationDate,
                pixelWidth: item.pixelWidth,
                pixelHeight: item.pixelHeight,
                isVideo: item.isVideo,
                duration: item.duration,
                isScreenshot: item.isScreenshot,
                isFavorite: item.isFavorite,
                estimatedFileSize: exactBytes,
                qualityScore: item.qualityScore,
                aestheticScore: item.aestheticScore,
                faceQualityScore: item.faceQualityScore,
                hasFaces: item.hasFaces,
                scoreBreakdown: item.scoreBreakdown,
                categories: item.categories,
                isLivePhoto: item.isLivePhoto
            )
        } else {
            sizedItem = item
        }
        return compressor.estimatedCompressedBytes(for: sizedItem, preset: compressionPreset)
    }

    public func estimatedTotalCompressionSavings() -> (originalBytes: Int64, estimatedBytes: Int64, savedBytes: Int64) {
        let selected = compressionCandidates.filter { selectedCompressionIDs.contains($0.id) }
        var original: Int64 = 0
        var estimated: Int64 = 0
        for item in selected {
            if skipLivePhotosInCompression && item.isLivePhoto { continue }
            let orig = max(0, exactFileSize(for: item))
            let est = min(orig, max(0, estimatedCompressedBytes(for: item)))
            original += orig
            estimated += est
        }
        return (original, estimated, max(0, original - estimated))
    }

    // MARK: Story Picker Computed

    public var totalStoryPickedBytes: Int64 {
        storyPickedPhotos.reduce(Int64(0)) { $0 + max(0, exactFileSize(for: $1)) }
    }

    public var estimatedStoryVideoDurationSeconds: Double {
        let count = Double(storyPickedPhotos.count)
        guard count > 0 else { return 0 }
        let titleBonus = storyVideoTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.0 : 2.2
        return count * storyVideoSecondsPerPhoto + titleBonus
    }

    // MARK: - Lifecycle & Permissions

    public func onAppear() async {
        authStatus = photoLibrary.authorizationStatus()
        if isAuthorized {
            await loadInitialLibraryData()
        }
    }

    public func requestPermission() async {
        let status = await photoLibrary.requestAuthorization()
        authStatus = status
        if isAuthorized {
            await loadInitialLibraryData()
        }
    }

    public func refreshPermissionStatus() async {
        authStatus = photoLibrary.authorizationStatus()
        if isAuthorized {
            await loadInitialLibraryData()
        }
    }

    public func openSystemSettingsPhotos() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
    }

    public func loadInitialLibraryData() async {
        async let fetchedAlbums = photoLibrary.fetchAlbums()
        async let fetchedEmptyAlbums = photoLibrary.fetchEmptyAlbums()
        async let loadedStats = cacheStore.stats()
        async let loadedSavedPeople = cacheStore.loadSavedPeople()

        let (loadedAlbums, loadedEmptyAlbums, fetchedStats, restoredSavedPeople) = await (
            fetchedAlbums,
            fetchedEmptyAlbums,
            loadedStats,
            loadedSavedPeople
        )
        self.albums = loadedAlbums
        self.emptyAlbums = loadedEmptyAlbums
        self.cacheStats = fetchedStats
        self.savedPeople = restoredSavedPeople

        if case .album(let savedID, _) = selectedScope {
            isAdjustingScopeInternally = true
            if let matchingAlbum = loadedAlbums.first(where: { $0.id == savedID }) {
                selectedScope = .album(id: matchingAlbum.id, title: matchingAlbum.title)
            } else {
                selectedScope = .last30Days
            }
            isAdjustingScopeInternally = false
            persistScanPreferences()
        }

        if storyPickedIDs.isEmpty,
           let existingPickedAlbum = loadedAlbums.first(where: { $0.title == effectivePickedAlbumName }) {
            let items = await photoLibrary.fetchAssets(
                scope: .album(id: existingPickedAlbum.id, title: existingPickedAlbum.title)
            )
            let photoOnly = items.filter { !$0.isVideo }
            if !photoOnly.isEmpty {
                setStoryPickedPhotos(photoOnly)
            }
        }

        let shouldAutoRestore = !didBootstrapThisSession && fetchedStats.entryCount > 0 && !hasScannedOnce && !isScanning
        didBootstrapThisSession = true
        if shouldAutoRestore {
            startScan()
        }
    }

    public func refreshCacheStats() async {
        cacheStats = await cacheStore.stats()
    }

    public func clearAnalysisCache() async {
        guard !isScanning, !isPerformingAction else { return }
        await cacheStore.clearAll()
        cachedFaceCropsByAsset.removeAll()
        allFaceCandidates.removeAll()
        await refreshCacheStats()
        showToast("Đã xóa bộ nhớ đệm phân tích ảnh.")
    }

    public func deleteAllEmptyAlbums() async {
        let ids = emptyAlbums.map(\.id)
        guard !ids.isEmpty, !isPerformingAction else { return }
        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            let deletedCount = try await photoLibrary.deleteEmptyAlbums(ids: ids)
            emptyAlbums = await photoLibrary.fetchEmptyAlbums()
            albums = await photoLibrary.fetchAlbums()
            showToast("Đã dọn sạch \(deletedCount) album rỗng trong Apple Photos.")
        } catch {
            handleError(error, context: "Không thể xóa album rỗng")
        }
    }

    // MARK: - Thumbnail & Prefetching

    public func prefetchThumbnails(assetIDs: [String], targetSize: CGSize = DesignTokens.thumbnailTargetSize) {
        guard !assetIDs.isEmpty else { return }
        photoLibrary.startCachingThumbnails(assetIDs: assetIDs, targetSize: targetSize)
    }

    public func stopPrefetchingThumbnails(assetIDs: [String], targetSize: CGSize = DesignTokens.thumbnailTargetSize) {
        guard !assetIDs.isEmpty else { return }
        photoLibrary.stopCachingThumbnails(assetIDs: assetIDs, targetSize: targetSize)
    }

    private func cacheKey(assetID: String, targetSize: CGSize) -> String {
        let w = Int(targetSize.width.rounded())
        let h = Int(targetSize.height.rounded())
        return "\(assetID)_\(w)x\(h)"
    }

    public func cachedThumbnail(for assetID: String, targetSize: CGSize = DesignTokens.thumbnailTargetSize) -> NSImage? {
        let key = cacheKey(assetID: assetID, targetSize: targetSize) as NSString
        return thumbnailCache.object(forKey: key)
    }

    public func thumbnail(for assetID: String, targetSize: CGSize = DesignTokens.thumbnailTargetSize) async -> NSImage? {
        let keyString = cacheKey(assetID: assetID, targetSize: targetSize)
        if let cached = thumbnailCache.object(forKey: keyString as NSString) {
            return cached
        }

        if let existingTask = inFlightThumbnails[keyString] {
            return await existingTask.value
        }

        let library = photoLibrary
        let task = Task<NSImage?, Never> {
            await library.loadThumbnail(assetID: assetID, targetSize: targetSize)
        }
        inFlightThumbnails[keyString] = task
        let image = await task.value
        inFlightThumbnails.removeValue(forKey: keyString)

        if let image {
            let cost = Int(targetSize.width * targetSize.height * 4)
            thumbnailCache.setObject(image, forKey: keyString as NSString, cost: max(cost, 1))
        }
        return image
    }

    public func faceThumbnail(
        for assetID: String,
        faceBox: CGRect,
        targetSize: CGSize = CGSize(width: 220, height: 220)
    ) async -> NSImage? {
        let boxKey = String(
            format: "face_%@_%.2f_%.2f_%.2f_%.2f",
            assetID,
            faceBox.origin.x,
            faceBox.origin.y,
            faceBox.size.width,
            faceBox.size.height
        )
        if let cached = thumbnailCache.object(forKey: boxKey as NSString) {
            return cached
        }

        guard let cgImage = await photoLibrary.loadCGImage(assetID: assetID, targetSize: CGSize(width: 512, height: 512)) else {
            return await thumbnail(for: assetID, targetSize: targetSize)
        }

        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        let padX = faceBox.width * 0.30
        let padY = faceBox.height * 0.30
        let normX = max(0, faceBox.origin.x - padX)
        let normY = max(0, faceBox.origin.y - padY)
        let normW = min(1.0 - normX, faceBox.width + padX * 2)
        let normH = min(1.0 - normY, faceBox.height + padY * 2)

        let cropRect = CGRect(
            x: normX * imgW,
            y: (1.0 - normY - normH) * imgH,
            width: max(8, normW * imgW),
            height: max(8, normH * imgH)
        ).integral.intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        let finalImage: NSImage
        if cropRect.width >= 8, cropRect.height >= 8, let cropped = cgImage.cropping(to: cropRect) {
            finalImage = NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
        } else {
            finalImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }

        thumbnailCache.setObject(finalImage, forKey: boxKey as NSString, cost: Int(targetSize.width * targetSize.height * 4))
        return finalImage
    }

    public func fullImage(for assetID: String, maxDimension: CGFloat = 2000) async -> NSImage? {
        await photoLibrary.loadFullImage(assetID: assetID, maxDimension: maxDimension)
    }

    // MARK: - Scanning

    public func startScan() {
        guard isAuthorized else { return }
        cancelScan()

        isScanning = true
        scanProgress = ScanProgress(phase: "Đang tải danh sách ảnh từ Apple Photos...", completed: 0, total: 1)

        let scope = selectedScope.toScanScope()
        let scanOptions = ScanOptions(
            similarityThreshold: similarityPreset.threshold,
            includeCrossDayDuplicates: includeCrossDayDuplicates
        )
        let library = photoLibrary
        let visionAnalyzer = analyzer

        scanTask = Task { [weak self] in
            guard let self else { return }

            let assets = await library.fetchAssets(scope: scope)
            if Task.isCancelled {
                await MainActor.run {
                    self.isScanning = false
                }
                return
            }

            if assets.isEmpty {
                await MainActor.run {
                    self.isScanning = false
                    self.hasScannedOnce = true
                    self.totalScannedCount = 0
                    self.lastScanDuration = 0
                    self.allPhotos = []
                    self.personClusters = []
                    self.rebuildFilteredLibraryPhotos()
                    self.selectedLibraryIDs = []
                    self.compressionCandidates = []
                    self.selectedCompressionIDs = []
                    self.didLoadExactCompressionSizes = false
                    self.junkItems = []
                    self.selectedJunkIDs = []
                    self.similarGroups = []
                    self.keptSelectionByGroup = [:]
                    self.currentGroupIndex = 0
                    self.totalGroupsAtScanStart = 0
                    self.resolvedGroupsCount = 0
                    self.showToast("Không tìm thấy ảnh nào trong phạm vi đã chọn.")
                }
                return
            }

            await MainActor.run {
                self.scanProgress = ScanProgress(
                    phase: "Đang phân tích \(assets.count) ảnh bằng Apple Vision...",
                    completed: 0,
                    total: assets.count
                )
            }

            let result = await visionAnalyzer.analyze(
                items: assets,
                imageLoader: { assetID, size in
                    await library.loadCGImage(assetID: assetID, targetSize: size)
                },
                options: scanOptions,
                progress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.isScanning else { return }
                        self.scanProgress = progress
                    }
                }
            )

            if Task.isCancelled {
                await MainActor.run {
                    self.isScanning = false
                }
                await self.refreshCacheStats()
                return
            }

            await MainActor.run {
                self.applyScanResult(result, fallbackAssets: assets)
            }
            await self.refreshCacheStats()
            await self.refreshSavedPeopleMatchesIfNeeded()
            if self.selectedTab == .people {
                await self.loadFaceCandidatesIfNeeded(forceReload: true)
            }
            if self.selectedTab == .compression {
                await self.loadCompressionCandidatesIfNeeded()
            }
        }
    }

    public func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        if isScanning {
            isScanning = false
            showToast("Đã dừng quét (đã lưu phần đã phân tích vào cache).")
            Task { await refreshCacheStats() }
        }
    }

    private func applyScanResult(_ result: ScanResult, fallbackAssets: [PhotoItem]) {
        isScanning = false
        hasScannedOnce = true
        totalScannedCount = result.totalScanned
        lastScanDuration = result.durationSeconds

        let scannedList = result.allScannedPhotos.isEmpty ? fallbackAssets : result.allScannedPhotos
        allPhotos = scannedList
        personClusters = result.personClusters
        selectedLibraryIDs = []
        libraryLastClickedID = nil
        if let personID = selectedPersonID, !effectivePersonClusters.contains(where: { $0.id == personID }) {
            selectedPersonID = nil
        }
        storySelectedPersonIDs.formIntersection(Set(effectivePersonClusters.map(\.id)))
        rebuildFilteredLibraryPhotos()
        rebuildUnmatchedPhotosWithFaces()

        if !storyPickedIDs.isEmpty {
            let byID = Dictionary(uniqueKeysWithValues: scannedList.map { ($0.id, $0) })
            let refreshed = storyPickedPhotos.map { byID[$0.id] ?? $0 }
            setStoryPickedPhotos(refreshed)
        }

        didLoadExactCompressionSizes = false
        compressionCandidates = scannedList.filter { item in
            item.isVideo || item.estimatedFileSize >= 1_500_000 || (item.pixelWidth * item.pixelHeight >= 4_000_000)
        }
        selectedCompressionIDs.formIntersection(Set(compressionCandidates.map(\.id)))

        junkItems = result.junkItems
        selectedJunkIDs = []
        focusedJunkID = result.junkItems.first?.id

        similarGroups = result.similarGroups
        similarGroupFilter = .all
        currentGroupIndex = 0
        highlightedPhotoIndex = 0
        totalGroupsAtScanStart = result.similarGroups.count
        resolvedGroupsCount = 0
        similarLastClickedByGroup = [:]

        var initialKeepMap: [UUID: Set<String>] = [:]
        for group in result.similarGroups {
            initialKeepMap[group.id] = [group.recommendedKeepID]
        }
        keptSelectionByGroup = initialKeepMap

        let warmIDs = Array(scannedList.prefix(80).map(\.id))
        prefetchThumbnails(assetIDs: warmIDs)

        let formattedDuration = result.durationSeconds < 0.1
            ? "<0.1s"
            : String(format: "%.1fs", result.durationSeconds)

        if result.reclusteredFromCache {
            showToast("Nạp tức thì \(result.cachedHitsCount) ảnh từ cache (\(formattedDuration)).")
        } else if result.cachedHitsCount > 0 {
            showToast("Quét \(result.newlyAnalyzedCount) ảnh mới + nạp \(result.cachedHitsCount) ảnh từ cache (\(formattedDuration)).")
        } else {
            showToast("Quét xong \(result.totalScanned) ảnh: \(result.junkItems.count) ảnh rác, \(result.similarGroups.count) nhóm tương tự.")
        }
    }

    // MARK: - Interactive People Linker ("Chọn People": A -> A+B -> A+B+C)

    public func openPeopleStudio(initialClusterID: String? = nil) {
        selectedTab = .people
        Task {
            await loadFaceCandidatesIfNeeded(forceReload: false)
            if let clusterID = initialClusterID {
                if clusterID.hasPrefix("saved_"),
                   let group = savedPeople.first(where: { "saved_\($0.id)" == clusterID }) {
                    await startPersonBuilder(fromSaved: group)
                } else if let cluster = personClusters.first(where: { $0.id == clusterID }) {
                    let seed = FaceSeed(
                        assetID: cluster.representativeAssetID,
                        faceIndex: 0,
                        boundingBox: cluster.representativeFaceBox
                    )
                    await startPersonBuilder(with: seed, initialName: cluster.displayName)
                }
            }
        }
    }

    public func loadFaceCandidatesIfNeeded(forceReload: Bool = false) async {
        guard isAuthorized else { return }
        if !forceReload && !allFaceCandidates.isEmpty && !cachedFaceCropsByAsset.isEmpty {
            rebuildUnmatchedPhotosWithFaces()
            return
        }

        isLoadingFaceCandidates = true
        defer { isLoadingFaceCandidates = false }

        async let loadedCrops = cacheStore.loadAllFaceCrops()
        async let loadedSaved = cacheStore.loadSavedPeople()
        let (cropsByAsset, restoredSaved) = await (loadedCrops, loadedSaved)

        cachedFaceCropsByAsset = cropsByAsset
        savedPeople = restoredSaved

        let validAssetIDs = allPhotos.isEmpty ? Set(cropsByAsset.keys) : Set(allPhotos.map(\.id))
        var cards: [FaceCandidateCard] = []
        var representedAssetIDs: Set<String> = []

        // 1. Add micro-clusters first (sorted by photo count descending)
        for cluster in personClusters {
            let crops = cropsByAsset[cluster.representativeAssetID] ?? []
            let matchedFaceIndex = bestMatchingFaceIndex(for: cluster.representativeFaceBox, in: crops)
            let box = crops.indices.contains(matchedFaceIndex) ? crops[matchedFaceIndex].boundingBox : cluster.representativeFaceBox
            let seed = FaceSeed(assetID: cluster.representativeAssetID, faceIndex: matchedFaceIndex, boundingBox: box)
            cards.append(
                FaceCandidateCard(
                    seed: seed,
                    photoCount: cluster.photoCount,
                    sourceClusterID: cluster.id,
                    displayLabel: cluster.displayName
                )
            )
            representedAssetIDs.formUnion(cluster.assetIDs)
        }

        // 2. Add ungrouped solo faces so users can ALWAYS pick/link missed photos (A -> A+B -> A+B+C)
        let soloPhotos = allPhotos.filter { item in
            !item.isVideo
                && !representedAssetIDs.contains(item.id)
                && !(cropsByAsset[item.id] ?? []).isEmpty
        }
        var soloCounter = 1
        for photo in soloPhotos.prefix(160) {
            guard validAssetIDs.contains(photo.id), let crops = cropsByAsset[photo.id] else { continue }
            for (faceIdx, crop) in crops.enumerated() {
                let seed = FaceSeed(assetID: photo.id, faceIndex: faceIdx, boundingBox: crop.boundingBox)
                cards.append(
                    FaceCandidateCard(
                        seed: seed,
                        photoCount: 1,
                        sourceClusterID: nil,
                        displayLabel: "Mặt lẻ #\(soloCounter)"
                    )
                )
                soloCounter += 1
            }
        }

        allFaceCandidates = cards
        rebuildUnmatchedPhotosWithFaces()
        rebuildFilteredLibraryPhotos()
    }

    private func bestMatchingFaceIndex(for box: CGRect, in crops: [FaceCropRecord]) -> Int {
        guard !crops.isEmpty else { return 0 }
        var bestIdx = 0
        var bestDiff = CGFloat.greatestFiniteMagnitude
        for (idx, crop) in crops.enumerated() {
            let diff = abs(crop.boundingBox.origin.x - box.origin.x)
                + abs(crop.boundingBox.origin.y - box.origin.y)
                + abs(crop.boundingBox.width - box.width)
                + abs(crop.boundingBox.height - box.height)
            if diff < bestDiff {
                bestDiff = diff
                bestIdx = idx
            }
        }
        return bestIdx
    }

    public func startNewPersonBuilder() {
        peopleMatchTask?.cancel()
        activePersonGroupID = nil
        activePersonName = ""
        activePersonSeeds = []
        activePersonIncludedIDs = []
        activePersonExcludedIDs = []
        activePersonThreshold = 0.42
        activePersonMatches = []
        rebuildUnmatchedPhotosWithFaces()
    }

    public func startPersonBuilder(with seed: FaceSeed, initialName: String = "") async {
        activePersonGroupID = nil
        activePersonName = initialName
        activePersonSeeds = [seed]
        activePersonIncludedIDs = [seed.assetID]
        activePersonExcludedIDs = []
        activePersonThreshold = 0.42
        await recomputeActivePersonMatches()
    }

    public func startPersonBuilder(fromSaved group: SavedPersonGroup) async {
        activePersonGroupID = group.id
        activePersonName = group.name
        activePersonSeeds = group.seedFaces
        activePersonIncludedIDs = Set(group.includedAssetIDs)
        activePersonExcludedIDs = Set(group.excludedAssetIDs)
        activePersonThreshold = group.threshold
        await recomputeActivePersonMatches()
    }

    public func linkSeedToActivePerson(_ seed: FaceSeed) async {
        if activePersonSeeds.isEmpty {
            await startPersonBuilder(with: seed)
            return
        }
        if !activePersonSeeds.contains(where: { $0.id == seed.id }) {
            activePersonSeeds.append(seed)
        }
        activePersonExcludedIDs.remove(seed.assetID)
        activePersonIncludedIDs.insert(seed.assetID)
        await recomputeActivePersonMatches()
        showToast("Đã liên kết thêm mẫu mặt mới — nhóm hiện có \(activePersonMatches.count) ảnh.")
    }

    public func linkPhotoToActivePerson(assetID: String) async {
        if cachedFaceCropsByAsset.isEmpty {
            cachedFaceCropsByAsset = await cacheStore.loadAllFaceCrops()
        }
        activePersonExcludedIDs.remove(assetID)
        activePersonIncludedIDs.insert(assetID)

        if let crops = cachedFaceCropsByAsset[assetID], !crops.isEmpty {
            // Pick largest face crop in that photo as the new seed B
            let largestIndex = crops.enumerated().max { lhs, rhs in
                (lhs.element.boundingBox.width * lhs.element.boundingBox.height)
                    < (rhs.element.boundingBox.width * rhs.element.boundingBox.height)
            }?.offset ?? 0
            let seed = FaceSeed(
                assetID: assetID,
                faceIndex: largestIndex,
                boundingBox: crops[largestIndex].boundingBox
            )
            if !activePersonSeeds.contains(where: { $0.id == seed.id }) {
                activePersonSeeds.append(seed)
            }
        }

        await recomputeActivePersonMatches()
        showToast("Đã liên kết thêm mẫu mặt mới — nhóm hiện có \(activePersonMatches.count) ảnh.")
    }

    public func removeSeedFromActivePerson(_ seed: FaceSeed) async {
        activePersonSeeds.removeAll { $0.id == seed.id }
        if activePersonSeeds.isEmpty {
            activePersonMatches = []
            rebuildUnmatchedPhotosWithFaces()
            return
        }
        await recomputeActivePersonMatches()
    }

    public func excludePhotoFromActivePerson(assetID: String) async {
        activePersonExcludedIDs.insert(assetID)
        activePersonIncludedIDs.remove(assetID)
        activePersonSeeds.removeAll { $0.assetID == assetID }
        activePersonMatches.removeAll { $0.id == assetID }
        rebuildUnmatchedPhotosWithFaces()
        if !activePersonSeeds.isEmpty {
            await recomputeActivePersonMatches()
        }
        showToast("Đã loại ảnh khỏi nhóm người này.")
    }

    public func updateActivePersonThreshold(_ newThreshold: Float) async {
        let clamped = min(max(newThreshold, 0.25), 0.58)
        activePersonThreshold = clamped
        guard !activePersonSeeds.isEmpty else { return }
        await recomputeActivePersonMatches()
    }

    public func recomputeActivePersonMatches() async {
        peopleMatchTask?.cancel()
        guard !activePersonSeeds.isEmpty else {
            activePersonMatches = []
            rebuildUnmatchedPhotosWithFaces()
            return
        }

        let candidates = allPhotos.filter { !$0.isVideo }
        let seeds = activePersonSeeds
        let excluded = activePersonExcludedIDs
        let included = activePersonIncludedIDs
        let threshold = activePersonThreshold
        let visionAnalyzer = analyzer

        isMatchingPeople = true
        let task = Task<[VisualSearchMatch], Never> {
            await visionAnalyzer.matchPhotosForFaceSeeds(
                seedFaces: seeds,
                candidates: candidates,
                excludedAssetIDs: excluded,
                includedAssetIDs: included,
                threshold: threshold
            )
        }
        peopleMatchTask = task
        let matches = await task.value
        guard !Task.isCancelled else { return }

        activePersonMatches = matches
        isMatchingPeople = false
        rebuildUnmatchedPhotosWithFaces()
    }

    public func saveActivePersonGroup() async {
        guard !activePersonSeeds.isEmpty else {
            showToast("Hãy chọn ít nhất 1 khuôn mặt mẫu trước khi lưu.")
            return
        }

        let trimmedName = activePersonName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "Người #\(savedPeople.count + 1)" : trimmedName
        activePersonName = finalName

        let groupID = activePersonGroupID ?? UUID().uuidString
        let matchedIDs = activePersonMatches.map(\.id)
        let group = SavedPersonGroup(
            id: groupID,
            name: finalName,
            seedFaces: activePersonSeeds,
            includedAssetIDs: Array(activePersonIncludedIDs),
            excludedAssetIDs: Array(activePersonExcludedIDs),
            threshold: activePersonThreshold,
            matchedAssetIDs: matchedIDs
        )

        await cacheStore.savePersonGroup(group)
        activePersonGroupID = groupID
        savedPeople = await cacheStore.loadSavedPeople()
        rebuildFilteredLibraryPhotos()
        showToast("Đã lưu nhóm \"\(finalName)\" (\(group.seedFaces.count) mẫu mặt · \(matchedIDs.count) ảnh).")
    }

    public func deleteSavedPersonGroup(id: String) async {
        await cacheStore.deletePersonGroup(id: id)
        savedPeople.removeAll { $0.id == id }
        if activePersonGroupID == id {
            startNewPersonBuilder()
        }
        if selectedPersonID == "saved_\(id)" {
            selectedPersonID = nil
        }
        storySelectedPersonIDs.remove("saved_\(id)")
        rebuildFilteredLibraryPhotos()
        showToast("Đã xóa nhóm người đã lưu.")
    }

    public func sendActivePersonMatchesToStoryPicker() {
        let ids = activePersonMatches.map(\.id)
        guard !ids.isEmpty else {
            showToast("Chưa có ảnh khớp nào để đưa sang Chọn ảnh & Video.")
            return
        }
        addPhotosToStoryPick(ids)
        selectedTab = .storyPicker
    }

    private func rebuildUnmatchedPhotosWithFaces() {
        let matchedSet = Set(activePersonMatches.map(\.id))
        let excludedSet = activePersonExcludedIDs
        let faceAssetSet = Set(cachedFaceCropsByAsset.compactMap { $0.value.isEmpty ? nil : $0.key })

        unmatchedPhotosWithFaces = allPhotos.filter { item in
            guard !item.isVideo else { return false }
            guard !matchedSet.contains(item.id), !excludedSet.contains(item.id) else { return false }
            return item.hasFaces || faceAssetSet.contains(item.id)
        }
    }

    private func refreshSavedPeopleMatchesIfNeeded() async {
        guard !savedPeople.isEmpty, !allPhotos.isEmpty else { return }
        let candidates = allPhotos.filter { !$0.isVideo }
        var updatedList: [SavedPersonGroup] = []
        for var group in savedPeople {
            let matches = await analyzer.matchPhotosForFaceSeeds(
                seedFaces: group.seedFaces,
                candidates: candidates,
                excludedAssetIDs: Set(group.excludedAssetIDs),
                includedAssetIDs: Set(group.includedAssetIDs),
                threshold: group.threshold
            )
            group.matchedAssetIDs = matches.map(\.id)
            await cacheStore.savePersonGroup(group)
            updatedList.append(group)
        }
        savedPeople = updatedList
        rebuildFilteredLibraryPhotos()
    }

    // MARK: - Library Browser Actions

    public func handleLibraryTileClick(photoID: String, shiftPressed: Bool) {
        let visible = cachedFilteredLibraryPhotos
        if shiftPressed,
           let anchorID = libraryLastClickedID,
           let anchorIndex = visible.firstIndex(where: { $0.id == anchorID }),
           let targetIndex = visible.firstIndex(where: { $0.id == photoID }) {
            let lower = min(anchorIndex, targetIndex)
            let upper = max(anchorIndex, targetIndex)
            let shouldSelect = !selectedLibraryIDs.contains(photoID)
            for idx in lower...upper {
                let id = visible[idx].id
                if shouldSelect {
                    selectedLibraryIDs.insert(id)
                } else {
                    selectedLibraryIDs.remove(id)
                }
            }
            libraryLastClickedID = photoID
            return
        }

        if selectedLibraryIDs.contains(photoID) {
            selectedLibraryIDs.remove(photoID)
        } else {
            selectedLibraryIDs.insert(photoID)
        }
        libraryLastClickedID = photoID
    }

    public func selectAllFilteredLibrary() {
        for item in cachedFilteredLibraryPhotos {
            selectedLibraryIDs.insert(item.id)
        }
    }

    public func clearLibrarySelection() {
        selectedLibraryIDs.removeAll()
        libraryLastClickedID = nil
    }

    public func deleteSelectedLibraryPhotos() async {
        let idsToDelete = Array(selectedLibraryIDs)
        guard !idsToDelete.isEmpty, !isPerformingAction else { return }

        let bytesToFree = allPhotos
            .filter { selectedLibraryIDs.contains($0.id) }
            .reduce(Int64(0)) { $0 + max(0, exactFileSize(for: $1)) }

        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            try await photoLibrary.deleteAssets(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast("Đã chuyển \(deletedSet.count) ảnh vào Đã xóa gần đây (\(Formatters.fileSize(bytesToFree))).")
        } catch {
            handleError(error, context: "Không thể chuyển ảnh vào Đã xóa gần đây")
        }
    }

    public func addSelectedLibraryToCurated() async {
        addPhotosToStoryPick(Array(selectedLibraryIDs))
    }

    public func renamePerson(clusterID: String, name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if clusterID.hasPrefix("saved_"),
           let idx = savedPeople.firstIndex(where: { "saved_\($0.id)" == clusterID }) {
            savedPeople[idx].name = trimmed
            await cacheStore.savePersonGroup(savedPeople[idx])
            if activePersonGroupID == savedPeople[idx].id {
                activePersonName = trimmed
            }
            showToast("Đã đặt tên thành \"\(trimmed)\".")
            return
        }

        await cacheStore.savePersonName(clusterID: clusterID, name: trimmed)
        if let idx = personClusters.firstIndex(where: { $0.id == clusterID }) {
            personClusters[idx].displayName = trimmed
        }
        showToast("Đã đặt tên thành \"\(trimmed)\".")
    }

    public func sendToCompression(assetIDs: [String]) {
        guard !assetIDs.isEmpty else { return }
        let idSet = Set(assetIDs)
        let existingIDs = Set(compressionCandidates.map(\.id))
        let missingFromCandidates = allPhotos.filter { idSet.contains($0.id) && !existingIDs.contains($0.id) }
        if !missingFromCandidates.isEmpty {
            compressionCandidates.append(contentsOf: missingFromCandidates)
        }
        selectedCompressionIDs.formUnion(idSet)
        selectedTab = .compression
        Task { await loadCompressionCandidatesIfNeeded() }
    }

    // MARK: - Junk Actions

    public func toggleJunkSelection(_ id: String) {
        focusedJunkID = id
        if selectedJunkIDs.contains(id) {
            selectedJunkIDs.remove(id)
        } else {
            selectedJunkIDs.insert(id)
        }
    }

    public func selectAllFilteredJunk() {
        for item in filteredJunkItems {
            selectedJunkIDs.insert(item.id)
        }
    }

    public func deselectAllJunk() {
        selectedJunkIDs.removeAll()
    }

    public func deleteSelectedJunk() async {
        let idsToDelete = Array(selectedJunkIDs)
        guard !idsToDelete.isEmpty, !isPerformingAction else { return }

        let bytesToFree = selectedJunkBytes
        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            try await photoLibrary.deleteAssets(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast("Đã chuyển \(deletedSet.count) ảnh vào Đã xóa gần đây (\(Formatters.fileSize(bytesToFree))).")
        } catch {
            handleError(error, context: "Không thể chuyển ảnh vào Đã xóa gần đây")
        }
    }

    // MARK: - Similar Picker Actions (incl. Hướng B Bulk Deselect)

    public func keptIDs(for group: SimilarGroup) -> Set<String> {
        keptSelectionByGroup[group.id] ?? [group.recommendedKeepID]
    }

    public func isKept(_ photoID: String, in group: SimilarGroup) -> Bool {
        keptIDs(for: group).contains(photoID)
    }

    public func toggleKeep(photoID: String, in group: SimilarGroup) {
        var current = keptIDs(for: group)
        if current.contains(photoID) {
            current.remove(photoID)
        } else {
            current.insert(photoID)
        }
        keptSelectionByGroup[group.id] = current
        similarLastClickedByGroup[group.id] = photoID

        if let idx = group.items.firstIndex(where: { $0.id == photoID }) {
            highlightedPhotoIndex = idx
        }
    }

    public func handleSimilarTileClick(photoID: String, in group: SimilarGroup, shiftPressed: Bool) {
        if shiftPressed,
           let anchorID = similarLastClickedByGroup[group.id],
           let anchorIdx = group.items.firstIndex(where: { $0.id == anchorID }),
           let targetIdx = group.items.firstIndex(where: { $0.id == photoID }) {
            var current = keptIDs(for: group)
            let shouldKeep = !current.contains(photoID)
            let lower = min(anchorIdx, targetIdx)
            let upper = max(anchorIdx, targetIdx)
            for idx in lower...upper {
                let id = group.items[idx].id
                if shouldKeep {
                    current.insert(id)
                } else {
                    current.remove(id)
                }
            }
            keptSelectionByGroup[group.id] = current
            similarLastClickedByGroup[group.id] = photoID
            highlightedPhotoIndex = targetIdx
            return
        }

        toggleKeep(photoID: photoID, in: group)
    }

    public func keepAllInGroup(_ group: SimilarGroup) {
        keptSelectionByGroup[group.id] = Set(group.items.map(\.id))
    }

    public func resetGroupToRecommended(_ group: SimilarGroup) {
        keptSelectionByGroup[group.id] = [group.recommendedKeepID]
    }

    public func keepAllAcrossAllGroups() {
        var updated = keptSelectionByGroup
        for group in similarGroups {
            updated[group.id] = Set(group.items.map(\.id))
        }
        keptSelectionByGroup = updated
        showToast("Đã bỏ đánh dấu xóa tất cả — đang giữ toàn bộ ảnh.")
    }

    public func resetAllGroupsToRecommended() {
        var updated: [UUID: Set<String>] = [:]
        for group in similarGroups {
            updated[group.id] = [group.recommendedKeepID]
        }
        keptSelectionByGroup = updated
        showToast("Đã khôi phục đề xuất ảnh đẹp nhất cho tất cả nhóm.")
    }

    public func toggleKeepByNumber(_ oneBasedIndex: Int) {
        guard let group = currentGroup else { return }
        let idx = oneBasedIndex - 1
        guard group.items.indices.contains(idx) else { return }
        toggleKeep(photoID: group.items[idx].id, in: group)
    }

    public func nextGroup() {
        guard !similarGroups.isEmpty else { return }
        currentGroupIndex = (currentGroupIndex < similarGroups.count - 1) ? (currentGroupIndex + 1) : 0
        highlightedPhotoIndex = 0
    }

    public func previousGroup() {
        guard !similarGroups.isEmpty else { return }
        currentGroupIndex = (currentGroupIndex > 0) ? (currentGroupIndex - 1) : (similarGroups.count - 1)
        highlightedPhotoIndex = 0
    }

    public func openGroupInFocusMode(_ group: SimilarGroup) {
        if let idx = similarGroups.firstIndex(where: { $0.id == group.id }) {
            currentGroupIndex = idx
            highlightedPhotoIndex = 0
            similarViewMode = .focus
        }
    }

    public func openQuickLookForHighlightedPhoto() {
        guard let group = currentGroup, !group.items.isEmpty else { return }
        let safeIndex = min(max(0, highlightedPhotoIndex), group.items.count - 1)
        previewPhoto = group.items[safeIndex]
    }

    public func commitCurrentGroup() async {
        guard let group = currentGroup else { return }
        await commitGroup(group)
    }

    public func commitGroup(_ group: SimilarGroup) async {
        guard !isPerformingAction else { return }
        let kept = keptIDs(for: group)
        let toDeleteItems = group.items.filter { !kept.contains($0.id) }
        let idsToDelete = toDeleteItems.map(\.id)
        let bytesToFree = toDeleteItems.reduce(Int64(0)) { $0 + max(0, $1.estimatedFileSize) }

        if idsToDelete.isEmpty {
            markGroupResolved(groupID: group.id)
            showToast("Đã giữ toàn bộ \(group.items.count) ảnh trong nhóm.")
            return
        }

        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            try await photoLibrary.deleteAssets(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            markGroupResolved(groupID: group.id)
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast("Giữ \(kept.count) · Đã chuyển \(deletedSet.count) ảnh vào Đã xóa gần đây.")
        } catch {
            handleError(error, context: "Không thể chốt nhóm ảnh")
        }
    }

    public func deleteAllMarkedDuplicatesAcrossGroups() async {
        guard !similarGroups.isEmpty, !isPerformingAction else { return }

        var allKeptIDs: Set<String> = []
        var unselectedByID: [String: PhotoItem] = [:]

        for group in similarGroups {
            let kept = keptIDs(for: group)
            allKeptIDs.formUnion(kept)
            for item in group.items where !kept.contains(item.id) {
                unselectedByID[item.id] = item
            }
        }

        for keptID in allKeptIDs {
            unselectedByID.removeValue(forKey: keptID)
        }

        let idsToDelete = Array(unselectedByID.keys)
        guard !idsToDelete.isEmpty else {
            showToast("Không có ảnh trùng nào được đánh dấu xóa.")
            return
        }

        let bytesToFree = unselectedByID.values.reduce(Int64(0)) { $0 + max(0, $1.estimatedFileSize) }

        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            try await photoLibrary.deleteAssets(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            resolvedGroupsCount += similarGroups.count
            similarGroups.removeAll()
            keptSelectionByGroup.removeAll()
            similarLastClickedByGroup.removeAll()
            currentGroupIndex = 0
            highlightedPhotoIndex = 0
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast("Đã giữ \(allKeptIDs.count) ảnh · Chuyển \(deletedSet.count) ảnh trùng vào Đã xóa gần đây (\(Formatters.fileSize(bytesToFree))).")
        } catch {
            handleError(error, context: "Không thể xóa hàng loạt ảnh trùng")
        }
    }

    public func addAllKeptPhotosToCurated() async {
        var orderedKeptIDs: [String] = []
        var seen: Set<String> = []
        for group in similarGroups {
            let kept = keptIDs(for: group)
            for item in group.items where kept.contains(item.id) {
                if seen.insert(item.id).inserted {
                    orderedKeptIDs.append(item.id)
                }
            }
        }
        addPhotosToStoryPick(orderedKeptIDs)
    }

    public func quickCleanAllGroups() async {
        guard !similarGroups.isEmpty, !isPerformingAction else { return }

        var idsToDelete: [String] = []
        var bytesToFree: Int64 = 0
        var keptTotal = 0

        for group in similarGroups {
            let bestID = group.recommendedKeepID
            for item in group.items {
                if item.id == bestID {
                    keptTotal += 1
                } else {
                    idsToDelete.append(item.id)
                    bytesToFree += max(0, item.estimatedFileSize)
                }
            }
        }

        guard !idsToDelete.isEmpty else { return }

        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            try await photoLibrary.deleteAssets(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            resolvedGroupsCount += similarGroups.count
            similarGroups.removeAll()
            keptSelectionByGroup.removeAll()
            similarLastClickedByGroup.removeAll()
            currentGroupIndex = 0
            highlightedPhotoIndex = 0
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast("Dọn nhanh xong: giữ \(keptTotal) ảnh đẹp nhất · xóa \(deletedSet.count) ảnh (\(Formatters.fileSize(bytesToFree))).")
        } catch {
            handleError(error, context: "Không thể dọn nhanh tất cả nhóm")
        }
    }

    private func markGroupResolved(groupID: UUID) {
        if let idx = similarGroups.firstIndex(where: { $0.id == groupID }) {
            similarGroups.remove(at: idx)
            resolvedGroupsCount += 1
            keptSelectionByGroup.removeValue(forKey: groupID)
            similarLastClickedByGroup.removeValue(forKey: groupID)
            currentGroupIndex = similarGroups.isEmpty ? 0 : min(currentGroupIndex, similarGroups.count - 1)
            highlightedPhotoIndex = 0
        }
    }

    // MARK: - Reverse Visual Search Actions

    private var visualSearchMaxDistance: Float {
        Float(max(0.05, (1.0 - min(max(visualSearchThreshold, 0.50), 0.95)) * 1.4))
    }

    public func searchSimilar(toAssetID assetID: String) async {
        selectedTab = .visualSearch
        visualSearchQueryAssetID = assetID
        visualSearchQueryImage = await thumbnail(for: assetID, targetSize: CGSize(width: 480, height: 480))
        selectedVisualSearchIDs.removeAll()
        await runVisualSearch()
    }

    public func searchSimilar(toImageFileURL url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let image = NSImage(contentsOf: url) else {
            showToast("Không đọc được file ảnh đã chọn.", isError: true)
            return
        }
        await searchSimilar(toNSImage: image)
    }

    public func searchSimilar(toNSImage image: NSImage) async {
        selectedTab = .visualSearch
        visualSearchQueryAssetID = nil
        visualSearchQueryImage = image
        selectedVisualSearchIDs.removeAll()
        await runVisualSearch()
    }

    public func rerunVisualSearchWithCurrentThreshold() async {
        guard visualSearchQueryAssetID != nil || visualSearchQueryImage != nil else { return }
        await runVisualSearch()
    }

    private func runVisualSearch() async {
        visualSearchTask?.cancel()

        let candidates: [PhotoItem]
        if allPhotos.isEmpty {
            candidates = await photoLibrary.fetchAssets(scope: selectedScope.toScanScope())
            if allPhotos.isEmpty && !candidates.isEmpty {
                allPhotos = candidates
                rebuildFilteredLibraryPhotos()
            }
        } else {
            candidates = allPhotos
        }

        let maxDist = visualSearchMaxDistance
        let queryAssetID = visualSearchQueryAssetID
        let queryCGImage = visualSearchQueryImage?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let library = photoLibrary
        let visionAnalyzer = analyzer

        isSearchingVisual = true
        let task = Task<[VisualSearchMatch], Never> {
            if let assetID = queryAssetID {
                return await visionAnalyzer.findSimilarPhotos(
                    toAssetID: assetID,
                    candidates: candidates,
                    imageLoader: { id, size in
                        await library.loadCGImage(assetID: id, targetSize: size)
                    },
                    maxDistance: maxDist,
                    maxResults: 200
                )
            } else if let cgImage = queryCGImage {
                return await visionAnalyzer.findSimilarPhotos(
                    to: cgImage,
                    candidates: candidates,
                    maxDistance: maxDist,
                    maxResults: 200
                )
            }
            return []
        }
        visualSearchTask = task
        let matches = await task.value
        guard !Task.isCancelled else { return }

        visualSearchMatches = matches
        selectedVisualSearchIDs.formIntersection(Set(matches.map(\.id)))
        isSearchingVisual = false
    }

    public func toggleVisualSearchSelection(_ id: String) {
        if selectedVisualSearchIDs.contains(id) {
            selectedVisualSearchIDs.remove(id)
        } else {
            selectedVisualSearchIDs.insert(id)
        }
    }

    public func selectAllVisualSearchMatches() {
        for match in visualSearchMatches {
            selectedVisualSearchIDs.insert(match.id)
        }
    }

    public func clearVisualSearchSelection() {
        selectedVisualSearchIDs.removeAll()
    }

    public func deleteSelectedVisualSearch() async {
        let idsToDelete = Array(selectedVisualSearchIDs)
        guard !idsToDelete.isEmpty, !isPerformingAction else { return }

        let bytesToFree = visualSearchMatches
            .filter { selectedVisualSearchIDs.contains($0.id) }
            .reduce(Int64(0)) { $0 + max(0, exactFileSize(for: $1.photo)) }

        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            try await photoLibrary.deleteAssets(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast("Đã chuyển \(deletedSet.count) ảnh vào Đã xóa gần đây (\(Formatters.fileSize(bytesToFree))).")
        } catch {
            handleError(error, context: "Không thể xóa ảnh đã chọn")
        }
    }

    public func addSelectedVisualSearchToCurated() async {
        addPhotosToStoryPick(Array(selectedVisualSearchIDs))
    }

    // MARK: - Compression Actions

    public func loadCompressionCandidatesIfNeeded() async {
        guard isAuthorized else { return }
        if allPhotos.isEmpty {
            let fetched = await photoLibrary.fetchAssets(scope: selectedScope.toScanScope())
            allPhotos = fetched
            rebuildFilteredLibraryPhotos()
        }

        if compressionCandidates.isEmpty {
            compressionCandidates = allPhotos.filter { item in
                item.isVideo || item.estimatedFileSize >= 1_500_000 || (item.pixelWidth * item.pixelHeight >= 4_000_000)
            }
        }

        guard !didLoadExactCompressionSizes, !isLoadingCompressionSizes else { return }
        let idsToMeasure = Array(
            compressionCandidates
                .sorted { $0.estimatedFileSize > $1.estimatedFileSize }
                .prefix(250)
                .map(\.id)
        )
        guard !idsToMeasure.isEmpty else { return }

        isLoadingCompressionSizes = true
        let sizes = await photoLibrary.fetchExactFileSizes(ids: idsToMeasure)
        for (id, bytes) in sizes where bytes > 0 {
            exactFileSizesByID[id] = bytes
        }
        didLoadExactCompressionSizes = true
        isLoadingCompressionSizes = false
        if librarySort == .largest {
            rebuildFilteredLibraryPhotos()
        }
    }

    public func toggleCompressionSelection(_ id: String) {
        if selectedCompressionIDs.contains(id) {
            selectedCompressionIDs.remove(id)
        } else {
            selectedCompressionIDs.insert(id)
        }
    }

    public func selectTopHeaviestCompressionCandidates(_ count: Int = 20) {
        let eligible = filteredCompressionCandidates.filter { item in
            !(skipLivePhotosInCompression && item.isLivePhoto)
        }
        selectedCompressionIDs = Set(eligible.prefix(count).map(\.id))
    }

    public func clearCompressionSelection() {
        selectedCompressionIDs.removeAll()
    }

    public func previewCompression(for assetID: String) async {
        isLoadingCompressionPreview = true
        defer { isLoadingCompressionPreview = false }

        async let previewResult = compressor.previewCompression(assetID: assetID, preset: compressionPreset)
        async let origImg = fullImage(for: assetID, maxDimension: 1200)
        let (result, img) = await (previewResult, origImg)
        compressionPreview = result
        compressionPreviewOriginalImage = img
    }

    public func clearCompressionPreview() {
        compressionPreview = nil
        compressionPreviewOriginalImage = nil
    }

    public func startCompression() {
        let ids = Array(selectedCompressionIDs)
        guard !ids.isEmpty, !isCompressing, !isPerformingAction else { return }

        isCompressing = true
        compressionProgress = CompressionBatchProgress(
            completed: 0,
            total: ids.count,
            currentAssetID: ids.first ?? "",
            phase: "Đang chuẩn bị nén \(ids.count) tệp..."
        )

        let preset = compressionPreset
        let skipLive = skipLivePhotosInCompression
        let mediaCompressor = compressor
        let cache = cacheStore

        compressionTask = Task { [weak self] in
            guard let self else { return }

            let result = await mediaCompressor.compressAndReplaceInPhotos(
                assetIDs: ids,
                preset: preset,
                skipLivePhotos: skipLive,
                minSavingsRatio: 0.15,
                progress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.isCompressing else { return }
                        self.compressionProgress = progress
                    }
                }
            )

            if !result.replacedOriginalIDs.isEmpty {
                await cache.deleteEntries(for: result.replacedOriginalIDs)
            }

            await MainActor.run {
                self.isCompressing = false
                self.compressionProgress = nil
                self.lastCompressionResult = result

                if !result.replacedOriginalIDs.isEmpty {
                    let replacedSet = Set(result.replacedOriginalIDs)
                    self.removeDeletedAssetIDsLocally(replacedSet)
                    self.freedBytesThisSession += result.savedBytes
                }
                self.selectedCompressionIDs.subtract(result.replacedOriginalIDs)

                var parts: [String] = ["Đã nén \(result.compressedCount) tệp"]
                if result.savedBytes > 0 {
                    parts.append("giảm \(Formatters.fileSize(result.savedBytes))")
                }
                if result.skippedLivePhotos > 0 {
                    parts.append("bỏ qua \(result.skippedLivePhotos) Live Photo")
                }
                if result.skippedMinimalSavings > 0 {
                    parts.append("bỏ qua \(result.skippedMinimalSavings) đã tối ưu")
                }
                if result.failedCount > 0 {
                    parts.append("\(result.failedCount) lỗi")
                }
                self.showToast(parts.joined(separator: " · "))
            }
            await self.refreshCacheStats()
        }
    }

    public func cancelCompression() {
        compressionTask?.cancel()
        compressionTask = nil
        if isCompressing {
            isCompressing = false
            compressionProgress = nil
            showToast("Đã dừng quá trình nén.")
        }
    }

    // MARK: - Story Picker & Journey Video Maker Actions

    public func toggleStoryPersonSelection(_ clusterID: String) {
        if storySelectedPersonIDs.contains(clusterID) {
            storySelectedPersonIDs.remove(clusterID)
        } else {
            storySelectedPersonIDs.insert(clusterID)
        }
    }

    public func runStoryAutoPick() {
        guard !allPhotos.isEmpty else {
            showToast("Hãy quét thư viện trước để tự chọn ảnh đẹp.")
            return
        }

        let options = StoryAutoPickOptions(
            targetCount: storyTargetCount,
            selectedPersonIDs: storySelectedPersonIDs,
            peopleMatchMode: storyPeopleMatchMode,
            selectedCategories: [],
            dateRange: nil,
            excludeClosedEyes: storyExcludeClosedEyes,
            excludeJunkIDs: Set(junkItems.map(\.id))
        )

        let picked = VisionAnalyzerService.autoPickStoryPhotos(
            from: allPhotos,
            personClusters: effectivePersonClusters,
            options: options
        )

        if picked.isEmpty {
            if !storySelectedPersonIDs.isEmpty && storyPeopleMatchMode == .allSelected {
                showToast("Không tìm thấy ảnh chụp chung tất cả người đã chọn. Thử chuyển sang chế độ Bất kỳ người nào.")
            } else {
                showToast("Không tìm thấy ảnh phù hợp trong phạm vi đã quét.")
            }
            return
        }

        setStoryPickedPhotos(picked)
        showToast("Đã tự chọn \(picked.count) ảnh đẹp nhất trải đều theo dòng thời gian.")
    }

    private func setStoryPickedPhotos(_ photos: [PhotoItem]) {
        var uniqueByID: [String: PhotoItem] = [:]
        for item in photos where !item.isVideo {
            uniqueByID[item.id] = item
        }
        let sorted = uniqueByID.values.sorted {
            ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast)
        }
        storyPickedPhotos = sorted
        storyPickedIDs = Set(sorted.map(\.id))
    }

    private func resolvePhotoItem(byID id: String) -> PhotoItem? {
        if let found = allPhotos.first(where: { $0.id == id }) { return found }
        for group in similarGroups {
            if let found = group.items.first(where: { $0.id == id }) { return found }
        }
        if let found = junkItems.first(where: { $0.id == id })?.photo { return found }
        if let found = visualSearchMatches.first(where: { $0.id == id })?.photo { return found }
        if let found = activePersonMatches.first(where: { $0.id == id })?.photo { return found }
        return nil
    }

    public func toggleStoryPick(photoID: String) {
        if storyPickedIDs.contains(photoID) {
            removeFromStoryPick(photoID: photoID)
            showToast("Đã bỏ ảnh khỏi danh sách Chọn ảnh & Video.")
        } else {
            addPhotosToStoryPick([photoID])
        }
    }

    public func addPhotosToStoryPick(_ ids: [String]) {
        let itemsToAdd = ids.compactMap { resolvePhotoItem(byID: $0) }.filter { !$0.isVideo }
        guard !itemsToAdd.isEmpty else {
            showToast("Chỉ hỗ trợ thêm ảnh vào danh sách Chọn ảnh & Video.")
            return
        }
        let existingCount = storyPickedIDs.count
        var combined = storyPickedPhotos
        combined.append(contentsOf: itemsToAdd)
        setStoryPickedPhotos(combined)
        let addedCount = max(0, storyPickedIDs.count - existingCount)
        if addedCount > 0 {
            showToast("Đã thêm \(addedCount) ảnh vào danh sách Chọn ảnh & Video.")
        } else {
            showToast("Các ảnh này đã có trong danh sách Chọn ảnh & Video.")
        }
    }

    public func removeFromStoryPick(photoID: String) {
        storyPickedIDs.remove(photoID)
        storyPickedPhotos.removeAll { $0.id == photoID }
    }

    public func clearStoryPick() {
        storyPickedIDs.removeAll()
        storyPickedPhotos.removeAll()
        showToast("Đã xóa danh sách ảnh đã chọn.")
    }

    public func syncStoryPickToPhotosAlbum() async {
        let ids = storyPickedPhotos.map(\.id)
        guard !ids.isEmpty, !isSyncingStoryAlbum, !isPerformingAction else { return }

        let targetAlbum = effectivePickedAlbumName
        persistScanPreferences()

        isSyncingStoryAlbum = true
        defer { isSyncingStoryAlbum = false }

        do {
            try await photoLibrary.addAssetsToAlbum(ids: ids, albumTitle: targetAlbum)
            albums = await photoLibrary.fetchAlbums()
            showToast("Đã lưu \(ids.count) ảnh vào album \"\(targetAlbum)\" trong Apple Photos.")
        } catch {
            handleError(error, context: "Không thể lưu vào album \"\(targetAlbum)\"")
        }
    }

    public func defaultExportDirectoryURL() -> URL {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return desktop.appendingPathComponent("MacPhotosClean-Exports", isDirectory: true)
    }

    public func exportNumberedStoryPhotos(to directory: URL) async {
        let photos = storyPickedPhotos
        guard !photos.isEmpty, !isExportingNumberedPhotos else { return }

        isExportingNumberedPhotos = true
        defer { isExportingNumberedPhotos = false }

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let exportedURLs = try await photoLibrary.exportNumberedPhotos(photos: photos, to: directory)
            lastExportResult = ExportSummary(exportedCount: exportedURLs.count, directoryURL: directory)
            NSWorkspace.shared.open(directory)
            showToast("Đã xuất \(exportedURLs.count) ảnh đánh số vào thư mục \(directory.lastPathComponent).")
        } catch {
            handleError(error, context: "Không thể xuất thư mục ảnh")
        }
    }

    public func startJourneyVideoExport(to outputURL: URL) {
        let photos = storyPickedPhotos
        guard !photos.isEmpty, !isExportingVideo else { return }

        cancelJourneyVideoExport()
        isExportingVideo = true
        videoExportProgress = VideoExportProgress(
            completedFrames: 0,
            totalFrames: max(1, photos.count),
            phase: "Đang chuẩn bị tạo video 1080p..."
        )

        let titleTrimmed = storyVideoTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitleTrimmed = storyVideoSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)

        let options = VideoExportOptions(
            outputURL: outputURL,
            secondsPerPhoto: storyVideoSecondsPerPhoto,
            transitionDuration: min(0.6, storyVideoSecondsPerPhoto * 0.35),
            width: 1920,
            height: 1080,
            fps: 30,
            enableKenBurns: storyVideoEnableKenBurns,
            showDateOverlay: storyVideoShowDate,
            titleText: titleTrimmed.isEmpty ? nil : titleTrimmed,
            subtitleText: subtitleTrimmed.isEmpty ? nil : subtitleTrimmed,
            backgroundAudioURL: storyVideoMusicURL
        )

        let exporter = videoExporter
        let library = photoLibrary

        videoExportTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await exporter.exportVideo(
                    photos: photos,
                    options: options,
                    imageLoader: { assetID, size in
                        await library.loadCGImage(assetID: assetID, targetSize: size)
                    },
                    progress: { [weak self] progress in
                        Task { @MainActor [weak self] in
                            guard let self, self.isExportingVideo else { return }
                            self.videoExportProgress = progress
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self.isExportingVideo = false
                    self.videoExportProgress = nil
                    self.lastExportedVideoResult = result
                    NSWorkspace.shared.activateFileViewerSelecting([result.outputURL])
                    self.showToast(
                        "Đã tạo video 1080p (\(result.photoCount) ảnh · \(Formatters.fileSize(result.fileSizeBytes)))."
                    )
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isExportingVideo = false
                    self.videoExportProgress = nil
                    self.showToast("Đã dừng xuất video.")
                }
            } catch {
                await MainActor.run {
                    self.isExportingVideo = false
                    self.videoExportProgress = nil
                    self.handleError(error, context: "Không thể xuất video hành trình")
                }
            }
        }
    }

    public func cancelJourneyVideoExport() {
        videoExportTask?.cancel()
        videoExportTask = nil
        if isExportingVideo {
            isExportingVideo = false
            videoExportProgress = nil
            showToast("Đã dừng xuất video.")
        }
    }

    // MARK: - Story Pick Convenience Aliases (used across tabs)

    public func isInCurated(_ photoID: String) -> Bool {
        storyPickedIDs.contains(photoID)
    }

    public func areAllKeptInCurated(for group: SimilarGroup) -> Bool {
        let kept = keptIDs(for: group)
        guard !kept.isEmpty else { return false }
        return kept.isSubset(of: storyPickedIDs)
    }

    public func toggleCurated(photoID: String) async {
        toggleStoryPick(photoID: photoID)
    }

    public func toggleCuratedForCurrentGroupKept() async {
        guard let group = currentGroup else { return }
        await toggleCuratedForKept(in: group)
    }

    public func toggleCuratedForKept(in group: SimilarGroup) async {
        let kept = Array(keptIDs(for: group))
        guard !kept.isEmpty else {
            showToast("Chưa có ảnh nào được chọn giữ trong nhóm này.")
            return
        }
        let allAlreadyIn = Set(kept).isSubset(of: storyPickedIDs)
        if allAlreadyIn {
            for id in kept { removeFromStoryPick(photoID: id) }
            showToast("Đã bỏ \(kept.count) ảnh khỏi danh sách Chọn ảnh & Video.")
        } else {
            addPhotosToStoryPick(kept)
        }
    }

    // MARK: - Internal State Synchronization

    private func removeDeletedAssetIDsLocally(_ deletedSet: Set<String>) {
        allPhotos.removeAll { deletedSet.contains($0.id) }
        selectedLibraryIDs.subtract(deletedSet)
        if let last = libraryLastClickedID, deletedSet.contains(last) {
            libraryLastClickedID = nil
        }

        for id in deletedSet {
            cachedFaceCropsByAsset.removeValue(forKey: id)
        }
        allFaceCandidates.removeAll { deletedSet.contains($0.seed.assetID) }
        activePersonMatches.removeAll { deletedSet.contains($0.id) }
        activePersonIncludedIDs.subtract(deletedSet)
        activePersonSeeds.removeAll { deletedSet.contains($0.assetID) }

        personClusters = personClusters.compactMap { cluster in
            let remaining = cluster.assetIDs.filter { !deletedSet.contains($0) }
            guard !remaining.isEmpty else { return nil }
            return PersonCluster(
                id: cluster.id,
                displayName: cluster.displayName,
                representativeAssetID: remaining.contains(cluster.representativeAssetID) ? cluster.representativeAssetID : remaining[0],
                representativeFaceBox: cluster.representativeFaceBox,
                assetIDs: remaining
            )
        }

        visualSearchMatches.removeAll { deletedSet.contains($0.id) }
        selectedVisualSearchIDs.subtract(deletedSet)

        compressionCandidates.removeAll { deletedSet.contains($0.id) }
        selectedCompressionIDs.subtract(deletedSet)
        if let preview = compressionPreview, deletedSet.contains(preview.assetID) {
            clearCompressionPreview()
        }

        junkItems.removeAll { deletedSet.contains($0.id) }
        selectedJunkIDs.subtract(deletedSet)
        if let focused = focusedJunkID, deletedSet.contains(focused) {
            focusedJunkID = filteredJunkItems.first?.id
        }

        storyPickedIDs.subtract(deletedSet)
        storyPickedPhotos.removeAll { deletedSet.contains($0.id) }

        var updatedGroups: [SimilarGroup] = []
        for var group in similarGroups {
            group.items.removeAll { deletedSet.contains($0.id) }
            guard group.items.count >= 2 else {
                keptSelectionByGroup.removeValue(forKey: group.id)
                similarLastClickedByGroup.removeValue(forKey: group.id)
                continue
            }
            if deletedSet.contains(group.recommendedKeepID), let first = group.items.first {
                group.recommendedKeepID = first.id
            }
            if var kept = keptSelectionByGroup[group.id] {
                kept.subtract(deletedSet)
                if kept.isEmpty {
                    kept.insert(group.recommendedKeepID)
                }
                keptSelectionByGroup[group.id] = kept
            }
            updatedGroups.append(group)
        }
        similarGroups = updatedGroups
        currentGroupIndex = similarGroups.isEmpty ? 0 : min(currentGroupIndex, similarGroups.count - 1)
        highlightedPhotoIndex = 0

        rebuildFilteredLibraryPhotos()
        rebuildUnmatchedPhotosWithFaces()
    }

    public func showToast(_ text: String, isError: Bool = false) {
        toastDismissTask?.cancel()
        toastMessage = ToastMessage(text: text, isError: isError)
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                self?.toastMessage = nil
            }
        }
    }

    private func handleError(_ error: Error, context: String) {
        let nsError = error as NSError
        if nsError.domain == "PHPhotosErrorDomain" && nsError.code == 3072 {
            showToast("Đã hủy thao tác trong Apple Photos.")
            return
        }
        let message = "\(context): \(error.localizedDescription)"
        errorAlertMessage = message
        showToast(message, isError: true)
    }
}
