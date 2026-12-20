import Foundation
@preconcurrency import AppKit
import ImageIO
import Observation
import MacPhotosCore

public enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case library
    case people
    case visualSearch
    case storage
    case junk
    case similar
    case compression
    case storyPicker

    public var id: String { rawValue }

    public var title: String {
        title(lang: .vi)
    }

    public func title(lang: AppLanguage) -> String {
        switch self {
        case .library: return L("Thư viện", "Library", lang: lang)
        case .people: return L("Chọn People", "People", lang: lang)
        case .visualSearch: return L("Tìm ảnh tương tự", "Visual Search", lang: lang)
        case .storage: return L("Dung lượng", "Storage", lang: lang)
        case .junk: return L("Dọn rác", "Junk Cleaner", lang: lang)
        case .similar: return L("Ảnh tương tự", "Similar Photos", lang: lang)
        case .compression: return L("Nén & Tiết kiệm", "Compression", lang: lang)
        case .storyPicker: return L("Chọn ảnh & Video", "Story & Video", lang: lang)
        }
    }

    public var systemImage: String {
        switch self {
        case .library: return "photo.on.rectangle"
        case .people: return "person.2.crop.square.stack"
        case .visualSearch: return "magnifyingglass"
        case .storage: return "internaldrive"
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

    public func title(lang: AppLanguage) -> String {
        switch self {
        case .all: return L("Tất cả", "All", lang: lang)
        case .category: return L("Chủ đề", "Categories", lang: lang)
        case .people: return L("Người", "People", lang: lang)
        }
    }
}

public enum LibrarySort: String, CaseIterable, Identifiable, Sendable {
    case newest = "Mới nhất"
    case oldest = "Cũ nhất"
    case largest = "Nặng nhất"

    public var id: String { rawValue }

    public func title(lang: AppLanguage) -> String {
        switch self {
        case .newest: return L("Mới nhất", "Newest", lang: lang)
        case .oldest: return L("Cũ nhất", "Oldest", lang: lang)
        case .largest: return L("Nặng nhất", "Largest", lang: lang)
        }
    }
}

public enum CompressionFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Tất cả"
    case videos = "Video nặng"
    case photos = "Ảnh nặng"
    case livePhotos = "Live Photos"

    public var id: String { rawValue }

    public func title(lang: AppLanguage) -> String {
        switch self {
        case .all: return L("Tất cả", "All", lang: lang)
        case .videos: return L("Video nặng", "Large Videos", lang: lang)
        case .photos: return L("Ảnh nặng", "Large Photos", lang: lang)
        case .livePhotos: return "Live Photos"
        }
    }
}

public enum ScopeOption: Hashable, Identifiable, Sendable {
    case last30Days
    case last90Days
    case lastYear
    case allPhotos
    case album(id: String, title: String)
    case folder(URL)

    public var id: String {
        switch self {
        case .last30Days: return "days_30"
        case .last90Days: return "days_90"
        case .lastYear: return "days_365"
        case .allPhotos: return "all"
        case .album(let id, _): return "album_\(id)"
        case .folder(let url): return "folder_\(url.standardizedFileURL.path)"
        }
    }

    public var label: String {
        label(lang: .vi)
    }

    public func label(lang: AppLanguage) -> String {
        switch self {
        case .last30Days: return L("30 ngày gần đây", "Last 30 Days", lang: lang)
        case .last90Days: return L("90 ngày gần đây", "Last 90 Days", lang: lang)
        case .lastYear: return L("1 năm gần đây", "Last 1 Year", lang: lang)
        case .allPhotos: return L("Tất cả ảnh", "All Photos", lang: lang)
        case .album(_, let title): return "Album: \(title)"
        case .folder(let url): return L("Thư mục: \(url.lastPathComponent)", "Folder: \(url.lastPathComponent)", lang: lang)
        }
    }

    public func toScanScope() -> ScanScope {
        switch self {
        case .last30Days: return .lastDays(30)
        case .last90Days: return .lastDays(90)
        case .lastYear: return .lastDays(365)
        case .allPhotos: return .allPhotos
        case .album(let id, let title): return .album(id: id, title: title)
        case .folder(let url): return .folder(url)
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
        case .tight: return 0.22
        case .medium: return 0.34
        case .wide: return 0.46
        }
    }

    public var label: String {
        switch self {
        case .tight: return "Chặt (trùng y hệt)"
        case .medium: return "Vừa (chụp liên tiếp)"
        case .wide: return "Rộng (cùng góc chụp)"
        }
    }

    public var shortLabel: String {
        shortLabel(lang: .vi)
    }

    public func shortLabel(lang: AppLanguage) -> String {
        switch self {
        case .tight: return L("Chặt", "Tight", lang: lang)
        case .medium: return L("Vừa", "Medium", lang: lang)
        case .wide: return L("Rộng", "Wide", lang: lang)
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
        title(lang: .vi)
    }

    public func title(lang: AppLanguage) -> String {
        switch self {
        case .all: return L("Tất cả", "All", lang: lang)
        case .category(let cat):
            switch cat {
            case .screenshot: return L("Ảnh chụp màn hình", "Screenshots", lang: lang)
            case .blurryOrLowQuality: return L("Ảnh mờ / điểm thấp", "Blurry / Low Quality", lang: lang)
            case .largeVideo: return L("Video nặng", "Large Videos", lang: lang)
            }
        }
    }

    public static var allOptions: [JunkFilter] {
        [.all, .category(.screenshot), .category(.blurryOrLowQuality), .category(.largeVideo)]
    }
}

public enum JunkPeopleFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Tất cả"
    case nonPeopleOnly = "Không có người"
    case peopleOnly = "Có khuôn mặt"

    public var id: String { rawValue }

    public func title(lang: AppLanguage) -> String {
        switch self {
        case .all: return L("Tất cả", "All", lang: lang)
        case .nonPeopleOnly: return L("Không có người", "No People", lang: lang)
        case .peopleOnly: return L("Có khuôn mặt", "With Faces", lang: lang)
        }
    }
}

public enum SimilarViewMode: String, CaseIterable, Identifiable, Sendable {
    case allGroups = "Toàn bộ nhóm"
    case focus = "Từng nhóm"

    public var id: String { rawValue }

    public func title(lang: AppLanguage) -> String {
        switch self {
        case .allGroups: return L("Toàn bộ nhóm", "All Groups", lang: lang)
        case .focus: return L("Từng nhóm", "Focus Mode", lang: lang)
        }
    }
}

public enum SimilarGroupFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Tất cả"
    case withFaces = "Có khuôn mặt"
    case withClosedEyes = "Có ảnh nhắm mắt"

    public var id: String { rawValue }

    public func title(lang: AppLanguage) -> String {
        switch self {
        case .all: return L("Tất cả", "All", lang: lang)
        case .withFaces: return L("Có khuôn mặt", "With Faces", lang: lang)
        case .withClosedEyes: return L("Có ảnh nhắm mắt", "Closed Eyes", lang: lang)
        }
    }
}

public enum StoryOrderMode: String, CaseIterable, Identifiable, Sendable {
    case oldestFirst = "Cũ → Mới"
    case newestFirst = "Mới → Cũ"
    case bestFirst = "Đẹp nhất"
    case shuffled = "Xáo trộn"

    public var id: String { rawValue }

    public func title(lang: AppLanguage) -> String {
        switch self {
        case .oldestFirst: return L("Cũ → Mới", "Oldest → Newest", lang: lang)
        case .newestFirst: return L("Mới → Cũ", "Newest → Oldest", lang: lang)
        case .bestFirst: return L("Đẹp nhất", "Best Quality", lang: lang)
        case .shuffled: return L("Xáo trộn", "Shuffled", lang: lang)
        }
    }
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
    private static let byteCountStyle = ByteCountFormatStyle(style: .file)

    private static let dateTimeStyle = Date.FormatStyle.dateTime
        .day(.twoDigits)
        .month(.twoDigits)
        .year()
        .hour(.twoDigits(amPM: .omitted))
        .minute(.twoDigits)

    private static let dateOnlyStyle = Date.FormatStyle.dateTime
        .day(.twoDigits)
        .month(.twoDigits)
        .year()

    private static let timeOnlyStyle = Date.FormatStyle.dateTime
        .hour(.twoDigits(amPM: .omitted))
        .minute(.twoDigits)
        .second(.twoDigits)

    public static func fileSize(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "—" }
        return bytes.formatted(byteCountStyle)
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    public static func dateTime(_ date: Date?) -> String {
        guard let date else { return "Không rõ ngày" }
        return date.formatted(dateTimeStyle)
    }

    public static func dateOnly(_ date: Date?) -> String {
        guard let date else { return "Không rõ ngày" }
        return date.formatted(dateOnlyStyle)
    }

    public static func timeOnly(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(timeOnlyStyle)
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
        static let appLanguage = "macphotosclean.appLanguage"
        static let autoMarkRule = "macphotosclean.autoMarkRule"
        static let mergeMetadataOnDelete = "macphotosclean.mergeMetadataOnDelete"
        static let hasSeenUserGuide = "macphotosclean.hasSeenUserGuide"
    }

    public static let reviewAlbumTitle = "MacPhotosClean - Review"

    private struct InFlightImageEntry {
        let id = UUID()
        let task: Task<NSImage?, Never>
        var waiters: Int
    }

    @MainActor
    private final class WaiterReleaseToken {
        private var released = false
        private let onRelease: @MainActor () -> Void

        init(onRelease: @escaping @MainActor () -> Void) {
            self.onRelease = onRelease
        }

        func release() {
            guard !released else { return }
            released = true
            onRelease()
        }
    }

    @ObservationIgnored private let photoLibrary: PhotoLibraryProviding
    @ObservationIgnored private let folderScanner: FolderScannerService
    @ObservationIgnored private let cacheStore: any AnalysisCaching
    @ObservationIgnored private let analyzer: VisionAnalyzing
    @ObservationIgnored private let compressor: any MediaCompressing
    @ObservationIgnored private let videoExporter: any JourneyVideoExporting
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let thumbnailCache: NSCache<NSString, NSImage>
    @ObservationIgnored private var inFlightThumbnails: [String: InFlightImageEntry] = [:]
    @ObservationIgnored private var folderURLByID: [String: URL] = [:]
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var visualSearchTask: Task<[VisualSearchMatch], Never>?
    @ObservationIgnored private var visualDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var peopleMatchTask: Task<[VisualSearchMatch], Never>?
    @ObservationIgnored private var peopleDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var compressionTask: Task<Void, Never>?
    @ObservationIgnored private var compressionPreviewTask: Task<Void, Never>?
    @ObservationIgnored private var videoExportTask: Task<Void, Never>?
    @ObservationIgnored private var libraryObserverTask: Task<Void, Never>?
    @ObservationIgnored private var liveSyncDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var suppressLiveSyncUntil: Date = .distantPast
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    @ObservationIgnored private var scanGeneration: UInt64 = 0
    @ObservationIgnored private var videoExportGeneration: UInt64 = 0
    @ObservationIgnored private var peopleMatchGeneration: UInt64 = 0
    @ObservationIgnored private var visualSearchGeneration: UInt64 = 0
    @ObservationIgnored private var compressionPreviewGeneration: UInt64 = 0
    @ObservationIgnored private var didBootstrapThisSession = false
    @ObservationIgnored private var didAutoShowGuideThisSession = false
    @ObservationIgnored private var isAdjustingScopeInternally = false
    @ObservationIgnored private var isLoadingPreferences = false
    @ObservationIgnored private var similarLastClickedByGroup: [UUID: String] = [:]
    @ObservationIgnored private var didLoadExactCompressionSizes = false
    @ObservationIgnored private var cachedFaceCropsByAsset: [String: [FaceCropRecord]] = [:]
    @ObservationIgnored private var sampleTourPayload: SampleTourPayload?
    @ObservationIgnored private var savedEmptyAlbumsBeforeTour: [AlbumInfo] = []

    // MARK: - Auth & Configuration
    public var authStatus: PhotoAuthStatus = .notDetermined
    public var appLanguage: AppLanguage = .vi {
        didSet {
            if !isLoadingPreferences {
                defaults.set(appLanguage.rawValue, forKey: PrefKey.appLanguage)
            }
        }
    }
    public var albums: [AlbumInfo] = []
    public var emptyAlbums: [AlbumInfo] = []
    public var externalFolderURL: URL?
    public var selectedScope: ScopeOption = .last30Days
    public var similarityPreset: SimilarityPreset = .medium
    public var includeCrossDayDuplicates: Bool = false
    public var selectedTab: AppTab = .library

    // MARK: - Storage Insights & Interactive Live Walkthrough
    public static let walkthroughTotalSteps: Int = 9
    public var storageBreakdown: StorageBreakdown?
    public var isWalkthroughActive: Bool = false
    public var walkthroughStepIndex: Int = 0
    public var hasSeenUserGuide: Bool = false
    public var isShowingSampleTourData: Bool = false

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
    public var cachedEffectivePersonClusters: [PersonCluster] = []
    public var cachedLibraryCountsByCategory: [PhotoCategory: Int] = [:]
    public var cachedFilteredLibraryPhotos: [PhotoItem] = []
    public var selectedLibraryIDs: Set<String> = [] {
        didSet { rebuildSelectedLibraryBytes() }
    }
    public var selectedLibraryBytes: Int64 = 0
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
    public var librarySearchQuery: String = "" {
        didSet { if oldValue != librarySearchQuery { rebuildFilteredLibraryPhotos() } }
    }

    // MARK: - Interactive People Linker ("Chọn People": A -> A+B -> A+B+C + Contrastive Negatives)
    public var savedPeople: [SavedPersonGroup] = []
    public var allFaceCandidates: [FaceCandidateCard] = []
    public var showSoloFaceCandidates: Bool = false
    public var isLoadingFaceCandidates: Bool = false
    public var activePersonGroupID: String?
    public var activePersonName: String = ""
    public var activePersonSeeds: [FaceSeed] = []
    public var activePersonNegativeSeeds: [FaceSeed] = []
    public var activePersonSoloOnly: Bool = false
    public var activePersonHideTinyFaces: Bool = false
    public var activePersonIncludedIDs: Set<String> = []
    public var activePersonExcludedIDs: Set<String> = []
    public var activePersonThreshold: Float = 0.48
    public var activePersonMatches: [VisualSearchMatch] = []
    public var unmatchedPhotosWithFaces: [PhotoItem] = []
    public var isMatchingPeople: Bool = false

    // MARK: - Junk Tab (Cached)
    public var junkItems: [JunkItem] = []
    public var cachedFilteredJunkItems: [JunkItem] = []
    public var cachedJunkCountsByCategory: [JunkCategory: Int] = [:]
    public var cachedNonPeopleJunkCount: Int = 0
    public var cachedSelectedJunkBytes: Int64 = 0
    public var selectedJunkIDs: Set<String> = [] {
        didSet { rebuildSelectedJunkBytes() }
    }
    public var junkFilter: JunkFilter = .all {
        didSet { if oldValue != junkFilter { rebuildJunkCaches() } }
    }
    public var junkPeopleFilter: JunkPeopleFilter = .all {
        didSet { if oldValue != junkPeopleFilter { rebuildJunkCaches() } }
    }
    public var focusedJunkID: String?
    public var junkLastClickedID: String?

    // MARK: - Similar Picker Tab (Cached)
    public var similarGroups: [SimilarGroup] = []
    public var cachedFilteredSimilarGroups: [SimilarGroup] = []
    public var cachedSimilarGroupIndexByID: [UUID: Int] = [:]
    public var cachedSimilarGroupCounts: [SimilarGroupFilter: Int] = [:]
    public var cachedAllGroupsSummary: (keptCount: Int, deleteCount: Int, freedBytes: Int64) = (0, 0, 0)
    public var similarViewMode: SimilarViewMode = .allGroups
    public var similarGroupFilter: SimilarGroupFilter = .all {
        didSet { if oldValue != similarGroupFilter { rebuildFilteredSimilarGroups() } }
    }
    public var autoMarkRule: AutoMarkRule = .bestQuality {
        didSet {
            if !isLoadingPreferences {
                defaults.set(autoMarkRule.rawValue, forKey: PrefKey.autoMarkRule)
                if oldValue != autoMarkRule {
                    reapplyAutoMarkRule()
                }
            }
        }
    }
    public var mergeMetadataOnDelete: Bool = true {
        didSet {
            if !isLoadingPreferences {
                defaults.set(mergeMetadataOnDelete, forKey: PrefKey.mergeMetadataOnDelete)
            }
        }
    }
    public var currentGroupIndex: Int = 0
    public var keptSelectionByGroup: [UUID: Set<String>] = [:] {
        didSet { rebuildAllGroupsSelectionSummary() }
    }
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

    // MARK: - Compression Tab (Cached)
    public var compressionFilter: CompressionFilter = .all {
        didSet {
            if oldValue != compressionFilter {
                rebuildCompressionCaches()
                if !selectedCompressionIDs.isEmpty {
                    let visibleSet = Set(cachedFilteredCompressionCandidates.map(\.id))
                    let pruned = selectedCompressionIDs.intersection(visibleSet)
                    if pruned.count != selectedCompressionIDs.count {
                        selectedCompressionIDs = pruned
                    }
                }
            }
        }
    }
    public var compressionPreset: CompressionPreset = .balanced {
        didSet { if oldValue != compressionPreset { rebuildCompressionSavings() } }
    }
    public var skipLivePhotosInCompression: Bool = true {
        didSet { if oldValue != skipLivePhotosInCompression { rebuildCompressionSavings() } }
    }
    public var compressionCandidates: [PhotoItem] = []
    public var cachedFilteredCompressionCandidates: [PhotoItem] = []
    public var cachedCompressionCounts: [CompressionFilter: Int] = [:]
    public var cachedCompressionSavings: (originalBytes: Int64, estimatedBytes: Int64, savedBytes: Int64) = (0, 0, 0)
    public var exactFileSizesByID: [String: Int64] = [:]
    public var selectedCompressionIDs: Set<String> = [] {
        didSet { rebuildCompressionSavings() }
    }
    public var isLoadingCompressionSizes: Bool = false
    public var isCompressing: Bool = false
    public var compressionProgress: CompressionBatchProgress?
    public var compressionPreview: CompressionPreviewResult?
    public var compressionPreviewOriginalImage: NSImage?
    public var compressionPreviewCompressedImage: NSImage?
    public var isLoadingCompressionPreview: Bool = false
    public var lastCompressionResult: CompressionBatchResult?

    // MARK: - Story Picker & Journey Video Maker Tab
    public var pickedAlbumName: String = "Best Moments"
    public var storyPickedIDs: Set<String> = []
    public var storyPickedPhotos: [PhotoItem] = []
    public var storyOrderMode: StoryOrderMode = .oldestFirst
    public var storySelectedPersonIDs: Set<String> = []
    public var storyPeopleMatchMode: PeopleMatchMode = .allSelected
    public var storyTargetCount: Int = 30
    public var storyExcludeClosedEyes: Bool = true
    public var storyIncludeSameTripPhotos: Bool = true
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
        folderScanner: FolderScannerService = FolderScannerService(),
        cacheStore: any AnalysisCaching = AnalysisCacheStore(),
        analyzer: VisionAnalyzing? = nil,
        compressor: any MediaCompressing = MediaCompressionService(),
        videoExporter: any JourneyVideoExporting = JourneyVideoExportService(),
        defaults: UserDefaults = .standard
    ) {
        self.photoLibrary = photoLibrary
        self.folderScanner = folderScanner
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

    // MARK: - Localization & v8 Helpers

    public func t(_ vi: String, _ en: String) -> String {
        L(vi, en, lang: appLanguage)
    }

    public var isFolderScope: Bool {
        if case .folder = selectedScope { return true }
        return false
    }

    public var isMobileCLIPInstalled: Bool {
        VisionAnalyzerService.isMobileCLIPInstalled
    }

    public var mobileCLIPFolderURL: URL {
        VisionAnalyzerService.optionalMobileCLIPDirectory
    }

    public func openMobileCLIPFolder() {
        let dir = mobileCLIPFolderURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    public func openExternalFolder(_ url: URL) {
        externalFolderURL = url
        selectedScope = .folder(url)
        presentUserGuideOnFirstLaunchIfNeeded()
        startScan()
    }

    public static func walkthroughTarget(for stepIndex: Int) -> CoachmarkTarget {
        switch stepIndex {
        case 0: return .topScanBar
        case 1: return .librarySearch
        case 2: return .peopleFaceGrid
        case 3: return .visualSearchDropzone
        case 4: return .storageBreakdown
        case 5: return .junkNonPeopleBar
        case 6: return .similarControlsBar
        case 7: return .compressionControls
        default: return .storyAutoPickPanel
        }
    }

    public static func walkthroughTab(for stepIndex: Int) -> AppTab {
        switch stepIndex {
        case 0, 1: return .library
        case 2: return .people
        case 3: return .visualSearch
        case 4: return .storage
        case 5: return .junk
        case 6: return .similar
        case 7: return .compression
        default: return .storyPicker
        }
    }

    public var currentWalkthroughTarget: CoachmarkTarget {
        Self.walkthroughTarget(for: walkthroughStepIndex)
    }

    public func openUserGuide() {
        startWalkthrough(fromStep: 0)
    }

    public func startWalkthrough(fromStep: Int = 0) {
        let clamped = min(max(0, fromStep), Self.walkthroughTotalSteps - 1)
        if allPhotos.isEmpty && !isScanning && !isShowingSampleTourData {
            loadSampleTourData()
        }
        walkthroughStepIndex = clamped
        isWalkthroughActive = true
        applyTabForWalkthroughStep(clamped)
    }

    public func nextWalkthroughStep() {
        if walkthroughStepIndex + 1 >= Self.walkthroughTotalSteps {
            skipWalkthrough()
            return
        }
        walkthroughStepIndex += 1
        applyTabForWalkthroughStep(walkthroughStepIndex)
    }

    public func previousWalkthroughStep() {
        guard walkthroughStepIndex > 0 else { return }
        walkthroughStepIndex -= 1
        applyTabForWalkthroughStep(walkthroughStepIndex)
    }

    public func goToWalkthroughStep(_ stepIndex: Int) {
        let clamped = min(max(0, stepIndex), Self.walkthroughTotalSteps - 1)
        walkthroughStepIndex = clamped
        applyTabForWalkthroughStep(clamped)
    }

    public func skipWalkthrough() {
        isWalkthroughActive = false
        hasSeenUserGuide = true
        defaults.set(true, forKey: PrefKey.hasSeenUserGuide)
        clearSampleTourDataIfNeeded()
    }

    private func loadSampleTourData() {
        let payload = SampleTourData.buildPayload(lang: appLanguage)
        sampleTourPayload = payload
        savedEmptyAlbumsBeforeTour = emptyAlbums
        isShowingSampleTourData = true
        hasScannedOnce = true
        totalScannedCount = payload.allPhotos.count
        lastScanDuration = 0.2

        allPhotos = payload.allPhotos
        personClusters = payload.personClusters
        cachedFaceCropsByAsset = payload.faceCropsByAsset
        allFaceCandidates = payload.faceCandidates
        rebuildEffectivePersonClusters()
        rebuildLibraryCategoryCounts()
        rebuildFilteredLibraryPhotos()
        rebuildUnmatchedPhotosWithFaces()

        junkItems = payload.junkItems
        selectedJunkIDs = []
        focusedJunkID = payload.junkItems.first?.id
        emptyAlbums = payload.emptyAlbums
        rebuildJunkCaches()

        similarGroups = payload.similarGroups
        similarGroupFilter = .all
        currentGroupIndex = 0
        highlightedPhotoIndex = 0
        totalGroupsAtScanStart = payload.similarGroups.count
        resolvedGroupsCount = 0
        var keepMap: [UUID: Set<String>] = [:]
        for group in payload.similarGroups {
            keepMap[group.id] = [group.recommendedKeepID]
        }
        keptSelectionByGroup = keepMap
        rebuildSimilarCaches()

        visualSearchQueryAssetID = payload.visualSearchQueryAssetID
        visualSearchQueryImage = payload.visualSearchQueryImage
        visualSearchMatches = payload.visualSearchMatches
        selectedVisualSearchIDs = []

        compressionCandidates = payload.compressionCandidates
        selectedCompressionIDs = []
        didLoadExactCompressionSizes = true
        rebuildCompressionCaches()

        storageBreakdown = payload.storageBreakdown
        setStoryPickedPhotos(payload.storyPickedPhotos, preserveExistingOrderWhenShuffled: false)
    }

    public func clearSampleTourDataIfNeeded() {
        guard isShowingSampleTourData else { return }
        isShowingSampleTourData = false
        sampleTourPayload = nil

        hasScannedOnce = false
        totalScannedCount = 0
        lastScanDuration = nil

        allPhotos = []
        selectedLibraryIDs = []
        libraryLastClickedID = nil
        librarySearchQuery = ""
        personClusters = []
        cachedFaceCropsByAsset.removeAll()
        allFaceCandidates = []
        activePersonGroupID = nil
        activePersonName = ""
        activePersonSeeds = []
        activePersonNegativeSeeds = []
        activePersonMatches = []
        unmatchedPhotosWithFaces = []

        junkItems = []
        selectedJunkIDs = []
        focusedJunkID = nil
        emptyAlbums = savedEmptyAlbumsBeforeTour
        savedEmptyAlbumsBeforeTour = []

        similarGroups = []
        keptSelectionByGroup = [:]
        similarLastClickedByGroup = [:]
        currentGroupIndex = 0
        highlightedPhotoIndex = 0
        totalGroupsAtScanStart = 0
        resolvedGroupsCount = 0

        visualSearchQueryAssetID = nil
        visualSearchQueryImage = nil
        visualSearchMatches = []
        selectedVisualSearchIDs = []

        compressionCandidates = []
        selectedCompressionIDs = []
        didLoadExactCompressionSizes = false
        clearCompressionPreview()

        storageBreakdown = nil
        storyPickedIDs = []
        storyPickedPhotos = []

        rebuildEffectivePersonClusters()
        rebuildLibraryCategoryCounts()
        rebuildFilteredLibraryPhotos()
        rebuildSelectedLibraryBytes()
        rebuildJunkCaches()
        rebuildSimilarCaches()
        rebuildCompressionCaches()
    }

    private func blockIfSampleTourData() -> Bool {
        guard isShowingSampleTourData else { return false }
        showToast(
            t(
                "Đây là ảnh mẫu hướng dẫn — hãy bấm Quét ngay để thao tác trên ảnh thật.",
                "This is sample tour data — click Scan Now to run on your real photos."
            )
        )
        return true
    }

    private func applyTabForWalkthroughStep(_ stepIndex: Int) {
        let targetTab = Self.walkthroughTab(for: stepIndex)
        if selectedTab != targetTab {
            selectedTab = targetTab
        }
        guard !isShowingSampleTourData else { return }
        if targetTab == .people {
            Task { await loadFaceCandidatesIfNeeded(forceReload: false) }
        } else if targetTab == .compression {
            Task { await loadCompressionCandidatesIfNeeded() }
        }
    }

    private func presentUserGuideOnFirstLaunchIfNeeded() {
        guard !didAutoShowGuideThisSession else { return }
        didAutoShowGuideThisSession = true
        if !hasSeenUserGuide {
            startWalkthrough(fromStep: 0)
        }
    }

    public func jumpToStorageCategory(_ categoryID: String) {
        switch categoryID {
        case "videos":
            compressionFilter = .videos
            selectedTab = .compression
            Task { await loadCompressionCandidatesIfNeeded() }
        case "livePhotos":
            compressionFilter = .livePhotos
            selectedTab = .compression
            Task { await loadCompressionCandidatesIfNeeded() }
        case "screenshots":
            junkFilter = .category(.screenshot)
            selectedTab = .junk
        case "duplicates":
            selectedTab = .similar
        case "blurry":
            junkFilter = .category(.blurryOrLowQuality)
            selectedTab = .junk
        case "raw":
            librarySubMode = .all
            librarySort = .largest
            selectedTab = .library
        default:
            selectedTab = .library
        }
    }

    // MARK: - Preference Persistence

    private func loadPersistedPreferences() {
        isLoadingPreferences = true
        defer { isLoadingPreferences = false }

        if let rawLang = defaults.string(forKey: PrefKey.appLanguage),
           let lang = AppLanguage(rawValue: rawLang) {
            appLanguage = lang
        }
        if let rawRule = defaults.string(forKey: PrefKey.autoMarkRule),
           let rule = AutoMarkRule(rawValue: rawRule) {
            autoMarkRule = rule
        }
        if defaults.object(forKey: PrefKey.mergeMetadataOnDelete) != nil {
            mergeMetadataOnDelete = defaults.bool(forKey: PrefKey.mergeMetadataOnDelete)
        }
        hasSeenUserGuide = defaults.bool(forKey: PrefKey.hasSeenUserGuide)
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
        case .folder:
            // Do not overwrite last Photos scope when browsing a transient external folder.
            break
        }
    }

    /// Re-clusters instantly from SQLite cache when user changes similarity sensitivity or cross-day toggle.
    public func handleScanOptionChanged() {
        persistScanPreferences()
        guard !isShowingSampleTourData else { return }
        guard didBootstrapThisSession, hasScannedOnce, !isScanning, (isAuthorized || isFolderScope) else { return }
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

    public var faceEngineLabel: String {
        FaceIdentityService.shared.isModelAvailable
            ? FaceIdentityService.shared.modelDisplayName
            : "Apple Vision Fallback"
    }

    public var displayedFaceCandidates: [FaceCandidateCard] {
        if showSoloFaceCandidates {
            return allFaceCandidates
        }
        let multiPhoto = allFaceCandidates.filter { $0.photoCount >= 2 }
        return multiPhoto.isEmpty ? allFaceCandidates : multiPhoto
    }

    /// Saved custom people appear FIRST (with exact user-linked matches & names), followed by auto-detected micro-clusters.
    public var effectivePersonClusters: [PersonCluster] {
        cachedEffectivePersonClusters
    }

    public func rebuildEffectivePersonClusters() {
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
        cachedEffectivePersonClusters = combined
    }

    // MARK: Library Computed (0ms Cached)

    public var filteredLibraryPhotos: [PhotoItem] {
        cachedFilteredLibraryPhotos
    }

    public func rebuildLibraryCategoryCounts() {
        var counts: [PhotoCategory: Int] = [:]
        for item in allPhotos {
            if item.categories.isEmpty {
                let fallback: PhotoCategory = item.isVideo ? .video : .other
                counts[fallback, default: 0] += 1
            } else {
                for cat in item.categories {
                    counts[cat, default: 0] += 1
                }
            }
        }
        cachedLibraryCountsByCategory = counts
    }

    public func rebuildSelectedLibraryBytes() {
        guard !selectedLibraryIDs.isEmpty else {
            selectedLibraryBytes = 0
            return
        }
        var total: Int64 = 0
        for item in allPhotos where selectedLibraryIDs.contains(item.id) {
            total += max(0, exactFileSize(for: item))
        }
        selectedLibraryBytes = total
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
               let cluster = cachedEffectivePersonClusters.first(where: { $0.id == personID }) {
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

        // Sort BEFORE semantic search so `searchPhotos`'s stable (rank, originalIndex) order
        // keeps top-relevance results first while preserving the chosen sort inside each rank tier.
        switch librarySort {
        case .newest:
            result.sort { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        case .oldest:
            result.sort { ($0.creationDate ?? .distantFuture) < ($1.creationDate ?? .distantFuture) }
        case .largest:
            result.sort { exactFileSize(for: $0) > exactFileSize(for: $1) }
        }

        let trimmedQuery = librarySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            result = VisionAnalyzerService.searchPhotos(
                query: trimmedQuery,
                in: result,
                personClusters: cachedEffectivePersonClusters
            )
        }

        cachedFilteredLibraryPhotos = result

        // Safety guard: never keep hidden/filtered-out items selected for deletion
        if !selectedLibraryIDs.isEmpty {
            let visibleIDs = Set(result.map(\.id))
            let pruned = selectedLibraryIDs.intersection(visibleIDs)
            if pruned.count != selectedLibraryIDs.count {
                selectedLibraryIDs = pruned
            }
            if let last = libraryLastClickedID, !visibleIDs.contains(last) {
                libraryLastClickedID = nil
            }
        }
    }

    public func libraryCount(for category: PhotoCategory) -> Int {
        cachedLibraryCountsByCategory[category] ?? 0
    }

    // MARK: Junk Computed (0ms Cached)

    public func isNonPeopleJunk(_ item: JunkItem) -> Bool {
        !item.photo.hasFaces && !item.photo.categories.contains(.people)
    }

    public var filteredJunkItems: [JunkItem] {
        cachedFilteredJunkItems
    }

    public var nonPeopleJunkCount: Int {
        cachedNonPeopleJunkCount
    }

    public func junkCount(for filter: JunkFilter) -> Int {
        switch filter {
        case .all:
            return junkItems.count
        case .category(let cat):
            return cachedJunkCountsByCategory[cat] ?? 0
        }
    }

    public var selectedJunkBytes: Int64 {
        cachedSelectedJunkBytes
    }

    public func rebuildJunkCaches() {
        var catCounts: [JunkCategory: Int] = [:]
        var byCategory: [JunkItem] = []
        var nonPeopleCount = 0

        for item in junkItems {
            catCounts[item.category, default: 0] += 1
            let matchesCat: Bool
            switch junkFilter {
            case .all:
                matchesCat = true
            case .category(let cat):
                matchesCat = (item.category == cat)
            }
            if matchesCat {
                byCategory.append(item)
                if isNonPeopleJunk(item) {
                    nonPeopleCount += 1
                }
            }
        }

        cachedJunkCountsByCategory = catCounts
        cachedNonPeopleJunkCount = nonPeopleCount

        switch junkPeopleFilter {
        case .all:
            cachedFilteredJunkItems = byCategory
        case .nonPeopleOnly:
            cachedFilteredJunkItems = byCategory.filter { isNonPeopleJunk($0) }
        case .peopleOnly:
            cachedFilteredJunkItems = byCategory.filter { !isNonPeopleJunk($0) }
        }

        // Safety guard: never keep hidden/filtered-out junk items selected for deletion
        if !selectedJunkIDs.isEmpty {
            let visibleIDs = Set(cachedFilteredJunkItems.map(\.id))
            let pruned = selectedJunkIDs.intersection(visibleIDs)
            if pruned.count != selectedJunkIDs.count {
                selectedJunkIDs = pruned
            }
            if let last = junkLastClickedID, !visibleIDs.contains(last) {
                junkLastClickedID = nil
            }
        }
        rebuildSelectedJunkBytes()
    }

    public func rebuildSelectedJunkBytes() {
        guard !selectedJunkIDs.isEmpty else {
            cachedSelectedJunkBytes = 0
            return
        }
        var total: Int64 = 0
        for item in junkItems where selectedJunkIDs.contains(item.id) {
            total += max(0, item.photo.estimatedFileSize)
        }
        cachedSelectedJunkBytes = total
    }

    // MARK: Similar Computed (0ms Cached)

    public var currentGroup: SimilarGroup? {
        guard similarGroups.indices.contains(currentGroupIndex) else { return nil }
        return similarGroups[currentGroupIndex]
    }

    public var filteredSimilarGroups: [SimilarGroup] {
        cachedFilteredSimilarGroups
    }

    public func similarGroupCount(for filter: SimilarGroupFilter) -> Int {
        cachedSimilarGroupCounts[filter] ?? 0
    }

    public var allGroupsSelectionSummary: (keptCount: Int, deleteCount: Int, freedBytes: Int64) {
        cachedAllGroupsSummary
    }

    public func rebuildSimilarCaches() {
        var idxByID: [UUID: Int] = [:]
        idxByID.reserveCapacity(similarGroups.count)
        var facesCount = 0
        var closedEyesCount = 0

        for (offset, group) in similarGroups.enumerated() {
            idxByID[group.id] = offset + 1
            if group.items.contains(where: { $0.hasFaces || ($0.scoreBreakdown?.faceCount ?? 0) > 0 }) {
                facesCount += 1
            }
            if group.items.contains(where: { $0.scoreBreakdown?.hasClosedEyes == true }) {
                closedEyesCount += 1
            }
        }

        cachedSimilarGroupIndexByID = idxByID
        cachedSimilarGroupCounts = [
            .all: similarGroups.count,
            .withFaces: facesCount,
            .withClosedEyes: closedEyesCount
        ]
        rebuildFilteredSimilarGroups()
        rebuildAllGroupsSelectionSummary()
    }

    public func rebuildFilteredSimilarGroups() {
        switch similarGroupFilter {
        case .all:
            cachedFilteredSimilarGroups = similarGroups
        case .withFaces:
            cachedFilteredSimilarGroups = similarGroups.filter { group in
                group.items.contains { $0.hasFaces || ($0.scoreBreakdown?.faceCount ?? 0) > 0 }
            }
        case .withClosedEyes:
            cachedFilteredSimilarGroups = similarGroups.filter { group in
                group.items.contains { $0.scoreBreakdown?.hasClosedEyes == true }
            }
        }
    }

    public func rebuildAllGroupsSelectionSummary() {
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
        cachedAllGroupsSummary = (keptIDsSet.count, deleteItemsByID.count, freedBytes)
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

    // MARK: Compression Computed (0ms Cached)

    public var filteredCompressionCandidates: [PhotoItem] {
        cachedFilteredCompressionCandidates
    }

    public func compressionCount(for filter: CompressionFilter) -> Int {
        cachedCompressionCounts[filter] ?? 0
    }

    public func rebuildCompressionCaches() {
        var videoCount = 0
        var photoCount = 0
        var livePhotoCount = 0
        var base: [PhotoItem] = []
        base.reserveCapacity(compressionCandidates.count)

        for item in compressionCandidates {
            if item.isVideo {
                videoCount += 1
            } else {
                photoCount += 1
            }
            if item.isLivePhoto {
                livePhotoCount += 1
            }
            switch compressionFilter {
            case .all:
                base.append(item)
            case .videos:
                if item.isVideo { base.append(item) }
            case .photos:
                if !item.isVideo { base.append(item) }
            case .livePhotos:
                if item.isLivePhoto { base.append(item) }
            }
        }

        cachedCompressionCounts = [
            .all: compressionCandidates.count,
            .videos: videoCount,
            .photos: photoCount,
            .livePhotos: livePhotoCount
        ]
        cachedFilteredCompressionCandidates = base.sorted { exactFileSize(for: $0) > exactFileSize(for: $1) }
        rebuildCompressionSavings()
    }

    public func rebuildCompressionSavings() {
        guard !selectedCompressionIDs.isEmpty else {
            cachedCompressionSavings = (0, 0, 0)
            return
        }
        var original: Int64 = 0
        var estimated: Int64 = 0
        for item in compressionCandidates where selectedCompressionIDs.contains(item.id) {
            if skipLivePhotosInCompression && item.isLivePhoto { continue }
            let orig = max(0, exactFileSize(for: item))
            let est = min(orig, max(0, estimatedCompressedBytes(for: item)))
            original += orig
            estimated += est
        }
        cachedCompressionSavings = (original, estimated, max(0, original - estimated))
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
        cachedCompressionSavings
    }

    public func rebuildStorageBreakdown() {
        guard !allPhotos.isEmpty else {
            storageBreakdown = nil
            return
        }
        let sizedPhotos: [PhotoItem] = allPhotos.map { item in
            let exact = exactFileSize(for: item)
            guard exact != item.estimatedFileSize else { return item }
            return PhotoItem(
                id: item.id,
                creationDate: item.creationDate,
                modificationDate: item.modificationDate,
                pixelWidth: item.pixelWidth,
                pixelHeight: item.pixelHeight,
                isVideo: item.isVideo,
                duration: item.duration,
                isScreenshot: item.isScreenshot,
                isFavorite: item.isFavorite,
                estimatedFileSize: exact,
                qualityScore: item.qualityScore,
                aestheticScore: item.aestheticScore,
                faceQualityScore: item.faceQualityScore,
                hasFaces: item.hasFaces,
                scoreBreakdown: item.scoreBreakdown,
                categories: item.categories,
                isLivePhoto: item.isLivePhoto,
                isRAW: item.isRAW,
                ocrText: item.ocrText,
                rawLabels: item.rawLabels,
                fileURL: item.fileURL
            )
        }
        storageBreakdown = VisionAnalyzerService.computeStorageBreakdown(
            items: sizedPhotos,
            junkItems: junkItems,
            similarGroups: similarGroups
        )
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
            startObservingLibraryChangesIfNeeded()
            await loadInitialLibraryData()
            presentUserGuideOnFirstLaunchIfNeeded()
        }
    }

    public func requestPermission() async {
        let status = await photoLibrary.requestAuthorization()
        authStatus = status
        if isAuthorized {
            startObservingLibraryChangesIfNeeded()
            await loadInitialLibraryData()
            presentUserGuideOnFirstLaunchIfNeeded()
        }
    }

    public func refreshPermissionStatus() async {
        authStatus = photoLibrary.authorizationStatus()
        if isAuthorized {
            startObservingLibraryChangesIfNeeded()
            await loadInitialLibraryData()
            presentUserGuideOnFirstLaunchIfNeeded()
        }
    }

    private func startObservingLibraryChangesIfNeeded() {
        guard libraryObserverTask == nil else { return }
        let stream = photoLibrary.observeLibraryChanges()
        libraryObserverTask = Task { [weak self] in
            for await _ in stream {
                guard !Task.isCancelled, let self else { break }
                await MainActor.run {
                    self.scheduleLiveSyncRefresh()
                }
            }
        }
    }

    private func suppressLiveSync(seconds: TimeInterval = 6.0) {
        suppressLiveSyncUntil = Date().addingTimeInterval(seconds)
    }

    private func scheduleLiveSyncRefresh() {
        guard Date() >= suppressLiveSyncUntil else { return }
        liveSyncDebounceTask?.cancel()
        liveSyncDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2500))
            guard !Task.isCancelled, let self else { return }
            guard Date() >= self.suppressLiveSyncUntil else { return }
            guard !self.isScanning,
                  !self.isCompressing,
                  !self.isPerformingAction,
                  self.hasScannedOnce,
                  !self.isFolderScope,
                  self.isAuthorized else { return }

            async let refreshedAlbums = self.photoLibrary.fetchAlbums()
            async let refreshedEmpty = self.photoLibrary.fetchEmptyAlbums()
            let (newAlbums, newEmpty) = await (refreshedAlbums, refreshedEmpty)
            guard !Task.isCancelled else { return }
            self.albums = newAlbums
            self.emptyAlbums = newEmpty

            let hasActiveSelections = !self.selectedLibraryIDs.isEmpty
                || !self.selectedJunkIDs.isEmpty
                || !self.selectedCompressionIDs.isEmpty
            let isReviewingSimilar = self.selectedTab == .similar && !self.similarGroups.isEmpty
            if hasActiveSelections || isReviewingSimilar {
                self.showToast(
                    self.t(
                        "Apple Photos có thay đổi — bấm Quét ngay khi sẵn sàng đồng bộ.",
                        "Apple Photos changed — click Scan Now when ready to sync."
                    )
                )
                return
            }

            self.showToast(
                self.t(
                    "Phát hiện thay đổi trong Apple Photos — đang đồng bộ nhanh...",
                    "Apple Photos changed — syncing incrementally..."
                )
            )
            self.startScan()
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
        rebuildEffectivePersonClusters()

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
        guard !blockIfSampleTourData() else { return }
        guard !isScanning, !isPerformingAction else { return }
        await cacheStore.clearAll()
        cachedFaceCropsByAsset.removeAll()
        allFaceCandidates.removeAll()
        await refreshCacheStats()
        showToast("Đã xóa bộ nhớ đệm phân tích ảnh.")
    }

    public func deleteAllEmptyAlbums() async {
        guard !blockIfSampleTourData() else { return }
        if isFolderScope {
            showToast(
                t(
                    "Xóa album rỗng chỉ áp dụng cho Thư viện Apple Photos.",
                    "Deleting empty albums only applies to Apple Photos library."
                ),
                isError: true
            )
            return
        }
        let ids = emptyAlbums.map(\.id)
        guard !ids.isEmpty, !isPerformingAction else { return }
        isPerformingAction = true
        suppressLiveSync()
        defer {
            suppressLiveSync()
            isPerformingAction = false
        }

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

    private func resolveFileURL(for assetID: String) -> URL? {
        if let url = folderURLByID[assetID] {
            return url
        }
        if assetID.hasPrefix("file://") {
            return URL(string: assetID)
        }
        return nil
    }

    public func prefetchThumbnails(assetIDs: [String], targetSize: CGSize = DesignTokens.thumbnailTargetSize) {
        guard !assetIDs.isEmpty, !isFolderScope, !isShowingSampleTourData else { return }
        let realIDs = assetIDs.filter { !SampleTourData.isSampleID($0) }
        guard !realIDs.isEmpty else { return }
        photoLibrary.startCachingThumbnails(assetIDs: realIDs, targetSize: targetSize)
    }

    public func stopPrefetchingThumbnails(assetIDs: [String], targetSize: CGSize = DesignTokens.thumbnailTargetSize) {
        guard !assetIDs.isEmpty, !isFolderScope, !isShowingSampleTourData else { return }
        let realIDs = assetIDs.filter { !SampleTourData.isSampleID($0) }
        guard !realIDs.isEmpty else { return }
        photoLibrary.stopCachingThumbnails(assetIDs: realIDs, targetSize: targetSize)
    }

    private func cacheKey(assetID: String, targetSize: CGSize) -> String {
        let w = Int(targetSize.width.rounded())
        let h = Int(targetSize.height.rounded())
        return "\(assetID)_\(w)x\(h)"
    }

    private func faceCacheKey(assetID: String, faceBox: CGRect, targetSize: CGSize) -> String {
        let w = Int(targetSize.width.rounded())
        let h = Int(targetSize.height.rounded())
        return String(
            format: "face_%@_%.2f_%.2f_%.2f_%.2f_%dx%d",
            assetID,
            faceBox.origin.x,
            faceBox.origin.y,
            faceBox.size.width,
            faceBox.size.height,
            w,
            h
        )
    }

    public func cachedThumbnail(for assetID: String, targetSize: CGSize = DesignTokens.thumbnailTargetSize) -> NSImage? {
        if SampleTourData.isSampleID(assetID) {
            return sampleTourPayload?.imagesByID[assetID]
        }
        let key = cacheKey(assetID: assetID, targetSize: targetSize) as NSString
        return thumbnailCache.object(forKey: key)
    }

    public func cachedFaceThumbnail(
        for assetID: String,
        faceBox: CGRect,
        targetSize: CGSize = CGSize(width: 220, height: 220)
    ) -> NSImage? {
        if SampleTourData.isSampleID(assetID) {
            return sampleTourPayload?.imagesByID[assetID]
        }
        let key = faceCacheKey(assetID: assetID, faceBox: faceBox, targetSize: targetSize) as NSString
        return thumbnailCache.object(forKey: key)
    }

    private func loadDeduplicatedImage(
        key: String,
        estimatedCost: Int,
        loader: @escaping @Sendable () async -> NSImage?
    ) async -> NSImage? {
        if let cached = thumbnailCache.object(forKey: key as NSString) {
            return cached
        }

        let task: Task<NSImage?, Never>
        let entryID: UUID
        if var existing = inFlightThumbnails[key] {
            existing.waiters += 1
            inFlightThumbnails[key] = existing
            task = existing.task
            entryID = existing.id
        } else {
            let newTask = Task.detached(priority: .utility) {
                await loader()
            }
            let entry = InFlightImageEntry(task: newTask, waiters: 1)
            inFlightThumbnails[key] = entry
            task = newTask
            entryID = entry.id
        }

        let releaseToken = WaiterReleaseToken { [weak self] in
            guard let self, var entry = self.inFlightThumbnails[key], entry.id == entryID else { return }
            entry.waiters -= 1
            if entry.waiters <= 0 {
                entry.task.cancel()
                self.inFlightThumbnails.removeValue(forKey: key)
            } else {
                self.inFlightThumbnails[key] = entry
            }
        }

        let image: NSImage? = await withTaskCancellationHandler {
            let loaded = await task.value
            releaseToken.release()
            return loaded
        } onCancel: {
            Task { @MainActor in
                releaseToken.release()
            }
        }

        if let image, !Task.isCancelled {
            thumbnailCache.setObject(image, forKey: key as NSString, cost: max(estimatedCost, 1))
        }
        return image
    }

    public func thumbnail(for assetID: String, targetSize: CGSize = DesignTokens.thumbnailTargetSize) async -> NSImage? {
        if SampleTourData.isSampleID(assetID) {
            return sampleTourPayload?.imagesByID[assetID]
        }
        let keyString = cacheKey(assetID: assetID, targetSize: targetSize)
        let library = photoLibrary
        let scanner = folderScanner
        let fileURL = resolveFileURL(for: assetID)
        let maxEdge = max(targetSize.width, targetSize.height)
        let cost = Int(targetSize.width * targetSize.height * 4)
        return await loadDeduplicatedImage(key: keyString, estimatedCost: cost) {
            if let fileURL {
                return scanner.loadNSImage(at: fileURL, maxDimension: maxEdge)
            }
            return await library.loadThumbnail(assetID: assetID, targetSize: targetSize)
        }
    }

    public func faceThumbnail(
        for assetID: String,
        faceBox: CGRect,
        targetSize: CGSize = CGSize(width: 220, height: 220)
    ) async -> NSImage? {
        if SampleTourData.isSampleID(assetID) {
            return sampleTourPayload?.imagesByID[assetID]
        }
        let keyString = faceCacheKey(assetID: assetID, faceBox: faceBox, targetSize: targetSize)
        let library = photoLibrary
        let scanner = folderScanner
        let fileURL = resolveFileURL(for: assetID)
        let outW = max(32, Int(targetSize.width.rounded()))
        let outH = max(32, Int(targetSize.height.rounded()))
        let cost = outW * outH * 4

        return await loadDeduplicatedImage(key: keyString, estimatedCost: cost) {
            let loadedCG: CGImage?
            if let fileURL {
                loadedCG = scanner.loadCGImage(at: fileURL, maxDimension: 512)
            } else {
                loadedCG = await library.loadCGImage(assetID: assetID, targetSize: CGSize(width: 512, height: 512))
            }
            guard let cgImage = loadedCG else {
                if let fileURL {
                    return scanner.loadNSImage(at: fileURL, maxDimension: max(targetSize.width, targetSize.height))
                }
                return await library.loadThumbnail(assetID: assetID, targetSize: targetSize)
            }
            return Self.renderCompactFaceCrop(from: cgImage, faceBox: faceBox, width: outW, height: outH)
        }
    }

    /// Redraws the cropped face into a dedicated compact bitmap inside `autoreleasepool`
    /// so the parent 512px CGImage is immediately freed instead of pinned inside `NSCache`.
    private nonisolated static func renderCompactFaceCrop(
        from cgImage: CGImage,
        faceBox: CGRect,
        width outW: Int,
        height outH: Int
    ) -> NSImage {
        autoreleasepool {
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

            let sourceImage: CGImage
            if cropRect.width >= 8, cropRect.height >= 8, let cropped = cgImage.cropping(to: cropRect) {
                sourceImage = cropped
            } else {
                sourceImage = cgImage
            }

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            if let ctx = CGContext(
                data: nil,
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bytesPerRow: outW * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) {
                ctx.interpolationQuality = .high
                // Aspect-fill crop into square targetSize so avatars never distort
                let srcW = CGFloat(sourceImage.width)
                let srcH = CGFloat(sourceImage.height)
                let scale = max(CGFloat(outW) / max(srcW, 1), CGFloat(outH) / max(srcH, 1))
                let drawW = srcW * scale
                let drawH = srcH * scale
                let drawRect = CGRect(
                    x: (CGFloat(outW) - drawW) * 0.5,
                    y: (CGFloat(outH) - drawH) * 0.5,
                    width: drawW,
                    height: drawH
                )
                ctx.draw(sourceImage, in: drawRect)
                if let compactCG = ctx.makeImage() {
                    return NSImage(cgImage: compactCG, size: NSSize(width: outW, height: outH))
                }
            }
            return NSImage(cgImage: sourceImage, size: NSSize(width: outW, height: outH))
        }
    }

    public func fullImage(for assetID: String, maxDimension: CGFloat = 2000) async -> NSImage? {
        if SampleTourData.isSampleID(assetID) {
            return sampleTourPayload?.imagesByID[assetID]
        }
        if let fileURL = resolveFileURL(for: assetID) {
            let scanner = folderScanner
            return await Task.detached(priority: .userInitiated) {
                scanner.loadNSImage(at: fileURL, maxDimension: maxDimension)
            }.value
        }
        return await photoLibrary.loadFullImage(assetID: assetID, maxDimension: maxDimension)
    }

    // MARK: - Scanning

    public func startScan() {
        guard isAuthorized || isFolderScope else { return }
        if isWalkthroughActive {
            isWalkthroughActive = false
            hasSeenUserGuide = true
            defaults.set(true, forKey: PrefKey.hasSeenUserGuide)
        }
        clearSampleTourDataIfNeeded()
        scanTask?.cancel()
        scanGeneration &+= 1
        let generation = scanGeneration

        isScanning = true
        let scope = selectedScope.toScanScope()
        if case .folder(let folderURL) = scope {
            scanProgress = ScanProgress(
                phase: t(
                    "Đang quét thư mục ngoài \"\(folderURL.lastPathComponent)\"...",
                    "Scanning external folder \"\(folderURL.lastPathComponent)\"..."
                ),
                completed: 0,
                total: 1
            )
        } else {
            scanProgress = ScanProgress(
                phase: t(
                    "Đang tải danh sách ảnh từ Apple Photos...",
                    "Loading assets from Apple Photos..."
                ),
                completed: 0,
                total: 1
            )
        }

        let scanOptions = ScanOptions(
            similarityThreshold: similarityPreset.threshold,
            includeCrossDayDuplicates: includeCrossDayDuplicates
        )
        let library = photoLibrary
        let scanner = folderScanner
        let visionAnalyzer = analyzer

        scanTask = Task { [weak self] in
            guard let self else { return }

            let assets: [PhotoItem]
            var localURLMap: [String: URL] = [:]
            if case .folder(let folderURL) = scope {
                assets = await scanner.scanFolder(at: folderURL)
                localURLMap.reserveCapacity(assets.count)
                for item in assets {
                    if let fileURL = item.fileURL {
                        localURLMap[item.id] = fileURL
                    }
                }
            } else {
                assets = await library.fetchAssets(scope: scope)
            }

            if Task.isCancelled {
                await MainActor.run {
                    guard self.scanGeneration == generation else { return }
                    self.isScanning = false
                }
                return
            }

            await MainActor.run {
                guard self.scanGeneration == generation else { return }
                self.folderURLByID = localURLMap
            }

            if assets.isEmpty {
                await MainActor.run {
                    guard self.scanGeneration == generation else { return }
                    self.isScanning = false
                    self.hasScannedOnce = true
                    self.totalScannedCount = 0
                    self.lastScanDuration = 0
                    self.allPhotos = []
                    self.personClusters = []
                    self.storageBreakdown = nil
                    self.cachedFaceCropsByAsset.removeAll()
                    self.allFaceCandidates.removeAll()
                    self.rebuildEffectivePersonClusters()
                    self.rebuildLibraryCategoryCounts()
                    self.rebuildFilteredLibraryPhotos()
                    self.selectedLibraryIDs = []
                    self.compressionCandidates = []
                    self.selectedCompressionIDs = []
                    self.didLoadExactCompressionSizes = false
                    self.rebuildCompressionCaches()
                    self.junkItems = []
                    self.selectedJunkIDs = []
                    self.rebuildJunkCaches()
                    self.similarGroups = []
                    self.keptSelectionByGroup = [:]
                    self.currentGroupIndex = 0
                    self.totalGroupsAtScanStart = 0
                    self.resolvedGroupsCount = 0
                    self.rebuildSimilarCaches()
                    self.showToast(
                        self.t(
                            "Không tìm thấy ảnh nào trong phạm vi đã chọn.",
                            "No photos found in the selected scope."
                        )
                    )
                }
                return
            }

            await MainActor.run {
                guard self.scanGeneration == generation else { return }
                self.scanProgress = ScanProgress(
                    phase: self.t(
                        "Đang phân tích \(assets.count) ảnh bằng Apple Vision...",
                        "Analyzing \(assets.count) photos with Apple Vision..."
                    ),
                    completed: 0,
                    total: assets.count
                )
            }

            let capturedURLMap = localURLMap
            let result = await visionAnalyzer.analyze(
                items: assets,
                imageLoader: { assetID, size in
                    if let fileURL = capturedURLMap[assetID] {
                        return scanner.loadCGImage(at: fileURL, maxDimension: max(size.width, size.height))
                    }
                    return await library.loadCGImage(assetID: assetID, targetSize: size)
                },
                options: scanOptions,
                progress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.scanGeneration == generation, self.isScanning else { return }
                        self.scanProgress = progress
                    }
                }
            )

            if Task.isCancelled {
                await MainActor.run {
                    guard self.scanGeneration == generation else { return }
                    self.isScanning = false
                }
                await self.refreshCacheStats()
                return
            }

            await MainActor.run {
                guard self.scanGeneration == generation else { return }
                self.applyScanResult(result, fallbackAssets: assets)
            }
            guard await MainActor.run(body: { self.scanGeneration == generation }) else { return }
            if self.selectedScope == .allPhotos {
                await self.cacheStore.pruneStaleEntries(
                    validAssetIDs: Set(assets.map(\.id)),
                    currentVersion: VisionAnalyzerService.currentCacheVersion
                )
            } else {
                await self.cacheStore.pruneStaleEntries(
                    validAssetIDs: nil,
                    currentVersion: VisionAnalyzerService.currentCacheVersion
                )
            }
            await self.refreshCacheStats()
            await self.refreshSavedPeopleMatchesIfNeeded()
            if self.selectedTab == .people || !self.activePersonSeeds.isEmpty {
                await self.loadFaceCandidatesIfNeeded(forceReload: true)
                if !self.activePersonSeeds.isEmpty {
                    await self.recomputeActivePersonMatches()
                }
            }
            if self.selectedTab == .compression {
                await self.loadCompressionCandidatesIfNeeded()
            }
        }
    }

    public func cancelScan() {
        scanGeneration &+= 1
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
        // Clear stale face crops/candidates so v7 face upgrades reload cleanly
        cachedFaceCropsByAsset.removeAll()
        allFaceCandidates.removeAll()

        rebuildEffectivePersonClusters()
        rebuildLibraryCategoryCounts()

        selectedLibraryIDs = []
        libraryLastClickedID = nil
        if let personID = selectedPersonID, !cachedEffectivePersonClusters.contains(where: { $0.id == personID }) {
            selectedPersonID = nil
        }
        storySelectedPersonIDs.formIntersection(Set(cachedEffectivePersonClusters.map(\.id)))
        rebuildFilteredLibraryPhotos()
        rebuildUnmatchedPhotosWithFaces()

        if !storyPickedIDs.isEmpty {
            let byID = Dictionary(scannedList.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let refreshed = storyPickedPhotos.map { byID[$0.id] ?? $0 }
            setStoryPickedPhotos(refreshed)
        }

        didLoadExactCompressionSizes = false
        compressionCandidates = scannedList.filter { item in
            item.isVideo || item.isLivePhoto || item.estimatedFileSize >= 1_500_000 || (item.pixelWidth * item.pixelHeight >= 4_000_000)
        }
        selectedCompressionIDs.formIntersection(Set(compressionCandidates.map(\.id)))
        rebuildCompressionCaches()

        junkItems = result.junkItems
        selectedJunkIDs = []
        focusedJunkID = result.junkItems.first?.id
        rebuildJunkCaches()

        let appliedGroups: [SimilarGroup] = result.similarGroups.map { group in
            let chosenID = VisionAnalyzerService.selectBestPhotoID(in: group.items, rule: autoMarkRule)
            return SimilarGroup(
                id: group.id,
                items: group.items,
                recommendedKeepID: chosenID,
                captureDate: group.captureDate
            )
        }
        similarGroups = appliedGroups
        similarGroupFilter = .all
        currentGroupIndex = 0
        highlightedPhotoIndex = 0
        totalGroupsAtScanStart = appliedGroups.count
        resolvedGroupsCount = 0
        similarLastClickedByGroup = [:]

        var initialKeepMap: [UUID: Set<String>] = [:]
        for group in appliedGroups {
            initialKeepMap[group.id] = [group.recommendedKeepID]
        }
        keptSelectionByGroup = initialKeepMap
        rebuildSimilarCaches()
        rebuildStorageBreakdown()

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
                    let crops = cachedFaceCropsByAsset[cluster.representativeAssetID] ?? []
                    let matchedIndex = bestMatchingFaceIndex(for: cluster.representativeFaceBox, in: crops)
                    let resolvedBox = crops.indices.contains(matchedIndex)
                        ? crops[matchedIndex].boundingBox
                        : cluster.representativeFaceBox
                    let seed = FaceSeed(
                        assetID: cluster.representativeAssetID,
                        faceIndex: matchedIndex,
                        boundingBox: resolvedBox
                    )
                    await startPersonBuilder(with: seed, initialName: cluster.displayName)
                }
            }
        }
    }

    public func loadFaceCandidatesIfNeeded(forceReload: Bool = false) async {
        guard !isShowingSampleTourData else { return }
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
        rebuildEffectivePersonClusters()
        rebuildUnmatchedPhotosWithFaces()
        rebuildFilteredLibraryPhotos()
    }

    private nonisolated static func bestMatchingFaceIndex(for box: CGRect, in crops: [FaceCropRecord]) -> Int {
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

    private func bestMatchingFaceIndex(for box: CGRect, in crops: [FaceCropRecord]) -> Int {
        Self.bestMatchingFaceIndex(for: box, in: crops)
    }

    public func startNewPersonBuilder() {
        peopleMatchTask?.cancel()
        activePersonGroupID = nil
        activePersonName = ""
        activePersonSeeds = []
        activePersonNegativeSeeds = []
        activePersonSoloOnly = false
        activePersonHideTinyFaces = false
        activePersonIncludedIDs = []
        activePersonExcludedIDs = []
        activePersonThreshold = 0.48
        activePersonMatches = []
        rebuildUnmatchedPhotosWithFaces()
    }

    public func startPersonBuilder(with seed: FaceSeed, initialName: String = "") async {
        activePersonGroupID = nil
        activePersonName = initialName
        activePersonSeeds = [seed]
        activePersonNegativeSeeds = []
        activePersonIncludedIDs = [seed.assetID]
        activePersonExcludedIDs = []
        activePersonThreshold = 0.48
        await recomputeActivePersonMatches()
    }

    public func startPersonBuilder(fromSaved group: SavedPersonGroup) async {
        activePersonGroupID = group.id
        activePersonName = group.name
        activePersonSeeds = group.seedFaces
        activePersonNegativeSeeds = group.negativeSeeds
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
        activePersonNegativeSeeds.removeAll { $0.id == seed.id }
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
            let largestIndex = crops.enumerated().max { lhs, rhs in
                (lhs.element.boundingBox.width * lhs.element.boundingBox.height)
                    < (rhs.element.boundingBox.width * rhs.element.boundingBox.height)
            }?.offset ?? 0
            let seed = FaceSeed(
                assetID: assetID,
                faceIndex: largestIndex,
                boundingBox: crops[largestIndex].boundingBox
            )
            activePersonNegativeSeeds.removeAll { $0.id == seed.id }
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

    public func addNegativeSeedToActivePerson(_ seed: FaceSeed) async {
        activePersonSeeds.removeAll { $0.id == seed.id }
        if !activePersonNegativeSeeds.contains(where: { $0.id == seed.id }) {
            activePersonNegativeSeeds.append(seed)
        }
        activePersonExcludedIDs.insert(seed.assetID)
        activePersonIncludedIDs.remove(seed.assetID)
        if !activePersonSeeds.isEmpty {
            await recomputeActivePersonMatches()
        } else {
            activePersonMatches = []
            rebuildUnmatchedPhotosWithFaces()
        }
        showToast("Đã đánh dấu người khác — bộ lọc sẽ tự loại các ảnh giống khuôn mặt này.")
    }

    public func removeNegativeSeedFromActivePerson(_ seed: FaceSeed) async {
        activePersonNegativeSeeds.removeAll { $0.id == seed.id }
        if !activePersonSeeds.isEmpty {
            await recomputeActivePersonMatches()
        }
    }

    public func toggleActivePersonSoloOnly() async {
        activePersonSoloOnly.toggle()
        if !activePersonSeeds.isEmpty {
            await recomputeActivePersonMatches()
        }
    }

    public func toggleActivePersonHideTinyFaces() async {
        activePersonHideTinyFaces.toggle()
        if !activePersonSeeds.isEmpty {
            await recomputeActivePersonMatches()
        }
    }

    public func excludePhotoFromActivePerson(assetID: String) async {
        if cachedFaceCropsByAsset.isEmpty {
            cachedFaceCropsByAsset = await cacheStore.loadAllFaceCrops()
        }

        activePersonExcludedIDs.insert(assetID)
        activePersonIncludedIDs.remove(assetID)
        let positiveIDs = Set(activePersonSeeds.map(\.id))

        // Automatically learn face(s) in rejected photo as Hard-Negative prototypes
        if let crops = cachedFaceCropsByAsset[assetID], !crops.isEmpty {
            for (faceIdx, crop) in crops.enumerated() {
                let candidateSeed = FaceSeed(assetID: assetID, faceIndex: faceIdx, boundingBox: crop.boundingBox)
                guard !positiveIDs.contains(candidateSeed.id) else { continue }
                if !activePersonNegativeSeeds.contains(where: { $0.id == candidateSeed.id }) {
                    activePersonNegativeSeeds.append(candidateSeed)
                }
            }
        }

        activePersonSeeds.removeAll { $0.assetID == assetID }
        activePersonMatches.removeAll { $0.id == assetID }
        rebuildUnmatchedPhotosWithFaces()
        if !activePersonSeeds.isEmpty {
            await recomputeActivePersonMatches()
        }
        showToast("Đã loại ảnh & cập nhật mẫu loại trừ cho nhóm người này.")
    }

    /// Synchronous debounced scheduler for the People precision slider (120ms debounce, zero task storm).
    public func scheduleActivePersonThresholdUpdate(_ newThreshold: Float) {
        let clamped = min(max(newThreshold, 0.22), 0.70)
        activePersonThreshold = clamped
        peopleDebounceTask?.cancel()
        guard !activePersonSeeds.isEmpty else { return }
        peopleDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self else { return }
            await self.recomputeActivePersonMatches()
        }
    }

    public func updateActivePersonThreshold(_ newThreshold: Float) async {
        let clamped = min(max(newThreshold, 0.22), 0.70)
        activePersonThreshold = clamped
        guard !activePersonSeeds.isEmpty else { return }
        await recomputeActivePersonMatches()
    }

    public func recomputeActivePersonMatches() async {
        peopleMatchTask?.cancel()
        peopleMatchGeneration &+= 1
        let generation = peopleMatchGeneration

        guard !activePersonSeeds.isEmpty else {
            activePersonMatches = []
            isMatchingPeople = false
            rebuildUnmatchedPhotosWithFaces()
            return
        }

        if activePersonHideTinyFaces && cachedFaceCropsByAsset.isEmpty {
            cachedFaceCropsByAsset = await cacheStore.loadAllFaceCrops()
            guard self.peopleMatchGeneration == generation else { return }
        }

        let candidates = allPhotos.filter { !$0.isVideo }
        let seeds = activePersonSeeds
        let negatives = activePersonNegativeSeeds
        let excluded = activePersonExcludedIDs
        let included = activePersonIncludedIDs
        let threshold = activePersonThreshold
        let soloOnly = activePersonSoloOnly
        let hideTinyFaces = activePersonHideTinyFaces
        let cropsSnapshot = hideTinyFaces ? cachedFaceCropsByAsset : [:]
        let visionAnalyzer = analyzer

        isMatchingPeople = true
        let task = Task.detached(priority: .userInitiated) { () -> [VisualSearchMatch] in
            let rawMatches = await visionAnalyzer.matchPhotosForFaceSeeds(
                seedFaces: seeds,
                negativeSeeds: negatives,
                candidates: candidates,
                excludedAssetIDs: excluded,
                includedAssetIDs: included,
                threshold: threshold,
                soloFaceOnly: soloOnly
            )
            if Task.isCancelled { return [] }
            guard hideTinyFaces else { return rawMatches }

            let seedAssetIDs = Set(seeds.map(\.assetID))
            let seedRecords: [FaceCropRecord] = seeds.compactMap { seed in
                guard let crops = cropsSnapshot[seed.assetID], !crops.isEmpty else { return nil }
                let idx = Self.bestMatchingFaceIndex(for: seed.cgRect, in: crops)
                return crops.indices.contains(idx) ? crops[idx] : nil
            }

            return rawMatches.filter { match in
                if included.contains(match.id) || seedAssetIDs.contains(match.id) {
                    return true
                }
                guard let crops = cropsSnapshot[match.id], !crops.isEmpty else {
                    return true
                }

                var matchedCrop = crops[0]
                var bestDist = Float.greatestFiniteMagnitude
                var foundV2 = false
                for crop in crops where crop.embeddingVersion == 2 {
                    for seedRec in seedRecords where seedRec.embeddingVersion == 2 {
                        if let d = FaceIdentityService.cosineDistance(crop.featurePrintData, seedRec.featurePrintData),
                           d < bestDist {
                            bestDist = d
                            matchedCrop = crop
                            foundV2 = true
                        }
                    }
                }
                if !foundV2 {
                    matchedCrop = crops.max { lhs, rhs in
                        max(lhs.boundingBox.width, lhs.boundingBox.height)
                            < max(rhs.boundingBox.width, rhs.boundingBox.height)
                    } ?? crops[0]
                }

                return !VisionAnalyzerService.isCornerPiPFace(matchedCrop.boundingBox)
            }
        }
        peopleMatchTask = task
        let matches = await task.value
        guard self.peopleMatchGeneration == generation, !task.isCancelled else { return }

        activePersonMatches = matches
        isMatchingPeople = false
        rebuildUnmatchedPhotosWithFaces()
    }

    public func saveActivePersonGroup() async {
        guard !blockIfSampleTourData() else { return }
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
            negativeSeeds: activePersonNegativeSeeds,
            includedAssetIDs: Array(activePersonIncludedIDs),
            excludedAssetIDs: Array(activePersonExcludedIDs),
            threshold: activePersonThreshold,
            matchedAssetIDs: matchedIDs
        )

        await cacheStore.savePersonGroup(group)
        activePersonGroupID = groupID
        savedPeople = await cacheStore.loadSavedPeople()
        rebuildEffectivePersonClusters()
        rebuildFilteredLibraryPhotos()
        showToast("Đã lưu nhóm \"\(finalName)\" (\(group.seedFaces.count) mẫu mặt · \(matchedIDs.count) ảnh).")
    }

    public func deleteSavedPersonGroup(id: String) async {
        guard !blockIfSampleTourData() else { return }
        await cacheStore.deletePersonGroup(id: id)
        savedPeople.removeAll { $0.id == id }
        if activePersonGroupID == id {
            startNewPersonBuilder()
        }
        if selectedPersonID == "saved_\(id)" {
            selectedPersonID = nil
        }
        storySelectedPersonIDs.remove("saved_\(id)")
        rebuildEffectivePersonClusters()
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
        let scannedIDSet = Set(candidates.map(\.id))
        var updatedList: [SavedPersonGroup] = []
        for var group in savedPeople {
            let matches = await analyzer.matchPhotosForFaceSeeds(
                seedFaces: group.seedFaces,
                negativeSeeds: group.negativeSeeds,
                candidates: candidates,
                excludedAssetIDs: Set(group.excludedAssetIDs),
                includedAssetIDs: Set(group.includedAssetIDs),
                threshold: group.threshold,
                soloFaceOnly: false
            )
            // Scope-safe merge: preserve matches outside current scan scope (e.g. when scanning 30 days)
            let outOfScopeMatches = group.matchedAssetIDs.filter { !scannedIDSet.contains($0) }
            let inScopeMatches = matches.map(\.id)
            var merged: [String] = []
            var seen: Set<String> = []
            for id in inScopeMatches + outOfScopeMatches {
                if seen.insert(id).inserted {
                    merged.append(id)
                }
            }
            group.matchedAssetIDs = merged
            await cacheStore.savePersonGroup(group)
            updatedList.append(group)
        }
        savedPeople = updatedList
        rebuildEffectivePersonClusters()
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
        guard !blockIfSampleTourData() else { return }
        let idsToDelete = Array(selectedLibraryIDs)
        guard !idsToDelete.isEmpty, !isPerformingAction else { return }

        let bytesToFree = allPhotos
            .filter { selectedLibraryIDs.contains($0.id) }
            .reduce(Int64(0)) { $0 + max(0, exactFileSize(for: $1)) }

        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            try await deleteAssetsUnified(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast(
                isFolderScope
                    ? t("Đã chuyển \(deletedSet.count) tệp vào Thùng rác macOS (\(Formatters.fileSize(bytesToFree))).", "Moved \(deletedSet.count) files to macOS Trash (\(Formatters.fileSize(bytesToFree))).")
                    : t("Đã chuyển \(deletedSet.count) ảnh vào Đã xóa gần đây (\(Formatters.fileSize(bytesToFree))).", "Moved \(deletedSet.count) photos to Recently Deleted (\(Formatters.fileSize(bytesToFree))).")
            )
        } catch {
            handleError(error, context: t("Không thể chuyển ảnh vào Đã xóa gần đây", "Failed to delete selected photos"))
        }
    }

    public func addSelectedLibraryToCurated() async {
        addPhotosToStoryPick(Array(selectedLibraryIDs))
    }

    public func renamePerson(clusterID: String, name: String) async {
        guard !blockIfSampleTourData() else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if clusterID.hasPrefix("saved_"),
           let idx = savedPeople.firstIndex(where: { "saved_\($0.id)" == clusterID }) {
            savedPeople[idx].name = trimmed
            await cacheStore.savePersonGroup(savedPeople[idx])
            if activePersonGroupID == savedPeople[idx].id {
                activePersonName = trimmed
            }
            rebuildEffectivePersonClusters()
            showToast("Đã đặt tên thành \"\(trimmed)\".")
            return
        }

        await cacheStore.savePersonName(clusterID: clusterID, name: trimmed)
        if let idx = personClusters.firstIndex(where: { $0.id == clusterID }) {
            personClusters[idx].displayName = trimmed
        }
        rebuildEffectivePersonClusters()
        showToast("Đã đặt tên thành \"\(trimmed)\".")
    }

    public func sendToCompression(assetIDs: [String]) {
        guard !assetIDs.isEmpty else { return }
        let idSet = Set(assetIDs)
        let existingIDs = Set(compressionCandidates.map(\.id))
        let missingFromCandidates = allPhotos.filter { idSet.contains($0.id) && !existingIDs.contains($0.id) }
        if !missingFromCandidates.isEmpty {
            compressionCandidates.append(contentsOf: missingFromCandidates)
            rebuildCompressionCaches()
        }
        compressionFilter = .all
        selectedCompressionIDs.formUnion(idSet)
        selectedTab = .compression
        Task { await loadCompressionCandidatesIfNeeded() }
    }

    // MARK: - Junk Actions

    public func toggleJunkSelection(_ id: String) {
        focusedJunkID = id
        junkLastClickedID = id
        if selectedJunkIDs.contains(id) {
            selectedJunkIDs.remove(id)
        } else {
            selectedJunkIDs.insert(id)
        }
    }

    public func handleJunkTileClick(itemID: String, shiftPressed: Bool) {
        let visible = filteredJunkItems
        focusedJunkID = itemID
        if shiftPressed,
           let anchorID = junkLastClickedID,
           let anchorIndex = visible.firstIndex(where: { $0.id == anchorID }),
           let targetIndex = visible.firstIndex(where: { $0.id == itemID }) {
            let lower = min(anchorIndex, targetIndex)
            let upper = max(anchorIndex, targetIndex)
            let shouldSelect = !selectedJunkIDs.contains(itemID)
            for idx in lower...upper {
                let id = visible[idx].id
                if shouldSelect {
                    selectedJunkIDs.insert(id)
                } else {
                    selectedJunkIDs.remove(id)
                }
            }
            junkLastClickedID = itemID
            return
        }

        if selectedJunkIDs.contains(itemID) {
            selectedJunkIDs.remove(itemID)
        } else {
            selectedJunkIDs.insert(itemID)
        }
        junkLastClickedID = itemID
    }

    public func selectAllFilteredJunk() {
        for item in filteredJunkItems {
            selectedJunkIDs.insert(item.id)
        }
    }

    public func selectAllNonPeopleJunk() {
        let byCategory: [JunkItem]
        switch junkFilter {
        case .all:
            byCategory = junkItems
        case .category(let cat):
            byCategory = junkItems.filter { $0.category == cat }
        }
        var count = 0
        for item in byCategory where isNonPeopleJunk(item) {
            selectedJunkIDs.insert(item.id)
            count += 1
        }
        if count > 0 {
            showToast("Đã chọn \(count) mục rác không có người.")
        } else {
            showToast("Không có mục rác nào không chứa người trong bộ lọc này.")
        }
    }

    public func deselectAllJunk() {
        selectedJunkIDs.removeAll()
        junkLastClickedID = nil
    }

    public func deleteSelectedJunk() async {
        guard !blockIfSampleTourData() else { return }
        let idsToDelete = Array(selectedJunkIDs)
        guard !idsToDelete.isEmpty, !isPerformingAction else { return }

        let bytesToFree = selectedJunkBytes
        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            try await deleteAssetsUnified(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast(
                isFolderScope
                    ? t("Đã chuyển \(deletedSet.count) tệp vào Thùng rác macOS (\(Formatters.fileSize(bytesToFree))).", "Moved \(deletedSet.count) files to macOS Trash (\(Formatters.fileSize(bytesToFree))).")
                    : t("Đã chuyển \(deletedSet.count) ảnh vào Đã xóa gần đây (\(Formatters.fileSize(bytesToFree))).", "Moved \(deletedSet.count) photos to Recently Deleted (\(Formatters.fileSize(bytesToFree))).")
            )
        } catch {
            handleError(error, context: t("Không thể chuyển ảnh vào Đã xóa gần đây", "Failed to delete junk items"))
        }
    }

    // MARK: - Unified Delete & Metadata Merge Helpers

    private func deleteAssetsUnified(ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        if isFolderScope {
            let urls = ids.compactMap { resolveFileURL(for: $0) }
            guard !urls.isEmpty else { return }
            _ = try folderScanner.trashFiles(at: urls)
        } else {
            suppressLiveSync()
            defer { suppressLiveSync() }
            try await photoLibrary.deleteAssets(ids: ids)
        }
    }

    private func mergeMetadataBeforeDeleting(sourceIDs: [String], into targetID: String) async throws {
        guard mergeMetadataOnDelete, !isFolderScope, !sourceIDs.isEmpty else { return }
        suppressLiveSync()
        defer { suppressLiveSync() }
        try await photoLibrary.mergeMetadata(from: sourceIDs, into: targetID)
    }

    public func reapplyAutoMarkRule() {
        guard !similarGroups.isEmpty else { return }
        var updatedGroups: [SimilarGroup] = []
        updatedGroups.reserveCapacity(similarGroups.count)
        var updatedKeepMap: [UUID: Set<String>] = [:]
        updatedKeepMap.reserveCapacity(similarGroups.count)

        for group in similarGroups {
            let bestID = VisionAnalyzerService.selectBestPhotoID(in: group.items, rule: autoMarkRule)
            let updated = SimilarGroup(
                id: group.id,
                items: group.items,
                recommendedKeepID: bestID,
                captureDate: group.captureDate
            )
            updatedGroups.append(updated)
            updatedKeepMap[group.id] = [bestID]
        }

        similarGroups = updatedGroups
        keptSelectionByGroup = updatedKeepMap
        rebuildSimilarCaches()
    }

    public func sendMarkedDuplicatesToReviewAlbum() async {
        guard !blockIfSampleTourData() else { return }
        guard !similarGroups.isEmpty, !isPerformingAction else { return }
        if isFolderScope {
            showToast(
                t(
                    "Album Xem lại chỉ áp dụng cho Thư viện Apple Photos.",
                    "Review Album is only available for Apple Photos library."
                ),
                isError: true
            )
            return
        }

        var allKeptIDs: Set<String> = []
        var markedOrder: [String] = []
        var markedSet: Set<String> = []

        for group in similarGroups {
            let kept = keptIDs(for: group)
            allKeptIDs.formUnion(kept)
            for item in group.items where !kept.contains(item.id) {
                if markedSet.insert(item.id).inserted {
                    markedOrder.append(item.id)
                }
            }
        }
        let idsToReview = markedOrder.filter { !allKeptIDs.contains($0) }
        guard !idsToReview.isEmpty else {
            showToast(t("Không có ảnh trùng nào được đánh dấu để gom vào Album Xem lại.", "No marked duplicates to send to Review Album."))
            return
        }

        isPerformingAction = true
        suppressLiveSync()
        defer {
            suppressLiveSync()
            isPerformingAction = false
        }

        do {
            try await photoLibrary.addAssetsToAlbum(ids: idsToReview, albumTitle: Self.reviewAlbumTitle)
            albums = await photoLibrary.fetchAlbums()
            showToast(
                t(
                    "Đã gom \(idsToReview.count) ảnh trùng vào album \"\(Self.reviewAlbumTitle)\" (chưa xóa).",
                    "Added \(idsToReview.count) marked duplicates to \"\(Self.reviewAlbumTitle)\" (nothing deleted)."
                )
            )
        } catch {
            handleError(error, context: t("Không thể gom ảnh vào Album Xem lại", "Failed to add duplicates to Review Album"))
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
        guard !blockIfSampleTourData() else { return }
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
            if let winnerID = kept.contains(group.recommendedKeepID) ? group.recommendedKeepID : kept.first {
                try await mergeMetadataBeforeDeleting(sourceIDs: idsToDelete, into: winnerID)
            }
            try await deleteAssetsUnified(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            markGroupResolved(groupID: group.id)
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast(
                isFolderScope
                    ? t("Giữ \(kept.count) · Đã chuyển \(deletedSet.count) tệp vào Thùng rác macOS.", "Kept \(kept.count) · Moved \(deletedSet.count) files to Trash.")
                    : t("Giữ \(kept.count) · Đã chuyển \(deletedSet.count) ảnh vào Đã xóa gần đây.", "Kept \(kept.count) · Moved \(deletedSet.count) photos to Recently Deleted.")
            )
        } catch {
            handleError(error, context: t("Không thể chốt nhóm ảnh", "Failed to commit photo group"))
        }
    }

    public func deleteAllMarkedDuplicatesAcrossGroups() async {
        guard !blockIfSampleTourData() else { return }
        guard !similarGroups.isEmpty, !isPerformingAction else { return }

        var allKeptIDs: Set<String> = []
        var unselectedByID: [String: PhotoItem] = [:]
        var mergePlans: [(sourceIDs: [String], targetID: String)] = []

        for group in similarGroups {
            let kept = keptIDs(for: group)
            allKeptIDs.formUnion(kept)
            var groupDeletes: [String] = []
            for item in group.items where !kept.contains(item.id) {
                unselectedByID[item.id] = item
                groupDeletes.append(item.id)
            }
            if !groupDeletes.isEmpty,
               let winnerID = kept.contains(group.recommendedKeepID) ? group.recommendedKeepID : kept.first {
                mergePlans.append((sourceIDs: groupDeletes, targetID: winnerID))
            }
        }

        for keptID in allKeptIDs {
            unselectedByID.removeValue(forKey: keptID)
        }

        let idsToDelete = Array(unselectedByID.keys)
        guard !idsToDelete.isEmpty else {
            showToast(t("Không có ảnh trùng nào được đánh dấu xóa.", "No duplicates are marked for deletion."))
            return
        }

        let bytesToFree = unselectedByID.values.reduce(Int64(0)) { $0 + max(0, $1.estimatedFileSize) }

        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            if mergeMetadataOnDelete && !isFolderScope {
                for plan in mergePlans {
                    let filteredSources = plan.sourceIDs.filter { !allKeptIDs.contains($0) }
                    if !filteredSources.isEmpty {
                        try await mergeMetadataBeforeDeleting(sourceIDs: filteredSources, into: plan.targetID)
                    }
                }
            }
            try await deleteAssetsUnified(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            resolvedGroupsCount += similarGroups.count
            similarGroups.removeAll()
            keptSelectionByGroup.removeAll()
            similarLastClickedByGroup.removeAll()
            currentGroupIndex = 0
            highlightedPhotoIndex = 0
            rebuildSimilarCaches()
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast(
                isFolderScope
                    ? t("Đã giữ \(allKeptIDs.count) ảnh · Chuyển \(deletedSet.count) tệp trùng vào Thùng rác (\(Formatters.fileSize(bytesToFree))).", "Kept \(allKeptIDs.count) · Moved \(deletedSet.count) duplicates to Trash (\(Formatters.fileSize(bytesToFree))).")
                    : t("Đã giữ \(allKeptIDs.count) ảnh · Chuyển \(deletedSet.count) ảnh trùng vào Đã xóa gần đây (\(Formatters.fileSize(bytesToFree))).", "Kept \(allKeptIDs.count) · Moved \(deletedSet.count) duplicates to Recently Deleted (\(Formatters.fileSize(bytesToFree))).")
            )
        } catch {
            handleError(error, context: t("Không thể xóa hàng loạt ảnh trùng", "Failed to delete marked duplicates"))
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
        guard !blockIfSampleTourData() else { return }
        guard !similarGroups.isEmpty, !isPerformingAction else { return }

        var idsToDelete: [String] = []
        var bytesToFree: Int64 = 0
        var keptTotal = 0
        var mergePlans: [(sourceIDs: [String], targetID: String)] = []

        for group in similarGroups {
            let bestID = group.recommendedKeepID
            var groupDeletes: [String] = []
            for item in group.items {
                if item.id == bestID {
                    keptTotal += 1
                } else {
                    idsToDelete.append(item.id)
                    groupDeletes.append(item.id)
                    bytesToFree += max(0, item.estimatedFileSize)
                }
            }
            if !groupDeletes.isEmpty {
                mergePlans.append((sourceIDs: groupDeletes, targetID: bestID))
            }
        }

        guard !idsToDelete.isEmpty else { return }

        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            if mergeMetadataOnDelete && !isFolderScope {
                for plan in mergePlans {
                    try await mergeMetadataBeforeDeleting(sourceIDs: plan.sourceIDs, into: plan.targetID)
                }
            }
            try await deleteAssetsUnified(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            resolvedGroupsCount += similarGroups.count
            similarGroups.removeAll()
            keptSelectionByGroup.removeAll()
            similarLastClickedByGroup.removeAll()
            currentGroupIndex = 0
            highlightedPhotoIndex = 0
            rebuildSimilarCaches()
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast(
                t(
                    "Dọn nhanh xong: giữ \(keptTotal) ảnh đẹp nhất · xóa \(deletedSet.count) ảnh (\(Formatters.fileSize(bytesToFree))).",
                    "Quick clean done: kept \(keptTotal) winners · removed \(deletedSet.count) duplicates (\(Formatters.fileSize(bytesToFree)))."
                )
            )
        } catch {
            handleError(error, context: t("Không thể dọn nhanh tất cả nhóm", "Failed to quick-clean all groups"))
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
            rebuildSimilarCaches()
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

    /// Synchronous debounced scheduler for the Visual Search similarity slider (120ms debounce).
    public func scheduleVisualSearchThresholdUpdate(_ newThreshold: Double) {
        visualSearchThreshold = newThreshold
        visualDebounceTask?.cancel()
        guard visualSearchQueryAssetID != nil || visualSearchQueryImage != nil else { return }
        visualDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self else { return }
            await self.runVisualSearch()
        }
    }

    public func rerunVisualSearchWithCurrentThreshold() async {
        guard visualSearchQueryAssetID != nil || visualSearchQueryImage != nil else { return }
        await runVisualSearch()
    }

    private func runVisualSearch() async {
        guard !isShowingSampleTourData else { return }
        visualSearchTask?.cancel()
        visualSearchGeneration &+= 1
        let generation = visualSearchGeneration

        let candidates: [PhotoItem]
        if allPhotos.isEmpty {
            if case .folder(let folderURL) = selectedScope {
                candidates = await folderScanner.scanFolder(at: folderURL)
            } else {
                candidates = await photoLibrary.fetchAssets(scope: selectedScope.toScanScope())
            }
            guard self.visualSearchGeneration == generation else { return }
            if allPhotos.isEmpty && !candidates.isEmpty {
                allPhotos = candidates
                rebuildLibraryCategoryCounts()
                rebuildFilteredLibraryPhotos()
                rebuildStorageBreakdown()
            }
        } else {
            candidates = allPhotos
        }

        let maxDist = visualSearchMaxDistance
        let queryAssetID = visualSearchQueryAssetID
        let queryCGImage = visualSearchQueryImage?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let library = photoLibrary
        let scanner = folderScanner
        let urlMap = folderURLByID
        let visionAnalyzer = analyzer

        isSearchingVisual = true
        let task = Task.detached(priority: .userInitiated) { () -> [VisualSearchMatch] in
            if let assetID = queryAssetID {
                return await visionAnalyzer.findSimilarPhotos(
                    toAssetID: assetID,
                    candidates: candidates,
                    imageLoader: { id, size in
                        if let fileURL = urlMap[id] {
                            return scanner.loadCGImage(at: fileURL, maxDimension: max(size.width, size.height))
                        }
                        return await library.loadCGImage(assetID: id, targetSize: size)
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
        guard self.visualSearchGeneration == generation, !task.isCancelled else { return }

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
        guard !blockIfSampleTourData() else { return }
        let idsToDelete = Array(selectedVisualSearchIDs)
        guard !idsToDelete.isEmpty, !isPerformingAction else { return }

        let bytesToFree = visualSearchMatches
            .filter { selectedVisualSearchIDs.contains($0.id) }
            .reduce(Int64(0)) { $0 + max(0, exactFileSize(for: $1.photo)) }

        isPerformingAction = true
        defer { isPerformingAction = false }

        do {
            try await deleteAssetsUnified(ids: idsToDelete)
            await cacheStore.deleteEntries(for: idsToDelete)
            await refreshCacheStats()
            let deletedSet = Set(idsToDelete)
            removeDeletedAssetIDsLocally(deletedSet)
            deletedCountThisSession += deletedSet.count
            freedBytesThisSession += bytesToFree
            showToast(
                isFolderScope
                    ? t("Đã chuyển \(deletedSet.count) tệp vào Thùng rác macOS (\(Formatters.fileSize(bytesToFree))).", "Moved \(deletedSet.count) files to macOS Trash (\(Formatters.fileSize(bytesToFree))).")
                    : t("Đã chuyển \(deletedSet.count) ảnh vào Đã xóa gần đây (\(Formatters.fileSize(bytesToFree))).", "Moved \(deletedSet.count) photos to Recently Deleted (\(Formatters.fileSize(bytesToFree))).")
            )
        } catch {
            handleError(error, context: t("Không thể xóa ảnh đã chọn", "Failed to delete selected photos"))
        }
    }

    public func addSelectedVisualSearchToCurated() async {
        addPhotosToStoryPick(Array(selectedVisualSearchIDs))
    }

    // MARK: - Compression Actions

    public func loadCompressionCandidatesIfNeeded() async {
        guard !isShowingSampleTourData else { return }
        guard isAuthorized || isFolderScope else { return }
        if allPhotos.isEmpty {
            let fetched: [PhotoItem]
            if case .folder(let folderURL) = selectedScope {
                fetched = await folderScanner.scanFolder(at: folderURL)
            } else {
                fetched = await photoLibrary.fetchAssets(scope: selectedScope.toScanScope())
            }
            allPhotos = fetched
            rebuildLibraryCategoryCounts()
            rebuildFilteredLibraryPhotos()
            rebuildStorageBreakdown()
        }

        if compressionCandidates.isEmpty {
            compressionCandidates = allPhotos.filter { item in
                item.isVideo || item.isLivePhoto || item.estimatedFileSize >= 1_500_000 || (item.pixelWidth * item.pixelHeight >= 4_000_000)
            }
            rebuildCompressionCaches()
        }

        guard !isFolderScope, !didLoadExactCompressionSizes, !isLoadingCompressionSizes else { return }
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
        rebuildCompressionCaches()
        rebuildSelectedLibraryBytes()
        rebuildStorageBreakdown()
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
            if compressionFilter == .livePhotos {
                return item.isLivePhoto
            }
            return !(skipLivePhotosInCompression && item.isLivePhoto)
        }
        selectedCompressionIDs = Set(eligible.prefix(count).map(\.id))
    }

    public func clearCompressionSelection() {
        selectedCompressionIDs.removeAll()
    }

    public func previewCompression(for assetID: String) async {
        guard !SampleTourData.isSampleID(assetID), !blockIfSampleTourData() else { return }
        if isFolderScope {
            showToast(
                t(
                    "Nén & xem trước hiện chỉ áp dụng cho Thư viện Apple Photos.",
                    "Compression preview is only available for Apple Photos library."
                ),
                isError: true
            )
            return
        }
        compressionPreviewTask?.cancel()
        compressionPreviewGeneration &+= 1
        let generation = compressionPreviewGeneration

        isLoadingCompressionPreview = true
        let mediaCompressor = compressor
        let preset = compressionPreset
        let library = photoLibrary

        let task = Task.detached(priority: .userInitiated) { () -> (CompressionPreviewResult?, NSImage?, NSImage?) in
            async let previewResult = mediaCompressor.previewCompression(assetID: assetID, preset: preset)
            async let origImg = library.loadFullImage(assetID: assetID, maxDimension: 1200)
            let (result, img) = await (previewResult, origImg)
            if Task.isCancelled { return (nil, nil, nil) }
            let compressedImg: NSImage?
            if let data = result?.previewImageData {
                compressedImg = Self.decodeDownscaledImage(from: data, maxDimension: 1200)
            } else {
                compressedImg = nil
            }
            return (result, img, compressedImg)
        }

        compressionPreviewTask = Task {
            let (result, origImg, compressedImg) = await task.value
            await MainActor.run {
                guard self.compressionPreviewGeneration == generation, !task.isCancelled else { return }
                self.compressionPreview = result
                self.compressionPreviewOriginalImage = origImg
                self.compressionPreviewCompressedImage = compressedImg
                self.isLoadingCompressionPreview = false
            }
        }
        await compressionPreviewTask?.value
    }

    private nonisolated static func decodeDownscaledImage(from data: Data, maxDimension: Int) -> NSImage? {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                return NSImage(data: data)
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDimension,
                kCGImageSourceShouldCacheImmediately: true
            ]
            if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            }
            return NSImage(data: data)
        }
    }

    public func clearCompressionPreview() {
        compressionPreviewGeneration &+= 1
        compressionPreviewTask?.cancel()
        compressionPreviewTask = nil
        compressionPreview = nil
        compressionPreviewOriginalImage = nil
        compressionPreviewCompressedImage = nil
        isLoadingCompressionPreview = false
    }

    public func startCompression() {
        guard !blockIfSampleTourData() else { return }
        if isFolderScope {
            showToast(
                t(
                    "Nén & thay thế hiện chỉ áp dụng cho Thư viện Apple Photos.",
                    "Compress & Replace is only available for Apple Photos library."
                ),
                isError: true
            )
            return
        }
        let ids = Array(selectedCompressionIDs)
        guard !ids.isEmpty, !isCompressing, !isPerformingAction else { return }

        isCompressing = true
        suppressLiveSync(seconds: 120)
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
                self.suppressLiveSync()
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
            showToast(t("Đã dừng quá trình nén.", "Compression cancelled."))
        }
    }

    public var selectedLivePhotoCount: Int {
        let selectedLive = compressionCandidates.filter { selectedCompressionIDs.contains($0.id) && $0.isLivePhoto }.count
        if selectedLive > 0 { return selectedLive }
        if compressionFilter == .livePhotos {
            return filteredCompressionCandidates.filter(\.isLivePhoto).count
        }
        return 0
    }

    public func convertSelectedLivePhotosToStatic() async {
        guard !blockIfSampleTourData() else { return }
        guard !isCompressing, !isPerformingAction else { return }
        if isFolderScope {
            showToast(
                t(
                    "Chuyển Live Photo → Ảnh tĩnh HEIC chỉ áp dụng cho Thư viện Apple Photos.",
                    "Live Photo to Static HEIC conversion is only available for Apple Photos library."
                ),
                isError: true
            )
            return
        }

        let selectedLiveIDs = compressionCandidates
            .filter { selectedCompressionIDs.contains($0.id) && $0.isLivePhoto }
            .map(\.id)
        let targetIDs: [String]
        if !selectedLiveIDs.isEmpty {
            targetIDs = selectedLiveIDs
        } else if compressionFilter == .livePhotos {
            targetIDs = filteredCompressionCandidates.filter(\.isLivePhoto).map(\.id)
        } else {
            targetIDs = []
        }

        guard !targetIDs.isEmpty else {
            showToast(t("Chưa chọn Live Photo nào để chuyển sang ảnh tĩnh HEIC.", "No Live Photos selected to convert."))
            return
        }

        isCompressing = true
        suppressLiveSync(seconds: 120)
        compressionProgress = CompressionBatchProgress(
            completed: 0,
            total: targetIDs.count,
            currentAssetID: targetIDs.first ?? "",
            phase: t(
                "Đang chuyển \(targetIDs.count) Live Photo sang ảnh tĩnh HEIC...",
                "Converting \(targetIDs.count) Live Photos to static HEIC..."
            )
        )

        let preset = compressionPreset
        let mediaCompressor = compressor
        let cache = cacheStore

        let result = await mediaCompressor.convertLivePhotosToStaticHEIC(
            assetIDs: targetIDs,
            preset: preset,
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

        suppressLiveSync()
        isCompressing = false
        compressionProgress = nil
        lastCompressionResult = result

        if !result.replacedOriginalIDs.isEmpty {
            let replacedSet = Set(result.replacedOriginalIDs)
            removeDeletedAssetIDsLocally(replacedSet)
            freedBytesThisSession += result.savedBytes
        }
        selectedCompressionIDs.subtract(result.replacedOriginalIDs)
        await refreshCacheStats()

        var parts: [String] = [
            t(
                "Đã chuyển \(result.compressedCount) Live Photo → ảnh tĩnh HEIC",
                "Converted \(result.compressedCount) Live Photos → static HEIC"
            )
        ]
        if result.savedBytes > 0 {
            parts.append(t("tiết kiệm \(Formatters.fileSize(result.savedBytes))", "saved \(Formatters.fileSize(result.savedBytes))"))
        }
        if result.skippedMinimalSavings > 0 {
            parts.append(t("bỏ qua \(result.skippedMinimalSavings) ít giảm", "skipped \(result.skippedMinimalSavings) minimal"))
        }
        if result.failedCount > 0 {
            parts.append(t("\(result.failedCount) lỗi", "\(result.failedCount) failed"))
        }
        showToast(parts.joined(separator: " · "))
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
            excludeJunkIDs: Set(junkItems.map(\.id)),
            includeSameTripPhotos: storyIncludeSameTripPhotos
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

        setStoryPickedPhotos(picked, preserveExistingOrderWhenShuffled: false)
        showToast("Đã tự chọn \(picked.count) ảnh đẹp nhất trải đều theo dòng thời gian.")
    }

    public func shuffleStoryPickedPhotos() {
        guard storyPickedPhotos.count >= 2 else {
            storyOrderMode = .shuffled
            return
        }
        let previousIDs = storyPickedPhotos.map(\.id)
        var candidate = storyPickedPhotos
        for _ in 0..<4 {
            candidate.shuffle()
            if candidate.map(\.id) != previousIDs {
                break
            }
        }
        storyPickedPhotos = candidate
        storyOrderMode = .shuffled
        showToast("Đã xáo trộn thứ tự \(storyPickedPhotos.count) ảnh.")
    }

    public func applyStoryOrder(_ mode: StoryOrderMode) {
        if mode == .shuffled {
            shuffleStoryPickedPhotos()
            return
        }
        storyOrderMode = mode
        storyPickedPhotos = sortedStoryPhotos(storyPickedPhotos, by: mode)
    }

    private func sortedStoryPhotos(_ photos: [PhotoItem], by mode: StoryOrderMode) -> [PhotoItem] {
        switch mode {
        case .oldestFirst:
            return photos.sorted {
                ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast)
            }
        case .newestFirst:
            return photos.sorted {
                ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast)
            }
        case .bestFirst:
            return photos.sorted { lhs, rhs in
                if lhs.qualityScore != rhs.qualityScore {
                    return lhs.qualityScore > rhs.qualityScore
                }
                if lhs.isFavorite != rhs.isFavorite {
                    return lhs.isFavorite && !rhs.isFavorite
                }
                return (lhs.creationDate ?? .distantPast) < (rhs.creationDate ?? .distantPast)
            }
        case .shuffled:
            return photos
        }
    }

    private func setStoryPickedPhotos(_ photos: [PhotoItem], preserveExistingOrderWhenShuffled: Bool = true) {
        var orderedUnique: [PhotoItem] = []
        var seen: Set<String> = []
        for item in photos where !item.isVideo {
            if seen.insert(item.id).inserted {
                orderedUnique.append(item)
            } else if let idx = orderedUnique.firstIndex(where: { $0.id == item.id }) {
                orderedUnique[idx] = item
            }
        }

        if storyOrderMode == .shuffled {
            if preserveExistingOrderWhenShuffled {
                storyPickedPhotos = orderedUnique
            } else {
                var shuffled = orderedUnique
                shuffled.shuffle()
                storyPickedPhotos = shuffled
            }
        } else {
            storyPickedPhotos = sortedStoryPhotos(orderedUnique, by: storyOrderMode)
        }
        storyPickedIDs = Set(storyPickedPhotos.map(\.id))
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
        guard !blockIfSampleTourData() else { return }
        if isFolderScope {
            showToast(
                t(
                    "Lưu vào Album Photos chỉ áp dụng cho Thư viện Apple Photos.",
                    "Saving to a Photos Album only applies to Apple Photos library."
                ),
                isError: true
            )
            return
        }
        let ids = storyPickedPhotos.map(\.id)
        guard !ids.isEmpty, !isSyncingStoryAlbum, !isPerformingAction else { return }

        let targetAlbum = effectivePickedAlbumName
        persistScanPreferences()

        isSyncingStoryAlbum = true
        suppressLiveSync()
        defer {
            suppressLiveSync()
            isSyncingStoryAlbum = false
        }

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
        guard !blockIfSampleTourData() else { return }
        let photos = storyPickedPhotos
        guard !photos.isEmpty, !isExportingNumberedPhotos else { return }

        isExportingNumberedPhotos = true
        defer { isExportingNumberedPhotos = false }

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let exportedURLs: [URL]
            if isFolderScope {
                var copied: [URL] = []
                let fm = FileManager.default
                for (index, photo) in photos.enumerated() {
                    if Task.isCancelled { break }
                    guard let sourceURL = resolveFileURL(for: photo.id),
                          fm.fileExists(atPath: sourceURL.path) else {
                        continue
                    }
                    let fileName = JourneyVideoExportService.numberedExportFilename(
                        index: index + 1,
                        date: photo.creationDate,
                        ext: sourceURL.pathExtension
                    )
                    var destURL = directory.appendingPathComponent(fileName)
                    if fm.fileExists(atPath: destURL.path) {
                        let stem = destURL.deletingPathExtension().lastPathComponent
                        let ext = destURL.pathExtension
                        var suffix = 1
                        while fm.fileExists(atPath: destURL.path) {
                            let alt = ext.isEmpty ? "\(stem)-\(suffix)" : "\(stem)-\(suffix).\(ext)"
                            destURL = directory.appendingPathComponent(alt)
                            suffix += 1
                        }
                    }
                    try fm.copyItem(at: sourceURL, to: destURL)
                    copied.append(destURL)
                }
                exportedURLs = copied
            } else {
                exportedURLs = try await photoLibrary.exportNumberedPhotos(photos: photos, to: directory)
            }
            lastExportResult = ExportSummary(exportedCount: exportedURLs.count, directoryURL: directory)
            NSWorkspace.shared.open(directory)
            showToast(
                t(
                    "Đã xuất \(exportedURLs.count) ảnh đánh số vào thư mục \(directory.lastPathComponent).",
                    "Exported \(exportedURLs.count) numbered photos to \(directory.lastPathComponent)."
                )
            )
        } catch {
            handleError(error, context: t("Không thể xuất thư mục ảnh", "Failed to export numbered photos"))
        }
    }

    public func startJourneyVideoExport(to outputURL: URL) {
        guard !blockIfSampleTourData() else { return }
        let photos = storyPickedPhotos
        guard !photos.isEmpty, !isExportingVideo else { return }

        videoExportTask?.cancel()
        videoExportGeneration &+= 1
        let generation = videoExportGeneration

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
        let scanner = folderScanner
        let urlMap = folderURLByID

        videoExportTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await exporter.exportVideo(
                    photos: photos,
                    options: options,
                    imageLoader: { assetID, size in
                        if let fileURL = urlMap[assetID] {
                            return scanner.loadCGImage(at: fileURL, maxDimension: max(size.width, size.height))
                        }
                        return await library.loadCGImage(assetID: assetID, targetSize: size)
                    },
                    progress: { [weak self] progress in
                        Task { @MainActor [weak self] in
                            guard let self, self.videoExportGeneration == generation, self.isExportingVideo else { return }
                            self.videoExportProgress = progress
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.videoExportGeneration == generation else { return }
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
                    guard self.videoExportGeneration == generation else { return }
                    self.isExportingVideo = false
                    self.videoExportProgress = nil
                    self.showToast("Đã dừng xuất video.")
                }
            } catch {
                await MainActor.run {
                    guard self.videoExportGeneration == generation else { return }
                    self.isExportingVideo = false
                    self.videoExportProgress = nil
                    self.handleError(error, context: "Không thể xuất video hành trình")
                }
            }
        }
    }

    public func cancelJourneyVideoExport() {
        videoExportGeneration &+= 1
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
        activePersonNegativeSeeds.removeAll { deletedSet.contains($0.assetID) }

        personClusters = personClusters.compactMap { cluster in
            let remaining = cluster.assetIDs.filter { !deletedSet.contains($0) }
            guard !remaining.isEmpty else { return nil }
            let repDeleted = !remaining.contains(cluster.representativeAssetID)
            let newRepID = repDeleted ? remaining[0] : cluster.representativeAssetID
            let newFaceBox: CGRect
            if repDeleted, let fallbackCrop = cachedFaceCropsByAsset[newRepID]?.first {
                newFaceBox = fallbackCrop.boundingBox
            } else if repDeleted {
                newFaceBox = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
            } else {
                newFaceBox = cluster.representativeFaceBox
            }
            return PersonCluster(
                id: cluster.id,
                displayName: cluster.displayName,
                representativeAssetID: newRepID,
                representativeFaceBox: newFaceBox,
                assetIDs: remaining
            )
        }

        // Prune deleted asset IDs from savedPeople and persist changes asynchronously
        var modifiedSavedGroups: [SavedPersonGroup] = []
        var deletedSavedGroupIDs: [String] = []
        savedPeople = savedPeople.compactMap { group in
            let prunedSeeds = group.seedFaces.filter { !deletedSet.contains($0.assetID) }
            let prunedNegs = group.negativeSeeds.filter { !deletedSet.contains($0.assetID) }
            let prunedIncluded = group.includedAssetIDs.filter { !deletedSet.contains($0) }
            let prunedExcluded = group.excludedAssetIDs.filter { !deletedSet.contains($0) }
            let prunedMatched = group.matchedAssetIDs.filter { !deletedSet.contains($0) }

            let changed = prunedSeeds.count != group.seedFaces.count
                || prunedNegs.count != group.negativeSeeds.count
                || prunedIncluded.count != group.includedAssetIDs.count
                || prunedExcluded.count != group.excludedAssetIDs.count
                || prunedMatched.count != group.matchedAssetIDs.count

            guard !prunedSeeds.isEmpty else {
                deletedSavedGroupIDs.append(group.id)
                return nil
            }
            let updated = SavedPersonGroup(
                id: group.id,
                name: group.name,
                seedFaces: prunedSeeds,
                negativeSeeds: prunedNegs,
                includedAssetIDs: prunedIncluded,
                excludedAssetIDs: prunedExcluded,
                threshold: group.threshold,
                matchedAssetIDs: prunedMatched
            )
            if changed {
                modifiedSavedGroups.append(updated)
            }
            return updated
        }
        if !modifiedSavedGroups.isEmpty || !deletedSavedGroupIDs.isEmpty {
            let store = cacheStore
            let toSave = modifiedSavedGroups
            let toDelete = deletedSavedGroupIDs
            Task.detached(priority: .utility) {
                for group in toSave {
                    await store.savePersonGroup(group)
                }
                for id in toDelete {
                    await store.deletePersonGroup(id: id)
                }
            }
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
            if deletedSet.contains(group.recommendedKeepID) {
                group.recommendedKeepID = VisionAnalyzerService.selectBestPhotoID(in: group.items, rule: autoMarkRule)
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

        rebuildEffectivePersonClusters()
        rebuildLibraryCategoryCounts()
        rebuildFilteredLibraryPhotos()
        rebuildSelectedLibraryBytes()
        rebuildJunkCaches()
        rebuildSimilarCaches()
        rebuildCompressionCaches()
        rebuildUnmatchedPhotosWithFaces()
        rebuildStorageBreakdown()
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
