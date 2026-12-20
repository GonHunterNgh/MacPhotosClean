import Foundation
import Accelerate
import CoreGraphics
import os
@preconcurrency import Vision

private struct SendableFeaturePrint: @unchecked Sendable {
    let observation: VNFeaturePrintObservation
}

private struct ImageStats: Sendable {
    let laplacianVariance: Double
    let meanLuma: Double
    let lumaStdDev: Double
}

private struct Stage1PhotoOutcome: Sendable {
    let item: PhotoItem
    let featurePrint: SendableFeaturePrint?
    let junkItem: JunkItem?
    let stats: ImageStats?
    let cachedEntry: CachedPhotoAnalysis?
    let faceCrops: [FaceCropRecord]
}

private struct Stage2PhotoOutcome: Sendable {
    let item: PhotoItem
    let cachedEntry: CachedPhotoAnalysis?
}

public struct FaceSample: Sendable, Hashable {
    public let assetID: String
    public let faceIndex: Int
    public let boundingBox: CGRect

    public init(assetID: String, faceIndex: Int = 0, boundingBox: CGRect) {
        self.assetID = assetID
        self.faceIndex = faceIndex
        self.boundingBox = boundingBox
    }

    public static func == (lhs: FaceSample, rhs: FaceSample) -> Bool {
        lhs.assetID == rhs.assetID && lhs.faceIndex == rhs.faceIndex && lhs.boundingBox == rhs.boundingBox
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(assetID)
        hasher.combine(faceIndex)
        hasher.combine(Double(boundingBox.origin.x))
        hasher.combine(Double(boundingBox.origin.y))
        hasher.combine(Double(boundingBox.size.width))
        hasher.combine(Double(boundingBox.size.height))
    }
}

private enum FaceEmbeddingRepresentation: Sendable {
    case coreML512D(Data)
    case visionFeaturePrint(SendableFeaturePrint)
}

public final class VisionAnalyzerService: VisionAnalyzing, Sendable {
    public static let currentCacheVersion: Int = 8
    public static let stage1ImageSize = CGSize(width: 299, height: 299)
    public static let stage2ImageSize = CGSize(width: 512, height: 512)
    public static let analysisImageSize = CGSize(width: 512, height: 512)
    public static let faceSourceImageSize = CGSize(width: 640, height: 640)
    public static let faceCropImageSize: Int = 160
    public static let minFaceBoundingBoxEdge: CGFloat = 0.03
    public static let maxFacesPerPhoto: Int = 4
    public static let sameTripWindowSeconds: TimeInterval = 14_400
    public static let defaultMaxTimeGapSeconds: TimeInterval = 3600
    public static let largeVideoSizeThresholdBytes: Int64 = 50_000_000
    public static let largeVideoDurationThresholdSeconds: TimeInterval = 30
    public static let closedEyeEARThreshold: Double = 0.18
    public static let defaultFaceClusterThreshold: Float = 0.46
    public static let defaultArcFaceCentroidMergeThreshold: Float = 0.58
    public static let defaultSameSessionFaceThreshold: Float = 0.56
    public static let defaultFaceMergeThreshold: Float = 0.56
    public static let defaultSameSessionPhotoThreshold: Float = 0.52
    public static let defaultSameSessionMaxGapSeconds: TimeInterval = 7200
    public static let defaultContrastiveMargin: Float = 0.03
    private static let cacheFlushBatchSize: Int = 25
    private static let maxOCRTextLength: Int = 1500

    public static var optionalMobileCLIPDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("MacPhotosClean", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    public static var isMobileCLIPInstalled: Bool {
        let dir = optionalMobileCLIPDirectory
        guard let entries = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return false
        }
        return entries.contains { url in
            let name = url.lastPathComponent
            return name.hasPrefix("MobileCLIP") && url.pathExtension.lowercased() == "mlmodelc"
        }
    }

    private let maxConcurrency: Int
    private let maxTimeGapSeconds: TimeInterval
    private let cache: (any AnalysisCaching)?
    private let parsedFeaturePrintCache = OSAllocatedUnfairLock<[String: (data: Data, obs: SendableFeaturePrint)]>(initialState: [:])

    public init(
        maxConcurrency: Int = 3,
        maxTimeGapSeconds: TimeInterval = VisionAnalyzerService.defaultMaxTimeGapSeconds,
        cache: (any AnalysisCaching)? = nil
    ) {
        self.maxConcurrency = max(1, min(6, maxConcurrency))
        self.maxTimeGapSeconds = maxTimeGapSeconds
        self.cache = cache
    }

    // MARK: - Main 2-Stage Incremental Cascade Pipeline

    public func analyze(
        items: [PhotoItem],
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?,
        similarityThreshold: Float,
        progress: @escaping @Sendable (ScanProgress) -> Void
    ) async -> ScanResult {
        await analyze(
            items: items,
            imageLoader: imageLoader,
            options: ScanOptions(
                similarityThreshold: similarityThreshold,
                includeCrossDayDuplicates: false,
                maxConcurrency: self.maxConcurrency
            ),
            progress: progress
        )
    }

    public func analyze(
        items: [PhotoItem],
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?,
        options: ScanOptions,
        progress: @escaping @Sendable (ScanProgress) -> Void
    ) async -> ScanResult {
        let startTime = Date()
        guard !items.isEmpty else {
            progress(ScanProgress(phase: "Hoàn tất", completed: 0, total: 0))
            return ScanResult(
                totalScanned: 0,
                junkItems: [],
                similarGroups: [],
                durationSeconds: 0,
                cachedHitsCount: 0,
                newlyAnalyzedCount: 0,
                reclusteredFromCache: false,
                allScannedPhotos: [],
                personClusters: []
            )
        }

        let effectiveConcurrency = max(1, min(6, options.maxConcurrency))

        progress(ScanProgress(phase: "Đang lọc ảnh chụp màn hình & video...", completed: 0, total: items.count))

        var junkItems: [JunkItem] = []
        var photoCandidates: [PhotoItem] = []
        var nonCandidateUpdatedByID: [String: PhotoItem] = [:]
        photoCandidates.reserveCapacity(items.count)

        for var item in items {
            if Task.isCancelled {
                return ScanResult(
                    totalScanned: items.count,
                    junkItems: junkItems,
                    similarGroups: [],
                    durationSeconds: Date().timeIntervalSince(startTime),
                    allScannedPhotos: items
                )
            }

            if item.isScreenshot {
                if item.categories.isEmpty {
                    item.categories = [.documentsText]
                }
                nonCandidateUpdatedByID[item.id] = item
                junkItems.append(
                    JunkItem(
                        photo: item,
                        category: .screenshot,
                        reason: "Ảnh chụp màn hình"
                    )
                )
            } else if item.isVideo {
                if item.categories.isEmpty {
                    item.categories = [.video]
                }
                nonCandidateUpdatedByID[item.id] = item
                if item.estimatedFileSize >= Self.largeVideoSizeThresholdBytes ||
                    item.duration >= Self.largeVideoDurationThresholdSeconds {
                    junkItems.append(
                        JunkItem(
                            photo: item,
                            category: .largeVideo,
                            reason: Self.formatLargeVideoReason(sizeBytes: item.estimatedFileSize, duration: item.duration)
                        )
                    )
                }
            } else {
                photoCandidates.append(item)
            }
        }

        // MARK: Stage 1 — Incremental Lightweight Pass (299×299, FeaturePrint + Aesthetics + Classify + FaceRectangles)
        let totalCandidates = photoCandidates.count
        var analyzedByID: [String: PhotoItem] = [:]
        var stage1StatsByID: [String: ImageStats] = [:]
        var featurePrintsByID: [String: SendableFeaturePrint] = [:]
        var cachedEntryByID: [String: CachedPhotoAnalysis] = [:]
        var faceCropsByAssetID: [String: [FaceCropRecord]] = [:]
        analyzedByID.reserveCapacity(totalCandidates)
        stage1StatsByID.reserveCapacity(totalCandidates)
        featurePrintsByID.reserveCapacity(totalCandidates)
        cachedEntryByID.reserveCapacity(totalCandidates)

        var stage1Misses: [PhotoItem] = []
        stage1Misses.reserveCapacity(totalCandidates)
        var cachedHitsCount = 0
        var newlyAnalyzedCount = 0

        if totalCandidates > 0 && !Task.isCancelled {
            let loadedCache: [String: CachedPhotoAnalysis]
            if let cache {
                loadedCache = await cache.loadEntries(for: photoCandidates.map(\.id))
            } else {
                loadedCache = [:]
            }

            for photo in photoCandidates {
                if let entry = loadedCache[photo.id],
                   entry.cacheVersion == Self.currentCacheVersion,
                   entry.stage1Done,
                   Self.modificationTimestampsMatch(entry.modificationTimestamp, photo.modificationDate) {
                    var reconstructedFeaturePrint: SendableFeaturePrint?
                    if let fpData = entry.featurePrintData {
                        if let obs = Self.unarchiveFeaturePrint(fpData) {
                            reconstructedFeaturePrint = SendableFeaturePrint(observation: obs)
                        } else {
                            stage1Misses.append(photo)
                            continue
                        }
                    }

                    let stats = ImageStats(
                        laplacianVariance: entry.laplacianVariance,
                        meanLuma: entry.meanLuma,
                        lumaStdDev: entry.lumaStdDev
                    )

                    var hydratedPhoto = photo
                    hydratedPhoto.qualityScore = entry.qualityScore
                    hydratedPhoto.aestheticScore = entry.aestheticScore
                    hydratedPhoto.faceQualityScore = entry.faceQualityScore
                    hydratedPhoto.hasFaces = entry.hasFaces
                    hydratedPhoto.scoreBreakdown = entry.scoreBreakdown
                    hydratedPhoto.categories = entry.categories.isEmpty ? [.other] : entry.categories
                    hydratedPhoto.ocrText = entry.ocrText
                    hydratedPhoto.rawLabels = entry.rawLabels

                    analyzedByID[photo.id] = hydratedPhoto
                    stage1StatsByID[photo.id] = stats
                    cachedEntryByID[photo.id] = entry
                    if !entry.faceCrops.isEmpty {
                        faceCropsByAssetID[photo.id] = entry.faceCrops
                    }
                    if let fp = reconstructedFeaturePrint {
                        featurePrintsByID[photo.id] = fp
                    }
                    if let junk = Self.classifyLowQualityJunk(
                        photo: hydratedPhoto,
                        isUtility: entry.isUtility,
                        aestheticScore: entry.aestheticScore,
                        stats: stats
                    ) {
                        junkItems.append(junk)
                    }

                    cachedHitsCount += 1
                } else {
                    stage1Misses.append(photo)
                }
            }

            let missCount = stage1Misses.count
            if missCount == 0 && cachedHitsCount > 0 {
                progress(
                    ScanProgress(
                        phase: "Đang gom nhóm tức thì từ bộ nhớ đệm...",
                        completed: cachedHitsCount,
                        total: cachedHitsCount
                    )
                )
            } else if missCount > 0 {
                let stage1Phase: String
                if cachedHitsCount > 0 {
                    stage1Phase = "Đã nạp \(cachedHitsCount) ảnh từ cache · Đang quét \(missCount) ảnh mới..."
                } else {
                    stage1Phase = "Đang quét nhanh chất lượng, phân loại & vân tay ảnh..."
                }
                progress(ScanProgress(phase: stage1Phase, completed: 0, total: missCount))

                var completedMisses = 0
                var pendingCacheBatch: [CachedPhotoAnalysis] = []
                pendingCacheBatch.reserveCapacity(Self.cacheFlushBatchSize)

                await withTaskGroup(of: Stage1PhotoOutcome?.self) { group in
                    var nextIndex = 0

                    func enqueueNext() {
                        guard nextIndex < missCount, !Task.isCancelled else { return }
                        let photo = stage1Misses[nextIndex]
                        nextIndex += 1
                        group.addTask {
                            if Task.isCancelled { return nil }
                            let cgImage = await imageLoader(photo.id, Self.stage1ImageSize)
                            if Task.isCancelled { return nil }
                            return await Self.analyzeStage1Photo(
                                photo,
                                cgImage: cgImage,
                                imageLoader: imageLoader
                            )
                        }
                    }

                    for _ in 0..<min(effectiveConcurrency, missCount) {
                        enqueueNext()
                    }

                    while let outcome = await group.next() {
                        completedMisses += 1
                        if let outcome {
                            newlyAnalyzedCount += 1
                            analyzedByID[outcome.item.id] = outcome.item
                            if let stats = outcome.stats {
                                stage1StatsByID[outcome.item.id] = stats
                            }
                            if let fp = outcome.featurePrint {
                                featurePrintsByID[outcome.item.id] = fp
                            }
                            if !outcome.faceCrops.isEmpty {
                                faceCropsByAssetID[outcome.item.id] = outcome.faceCrops
                            }
                            if let junk = outcome.junkItem {
                                junkItems.append(junk)
                            }
                            if let entry = outcome.cachedEntry {
                                cachedEntryByID[outcome.item.id] = entry
                                if cache != nil {
                                    pendingCacheBatch.append(entry)
                                    if pendingCacheBatch.count >= Self.cacheFlushBatchSize {
                                        let batchToFlush = pendingCacheBatch
                                        pendingCacheBatch.removeAll(keepingCapacity: true)
                                        await cache?.upsertEntries(batchToFlush)
                                    }
                                }
                            }
                        }

                        if completedMisses == missCount || completedMisses % 5 == 0 || missCount <= 20 {
                            progress(
                                ScanProgress(
                                    phase: stage1Phase,
                                    completed: completedMisses,
                                    total: missCount
                                )
                            )
                        }

                        if !Task.isCancelled {
                            enqueueNext()
                        }
                    }
                }

                // Always flush remaining newly scanned Stage 1 entries (even on cancellation)
                if !pendingCacheBatch.isEmpty {
                    await cache?.upsertEntries(pendingCacheBatch)
                    pendingCacheBatch.removeAll(keepingCapacity: false)
                }
            }
        }

        if Task.isCancelled {
            featurePrintsByID.removeAll(keepingCapacity: false)
            cachedEntryByID.removeAll(keepingCapacity: false)
            faceCropsByAssetID.removeAll(keepingCapacity: false)
            let mergedPhotos = Self.assembleAllScannedPhotos(
                originalItems: items,
                analyzedByID: analyzedByID,
                nonCandidateUpdatedByID: nonCandidateUpdatedByID
            )
            return ScanResult(
                totalScanned: items.count,
                junkItems: junkItems,
                similarGroups: [],
                durationSeconds: Date().timeIntervalSince(startTime),
                cachedHitsCount: cachedHitsCount,
                newlyAnalyzedCount: newlyAnalyzedCount,
                reclusteredFromCache: newlyAnalyzedCount == 0 && cachedHitsCount > 0,
                allScannedPhotos: mergedPhotos,
                personClusters: []
            )
        }

        // MARK: Clustering Pass (Same-window burst chains + optional Cross-Day Duplicates)
        progress(ScanProgress(phase: "Đang gom nhóm ảnh tương tự...", completed: 0, total: max(1, featurePrintsByID.count)))

        let clusterablePhotos = photoCandidates
            .compactMap { analyzedByID[$0.id] }
            .filter { featurePrintsByID[$0.id] != nil }
            .sorted { lhs, rhs in
                switch (lhs.creationDate, rhs.creationDate) {
                case let (l?, r?):
                    if l != r { return l < r }
                    return lhs.id < rhs.id
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.id < rhs.id
                }
            }

        let orderedIDs = clusterablePhotos.map(\.id)
        var datesByID: [String: Date?] = [:]
        var aspectRatiosByID: [String: Double] = [:]
        datesByID.reserveCapacity(clusterablePhotos.count)
        aspectRatiosByID.reserveCapacity(clusterablePhotos.count)
        for photo in clusterablePhotos {
            datesByID[photo.id] = photo.creationDate
            if photo.pixelWidth > 0 && photo.pixelHeight > 0 {
                aspectRatiosByID[photo.id] = Double(photo.pixelWidth) / Double(photo.pixelHeight)
            }
        }

        let computeFeatureDistance: (String, String) -> Float? = { idA, idB in
            guard let fpA = featurePrintsByID[idA],
                  let fpB = featurePrintsByID[idB] else {
                return nil
            }
            return autoreleasepool {
                var distance: Float = .greatestFiniteMagnitude
                do {
                    try fpA.observation.computeDistance(&distance, to: fpB.observation)
                    return distance
                } catch {
                    return nil
                }
            }
        }

        var rawClusters = Self.clusterByDistance(
            ids: orderedIDs,
            dates: datesByID,
            distances: computeFeatureDistance,
            threshold: options.similarityThreshold,
            maxTimeGapSeconds: self.maxTimeGapSeconds,
            aspectRatios: aspectRatiosByID
        )

        if options.includeCrossDayDuplicates && !Task.isCancelled && orderedIDs.count >= 2 {
            let strictThreshold = min(0.18, options.similarityThreshold * 0.55)
            rawClusters = Self.mergeCrossDayDuplicates(
                orderedIDs: orderedIDs,
                initialClusters: rawClusters,
                photosByID: analyzedByID,
                distances: computeFeatureDistance,
                strictThreshold: strictThreshold
            )
        }

        // MARK: Offline People Clustering (Pass 1 strict core + Pass 2 Same-Session Outfit/Angle Merge)
        // Run right before dropping featurePrintsByID so Pass 2 reuses cached photo prints at zero extra Vision/RAM cost.
        let personClusters: [PersonCluster]
        if !faceCropsByAssetID.isEmpty && !Task.isCancelled {
            let savedNames = await cache?.loadPersonNames() ?? [:]
            personClusters = Self.clusterFaceCrops(
                cropsByAssetID: faceCropsByAssetID,
                threshold: Self.defaultFaceClusterThreshold,
                minPhotosPerPerson: 2,
                savedNames: savedNames,
                photoDates: datesByID,
                photoDistances: computeFeatureDistance
            )
        } else {
            personClusters = []
        }

        // Immediately drop feature prints & face crops to free RAM before Stage 2 deep analysis
        featurePrintsByID.removeAll(keepingCapacity: false)
        faceCropsByAssetID.removeAll(keepingCapacity: false)

        if Task.isCancelled {
            cachedEntryByID.removeAll(keepingCapacity: false)
            let mergedPhotos = Self.assembleAllScannedPhotos(
                originalItems: items,
                analyzedByID: analyzedByID,
                nonCandidateUpdatedByID: nonCandidateUpdatedByID
            )
            return ScanResult(
                totalScanned: items.count,
                junkItems: junkItems,
                similarGroups: [],
                durationSeconds: Date().timeIntervalSince(startTime),
                cachedHitsCount: cachedHitsCount,
                newlyAnalyzedCount: newlyAnalyzedCount,
                reclusteredFromCache: newlyAnalyzedCount == 0 && cachedHitsCount > 0,
                allScannedPhotos: mergedPhotos,
                personClusters: personClusters
            )
        }

        // MARK: Stage 2 — Incremental Deep Portrait & Sharpness Pass (ONLY for grouped photos with stage2Done == false)
        let groupedIDs: [String] = {
            var seen = Set<String>()
            var ordered: [String] = []
            for cluster in rawClusters {
                for id in cluster where seen.insert(id).inserted {
                    ordered.append(id)
                }
            }
            return ordered
        }()

        let stage2MissIDs = groupedIDs.filter { id in
            guard let existing = cachedEntryByID[id] else { return true }
            return !(existing.cacheVersion == Self.currentCacheVersion && existing.stage2Done)
        }

        // Retain cached Stage 1 entries ONLY for stage2MissIDs (to preserve featurePrintData/categories/faceCrops), drop the rest
        var stage2CacheContextByID: [String: CachedPhotoAnalysis] = [:]
        stage2CacheContextByID.reserveCapacity(stage2MissIDs.count)
        for id in stage2MissIDs {
            if let existing = cachedEntryByID[id] {
                stage2CacheContextByID[id] = existing
            }
        }
        cachedEntryByID.removeAll(keepingCapacity: false)

        if !stage2MissIDs.isEmpty && !Task.isCancelled {
            progress(
                ScanProgress(
                    phase: "Đang soi kỹ khuôn mặt & độ mở mắt trong các nhóm trùng...",
                    completed: 0,
                    total: stage2MissIDs.count
                )
            )

            let stage1Snapshots = analyzedByID
            let statsSnapshots = stage1StatsByID
            let cacheContexts = stage2CacheContextByID
            var stage2Completed = 0
            var pendingStage2Batch: [CachedPhotoAnalysis] = []
            pendingStage2Batch.reserveCapacity(Self.cacheFlushBatchSize)

            await withTaskGroup(of: Stage2PhotoOutcome?.self) { group in
                var nextIndex = 0

                func enqueueNext() {
                    guard nextIndex < stage2MissIDs.count, !Task.isCancelled else { return }
                    let id = stage2MissIDs[nextIndex]
                    nextIndex += 1
                    guard let basePhoto = stage1Snapshots[id] else { return }
                    let fallbackStats = statsSnapshots[id]
                    let existingCache = cacheContexts[id]

                    group.addTask {
                        if Task.isCancelled { return nil }
                        let cgImage = await imageLoader(id, Self.stage2ImageSize)
                        if Task.isCancelled { return nil }
                        return Self.analyzeStage2Portrait(
                            basePhoto,
                            cgImage: cgImage,
                            fallbackStats: fallbackStats,
                            existingCacheEntry: existingCache
                        )
                    }
                }

                for _ in 0..<min(effectiveConcurrency, stage2MissIDs.count) {
                    enqueueNext()
                }

                while let outcome = await group.next() {
                    stage2Completed += 1
                    if let outcome {
                        analyzedByID[outcome.item.id] = outcome.item
                        if let entry = outcome.cachedEntry, cache != nil {
                            pendingStage2Batch.append(entry)
                            if pendingStage2Batch.count >= Self.cacheFlushBatchSize {
                                let batchToFlush = pendingStage2Batch
                                pendingStage2Batch.removeAll(keepingCapacity: true)
                                await cache?.upsertEntries(batchToFlush)
                            }
                        }
                    }

                    if stage2Completed == stage2MissIDs.count || stage2Completed % 3 == 0 || stage2MissIDs.count <= 20 {
                        progress(
                            ScanProgress(
                                phase: "Đang soi kỹ khuôn mặt & độ mở mắt trong các nhóm trùng...",
                                completed: stage2Completed,
                                total: stage2MissIDs.count
                            )
                        )
                    }

                    if !Task.isCancelled {
                        enqueueNext()
                    }
                }
            }

            if !pendingStage2Batch.isEmpty {
                await cache?.upsertEntries(pendingStage2Batch)
                pendingStage2Batch.removeAll(keepingCapacity: false)
            }
        }

        var similarGroups: [SimilarGroup] = []
        similarGroups.reserveCapacity(rawClusters.count)

        for clusterIDs in rawClusters {
            if Task.isCancelled { break }
            let groupItems = clusterIDs.compactMap { analyzedByID[$0] }
            guard groupItems.count >= 2 else { continue }
            let bestID = Self.selectBestPhotoID(in: groupItems)
            let captureDate = groupItems.compactMap(\.creationDate).min()
            similarGroups.append(
                SimilarGroup(
                    items: groupItems,
                    recommendedKeepID: bestID,
                    captureDate: captureDate
                )
            )
        }

        similarGroups.sort { lhs, rhs in
            switch (lhs.captureDate, rhs.captureDate) {
            case let (l?, r?): return l > r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.items.count > rhs.items.count
            }
        }

        let allScannedPhotos = Self.assembleAllScannedPhotos(
            originalItems: items,
            analyzedByID: analyzedByID,
            nonCandidateUpdatedByID: nonCandidateUpdatedByID
        )

        // Parallel lightweight OCR + face/people classification pass on screenshots
        // (cached via "shot_v2" marker; skips cleanly if imageLoader returns nil)
        let screenshotPhotos = allScannedPhotos.filter { $0.isScreenshot }
        var finalScannedPhotos = allScannedPhotos
        if !screenshotPhotos.isEmpty && !Task.isCancelled {
            let screenshotCache = await cache?.loadEntries(for: screenshotPhotos.map(\.id)) ?? [:]
            struct ScreenshotHydration: Sendable {
                let id: String
                let ocrText: String?
                let hasFaces: Bool
                let categories: [PhotoCategory]
                let rawLabels: [String]
                let scoreBreakdown: PhotoScoreBreakdown?
                let cacheEntry: CachedPhotoAnalysis?
            }

            let totalShots = screenshotPhotos.count
            var hydratedByID: [String: ScreenshotHydration] = [:]
            hydratedByID.reserveCapacity(totalShots)
            var shotsToAnalyze: [(shot: PhotoItem, existingEntry: CachedPhotoAnalysis?)] = []

            for shot in screenshotPhotos {
                if let entry = screenshotCache[shot.id],
                   entry.cacheVersion == Self.currentCacheVersion,
                   entry.stage1Done,
                   Self.modificationTimestampsMatch(entry.modificationTimestamp, shot.modificationDate) {
                    if entry.rawLabels.contains("shot_v2") {
                        hydratedByID[shot.id] = ScreenshotHydration(
                            id: shot.id,
                            ocrText: entry.ocrText,
                            hasFaces: entry.hasFaces,
                            categories: entry.categories.isEmpty ? [.documentsText] : entry.categories,
                            rawLabels: entry.rawLabels,
                            scoreBreakdown: entry.scoreBreakdown,
                            cacheEntry: nil
                        )
                        continue
                    }
                    shotsToAnalyze.append((shot: shot, existingEntry: entry))
                } else {
                    shotsToAnalyze.append((shot: shot, existingEntry: nil))
                }
            }

            if !shotsToAnalyze.isEmpty && !Task.isCancelled {
                let analyzeCount = shotsToAnalyze.count
                let shotPhase = "Đang đọc chữ (OCR) & phân loại ảnh chụp màn hình..."
                progress(ScanProgress(phase: shotPhase, completed: 0, total: analyzeCount))

                var completedShots = 0
                var pendingShotCache: [CachedPhotoAnalysis] = []
                pendingShotCache.reserveCapacity(Self.cacheFlushBatchSize)

                await withTaskGroup(of: ScreenshotHydration?.self) { group in
                    var nextIdx = 0

                    func enqueueNextShot() {
                        guard nextIdx < analyzeCount, !Task.isCancelled else { return }
                        let work = shotsToAnalyze[nextIdx]
                        nextIdx += 1
                        group.addTask {
                            if Task.isCancelled { return nil }
                            guard let cgImage = await imageLoader(work.shot.id, Self.stage2ImageSize) else {
                                return nil
                            }
                            if Task.isCancelled { return nil }

                            return autoreleasepool {
                                let existingOCR = work.existingEntry?.ocrText
                                let ocrText = existingOCR ?? Self.extractOCRText(from: cgImage)

                                let faceReq = VNDetectFaceRectanglesRequest()
                                let classifyReq = VNClassifyImageRequest()
                                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                                do {
                                    try handler.perform([faceReq, classifyReq])
                                } catch {
                                    try? handler.perform([faceReq])
                                    try? handler.perform([classifyReq])
                                }

                                let faceCount = faceReq.results?.count ?? 0
                                let rawObs = (classifyReq.results ?? []).sorted { $0.confidence > $1.confidence }
                                let rawPairs: [(identifier: String, confidence: Float)] = rawObs.map { ($0.identifier, $0.confidence) }
                                let topRawLabels = rawObs.filter { $0.confidence >= 0.20 }.prefix(12).map(\.identifier)
                                let combinedLabels = Array(Set(["screenshot", "shot_v2"] + topRawLabels)).sorted()

                                let hasFaces = faceCount > 0
                                var cats = Self.mapClassificationLabels(
                                    rawPairs,
                                    hasFaces: hasFaces,
                                    isVideo: false
                                ).filter { $0 != .other }
                                if !cats.contains(.documentsText) {
                                    cats.append(.documentsText)
                                }
                                if hasFaces && !cats.contains(.people) {
                                    cats.insert(.people, at: 0)
                                }

                                let breakdown = PhotoScoreBreakdown(
                                    aestheticNorm: 0.0,
                                    sharpnessNorm: 0.0,
                                    faceCount: faceCount,
                                    resolutionNorm: 0.0
                                )

                                let cacheEntry = CachedPhotoAnalysis(
                                    assetID: work.shot.id,
                                    cacheVersion: Self.currentCacheVersion,
                                    modificationTimestamp: work.shot.modificationDate?.timeIntervalSince1970,
                                    stage1Done: true,
                                    stage2Done: true,
                                    hasFaces: hasFaces,
                                    scoreBreakdown: breakdown,
                                    categories: cats,
                                    ocrText: ocrText,
                                    rawLabels: combinedLabels
                                )

                                return ScreenshotHydration(
                                    id: work.shot.id,
                                    ocrText: ocrText,
                                    hasFaces: hasFaces,
                                    categories: cats,
                                    rawLabels: combinedLabels,
                                    scoreBreakdown: breakdown,
                                    cacheEntry: cacheEntry
                                )
                            }
                        }
                    }

                    for _ in 0..<min(effectiveConcurrency, analyzeCount) {
                        enqueueNextShot()
                    }

                    while let outcome = await group.next() {
                        completedShots += 1
                        if let outcome {
                            hydratedByID[outcome.id] = outcome
                            if let entry = outcome.cacheEntry, cache != nil {
                                pendingShotCache.append(entry)
                                if pendingShotCache.count >= Self.cacheFlushBatchSize {
                                    let batch = pendingShotCache
                                    pendingShotCache.removeAll(keepingCapacity: true)
                                    await cache?.upsertEntries(batch)
                                }
                            }
                        }

                        if completedShots == analyzeCount || completedShots % 5 == 0 || analyzeCount <= 20 {
                            progress(ScanProgress(phase: shotPhase, completed: completedShots, total: analyzeCount))
                        }
                        if !Task.isCancelled {
                            enqueueNextShot()
                        }
                    }
                }

                if !pendingShotCache.isEmpty {
                    await cache?.upsertEntries(pendingShotCache)
                }
            }

            if !hydratedByID.isEmpty {
                finalScannedPhotos = allScannedPhotos.map { item in
                    guard let hydrated = hydratedByID[item.id] else { return item }
                    var copy = item
                    copy.ocrText = hydrated.ocrText
                    copy.hasFaces = hydrated.hasFaces
                    copy.categories = hydrated.categories
                    copy.rawLabels = hydrated.rawLabels
                    copy.scoreBreakdown = hydrated.scoreBreakdown
                    return copy
                }

                junkItems = junkItems.map { junk in
                    guard junk.category == .screenshot, let hydrated = hydratedByID[junk.id] else { return junk }
                    var updatedPhoto = junk.photo
                    updatedPhoto.ocrText = hydrated.ocrText
                    updatedPhoto.hasFaces = hydrated.hasFaces
                    updatedPhoto.categories = hydrated.categories
                    updatedPhoto.rawLabels = hydrated.rawLabels
                    updatedPhoto.scoreBreakdown = hydrated.scoreBreakdown
                    return JunkItem(photo: updatedPhoto, category: junk.category, reason: junk.reason)
                }
            }
        }

        progress(ScanProgress(phase: "Hoàn tất", completed: items.count, total: items.count))

        return ScanResult(
            totalScanned: items.count,
            junkItems: junkItems,
            similarGroups: similarGroups,
            durationSeconds: Date().timeIntervalSince(startTime),
            cachedHitsCount: cachedHitsCount,
            newlyAnalyzedCount: newlyAnalyzedCount,
            reclusteredFromCache: newlyAnalyzedCount == 0 && cachedHitsCount > 0,
            allScannedPhotos: finalScannedPhotos,
            personClusters: personClusters
        )
    }

    // MARK: - Instant Reverse Visual Search (< 0.02s from Cached Feature Prints)

    public func findSimilarPhotos(
        to queryImage: CGImage,
        candidates: [PhotoItem],
        maxDistance: Float = 0.70,
        maxResults: Int = 120
    ) async -> [VisualSearchMatch] {
        guard !candidates.isEmpty, !Task.isCancelled else { return [] }
        guard let queryObservation = Self.computeFeaturePrint(for: queryImage) else {
            return []
        }

        let cachedPrints = await cache?.loadAllFeaturePrints() ?? [:]
        guard !cachedPrints.isEmpty, !Task.isCancelled else { return [] }

        return matchFeaturePrints(
            queryObservation: queryObservation,
            candidates: candidates,
            cachedPrints: cachedPrints,
            excludingAssetID: nil,
            maxDistance: maxDistance,
            maxResults: maxResults
        )
    }

    public func findSimilarPhotos(
        toAssetID: String,
        candidates: [PhotoItem],
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?,
        maxDistance: Float = 0.70,
        maxResults: Int = 120
    ) async -> [VisualSearchMatch] {
        guard !candidates.isEmpty, !Task.isCancelled else { return [] }
        let cachedPrints = await cache?.loadAllFeaturePrints() ?? [:]
        guard !Task.isCancelled else { return [] }

        let queryObservation: SendableFeaturePrint?
        if let cachedData = cachedPrints[toAssetID],
           let obs = cachedFeaturePrintObservation(for: toAssetID, data: cachedData) {
            queryObservation = obs
        } else if let cgImage = await imageLoader(toAssetID, Self.stage1ImageSize) {
            queryObservation = Self.computeFeaturePrint(for: cgImage)
        } else {
            queryObservation = nil
        }

        guard let queryObservation, !Task.isCancelled else { return [] }

        return matchFeaturePrints(
            queryObservation: queryObservation,
            candidates: candidates,
            cachedPrints: cachedPrints,
            excludingAssetID: toAssetID,
            maxDistance: maxDistance,
            maxResults: maxResults
        )
    }

    private func cachedFeaturePrintObservation(for assetID: String, data: Data) -> SendableFeaturePrint? {
        if let hit = parsedFeaturePrintCache.withLock({ $0[assetID] }), hit.data == data {
            return hit.obs
        }
        guard let obs = Self.unarchiveFeaturePrint(data) else { return nil }
        let wrapped = SendableFeaturePrint(observation: obs)
        parsedFeaturePrintCache.withLock { cache in
            if cache.count > 6000 {
                cache.removeAll(keepingCapacity: true)
            }
            cache[assetID] = (data: data, obs: wrapped)
        }
        return wrapped
    }

    public static func similarityPercent(for distance: Float) -> Int {
        let clamped = min(Double(max(0, distance)) / 1.4, 1.0)
        return max(0, min(100, Int(((1.0 - clamped) * 100.0).rounded())))
    }

    public static func similarityPercent(forFaceDistance distance: Float, embeddingVersion: Int = 2) -> Int {
        if embeddingVersion == 2 {
            // CoreML 512-D ArcFace cosine distance = 1.0 - cosSim -> true cosine similarity %
            return max(0, min(100, Int(((1.0 - Double(max(0, distance))) * 100.0).rounded())))
        }
        return similarityPercent(for: distance)
    }

    private static func makeFaceRepresentation(from record: FaceCropRecord) -> FaceEmbeddingRepresentation? {
        if record.embeddingVersion == 2 {
            guard record.featurePrintData.count == FaceIdentityService.embeddingDimension * MemoryLayout<Float>.size else {
                return nil
            }
            return .coreML512D(record.featurePrintData)
        }
        guard let obs = Self.unarchiveFeaturePrint(record.featurePrintData) else {
            return nil
        }
        return .visionFeaturePrint(SendableFeaturePrint(observation: obs))
    }

    private static func faceRepresentationDistance(
        _ lhs: FaceEmbeddingRepresentation,
        _ rhs: FaceEmbeddingRepresentation
    ) -> Float? {
        switch (lhs, rhs) {
        case let (.coreML512D(dataA), .coreML512D(dataB)):
            return FaceIdentityService.cosineDistance(dataA, dataB)
        case let (.visionFeaturePrint(obsA), .visionFeaturePrint(obsB)):
            return autoreleasepool {
                var dist: Float = .greatestFiniteMagnitude
                do {
                    try obsA.observation.computeDistance(&dist, to: obsB.observation)
                    return dist
                } catch {
                    return nil
                }
            }
        default:
            // Never cross-compare legacy VNFeaturePrint (v1) against CoreML 512-D ArcFace (v2)
            return nil
        }
    }

    private static func computeFeaturePrint(for cgImage: CGImage) -> SendableFeaturePrint? {
        autoreleasepool {
            let request = VNGenerateImageFeaturePrintRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
                guard let obs = request.results?.first as? VNFeaturePrintObservation else {
                    return nil
                }
                return SendableFeaturePrint(observation: obs)
            } catch {
                return nil
            }
        }
    }

    private func matchFeaturePrints(
        queryObservation: SendableFeaturePrint,
        candidates: [PhotoItem],
        cachedPrints: [String: Data],
        excludingAssetID: String?,
        maxDistance: Float,
        maxResults: Int
    ) -> [VisualSearchMatch] {
        var matches: [VisualSearchMatch] = []
        matches.reserveCapacity(min(candidates.count, max(16, maxResults)))

        for candidate in candidates {
            if Task.isCancelled { return [] }
            if candidate.id == excludingAssetID || candidate.isVideo { continue }
            guard let printData = cachedPrints[candidate.id] else { continue }
            guard let candidateObs = cachedFeaturePrintObservation(for: candidate.id, data: printData) else { continue }

            let computedDistance: Float? = autoreleasepool {
                var dist: Float = .greatestFiniteMagnitude
                do {
                    try queryObservation.observation.computeDistance(&dist, to: candidateObs.observation)
                    return dist
                } catch {
                    return nil
                }
            }

            if let dist = computedDistance, dist <= maxDistance {
                matches.append(
                    VisualSearchMatch(
                        photo: candidate,
                        distance: dist,
                        similarityPercent: Self.similarityPercent(for: dist)
                    )
                )
            }
        }

        matches.sort { lhs, rhs in
            if lhs.distance != rhs.distance {
                return lhs.distance < rhs.distance
            }
            return lhs.id < rhs.id
        }

        let limit = max(1, maxResults)
        return matches.count > limit ? Array(matches.prefix(limit)) : matches
    }

    /// Resolves a saved `FaceSeed` to the matching crop index inside `crops` by bounding-box IoU / L1 proximity
    /// rather than raw `faceIndex` (so v6 -> v7 face re-extraction never binds a saved seed to the wrong person).
    public static func resolveMatchingFaceIndex(
        for targetBox: CGRect,
        fallbackIndex: Int,
        in crops: [FaceCropRecord]
    ) -> Int? {
        guard !crops.isEmpty else { return nil }

        var bestIndex: Int?
        var bestIoU: CGFloat = -1
        var bestL1: CGFloat = .greatestFiniteMagnitude

        for (index, record) in crops.enumerated() {
            let box = record.boundingBox
            let intersection = targetBox.intersection(box)
            let interArea = intersection.isNull ? 0 : (intersection.width * intersection.height)
            let unionArea = (targetBox.width * targetBox.height) + (box.width * box.height) - interArea
            let iou: CGFloat = unionArea > 1e-6 ? (interArea / unionArea) : 0
            let l1 = abs(targetBox.origin.x - box.origin.x)
                + abs(targetBox.origin.y - box.origin.y)
                + abs(targetBox.width - box.width)
                + abs(targetBox.height - box.height)

            if iou > bestIoU + 1e-4 || (abs(iou - bestIoU) <= 1e-4 && l1 < bestL1) {
                bestIoU = iou
                bestL1 = l1
                bestIndex = index
            }
        }

        if let bestIndex, (bestIoU >= 0.20 || bestL1 < 0.25) {
            return bestIndex
        }
        if fallbackIndex >= 0 && fallbackIndex < crops.count {
            return fallbackIndex
        }
        return nil
    }

    // MARK: - Interactive Multi-Seed People Matching (< 0.02s via vDSP over SQLite Face Embeddings)

    public func matchPhotosForFaceSeeds(
        seedFaces: [FaceSeed],
        negativeSeeds: [FaceSeed] = [],
        candidates: [PhotoItem],
        excludedAssetIDs: Set<String> = [],
        includedAssetIDs: Set<String> = [],
        threshold: Float = 0.48,
        soloFaceOnly: Bool = false
    ) async -> [VisualSearchMatch] {
        guard !candidates.isEmpty, !Task.isCancelled else { return [] }
        guard !seedFaces.isEmpty || !includedAssetIDs.isEmpty else { return [] }

        let allFaceCrops = await cache?.loadAllFaceCrops() ?? [:]
        guard !Task.isCancelled else { return [] }

        let candidateByID = Dictionary(
            candidates.filter { !$0.isVideo }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var seedSamples: [FaceSample] = []
        var negativeSamples: [FaceSample] = []
        var allSamples: [FaceSample] = []
        var loadedSampleKeys = Set<String>()
        var representations: [FaceSample: FaceEmbeddingRepresentation] = [:]
        var hasCoreMLSeed = false

        autoreleasepool {
            func registerSample(assetID: String, faceIndex: Int, record: FaceCropRecord, addToAll: Bool) -> FaceSample {
                let sample = FaceSample(
                    assetID: assetID,
                    faceIndex: faceIndex,
                    boundingBox: record.boundingBox
                )
                let key = "\(assetID)#\(faceIndex)"
                if addToAll && loadedSampleKeys.insert(key).inserted {
                    allSamples.append(sample)
                }
                if representations[sample] == nil,
                   let rep = Self.makeFaceRepresentation(from: record) {
                    representations[sample] = rep
                }
                return sample
            }

            // Register positive seeds (resolved by bounding-box IoU, NEVER raw index shift!) + co-occurring faces
            for seed in seedFaces {
                if Task.isCancelled { return }
                if let crops = allFaceCrops[seed.assetID], !crops.isEmpty {
                    let resolvedIndex = Self.resolveMatchingFaceIndex(
                        for: seed.cgRect,
                        fallbackIndex: seed.faceIndex,
                        in: crops
                    )
                    var resolvedSample: FaceSample?
                    for (idx, record) in crops.enumerated() {
                        let registered = registerSample(assetID: seed.assetID, faceIndex: idx, record: record, addToAll: true)
                        if idx == resolvedIndex {
                            resolvedSample = registered
                            if record.embeddingVersion == 2 { hasCoreMLSeed = true }
                        }
                    }
                    if let resolvedSample {
                        seedSamples.append(resolvedSample)
                    } else {
                        seedSamples.append(
                            FaceSample(assetID: seed.assetID, faceIndex: seed.faceIndex, boundingBox: seed.cgRect)
                        )
                    }
                } else {
                    seedSamples.append(
                        FaceSample(assetID: seed.assetID, faceIndex: seed.faceIndex, boundingBox: seed.cgRect)
                    )
                }
            }

            // Register explicit negative seeds (resolved by bounding-box IoU)
            for neg in negativeSeeds {
                if Task.isCancelled { return }
                if let crops = allFaceCrops[neg.assetID],
                   let resolvedIndex = Self.resolveMatchingFaceIndex(
                        for: neg.cgRect,
                        fallbackIndex: neg.faceIndex,
                        in: crops
                   ) {
                    let record = crops[resolvedIndex]
                    let sample = registerSample(assetID: neg.assetID, faceIndex: resolvedIndex, record: record, addToAll: false)
                    negativeSamples.append(sample)
                } else {
                    negativeSamples.append(
                        FaceSample(assetID: neg.assetID, faceIndex: neg.faceIndex, boundingBox: neg.cgRect)
                    )
                }
            }

            // Register all candidate photos' face crops
            for (assetID, _) in candidateByID {
                if Task.isCancelled { return }
                guard let crops = allFaceCrops[assetID], !crops.isEmpty else { continue }
                for (index, record) in crops.enumerated() {
                    _ = registerSample(assetID: assetID, faceIndex: index, record: record, addToAll: true)
                }
            }
        }

        guard !Task.isCancelled else { return [] }

        let matched = Self.matchFaceSeeds(
            seedIDs: seedSamples,
            negativeSeedIDs: negativeSamples,
            allSamples: allSamples,
            distances: { a, b in
                guard let repA = representations[a], let repB = representations[b] else { return nil }
                return Self.faceRepresentationDistance(repA, repB)
            },
            excludedAssetIDs: excludedAssetIDs,
            includedAssetIDs: includedAssetIDs,
            threshold: threshold,
            contrastiveMargin: Self.defaultContrastiveMargin,
            soloFaceOnly: soloFaceOnly
        )

        guard !Task.isCancelled else { return [] }

        let displayEmbeddingVersion = hasCoreMLSeed ? 2 : 1
        return matched.compactMap { entry in
            guard let photo = candidateByID[entry.assetID] else { return nil }
            return VisualSearchMatch(
                photo: photo,
                distance: entry.bestDistance,
                similarityPercent: Self.similarityPercent(
                    forFaceDistance: entry.bestDistance,
                    embeddingVersion: displayEmbeddingVersion
                )
            )
        }
    }

    /// Pure deterministic contrastive multi-seed face matching helper.
    /// - Computes `posDist = min distance(face, positiveSeeds)` and `negDist = min distance(face, allNegativeSeeds)`
    ///   where `allNegativeSeeds` merges explicit `negativeSeedIDs` + Auto-Hard-Negatives (any other face in the
    ///   same photo as a positive seed, guaranteed to be a different person).
    /// - Accepts a candidate face ONLY when `posDist <= threshold` AND (no negatives OR `posDist < negDist - contrastiveMargin`).
    /// - Respects `excludedAssetIDs` (highest priority), `includedAssetIDs` (distance 0), and `soloFaceOnly`.
    public static func matchFaceSeeds(
        seedIDs: [FaceSample],
        negativeSeedIDs: [FaceSample] = [],
        allSamples: [FaceSample],
        distances: (FaceSample, FaceSample) -> Float?,
        excludedAssetIDs: Set<String> = [],
        includedAssetIDs: Set<String> = [],
        threshold: Float = 0.48,
        contrastiveMargin: Float = VisionAnalyzerService.defaultContrastiveMargin,
        soloFaceOnly: Bool = false
    ) -> [(assetID: String, bestDistance: Float)] {
        var samplesByAsset: [String: [FaceSample]] = [:]
        var seenSampleKeys = Set<String>()
        for sample in allSamples {
            let key = "\(sample.assetID)#\(sample.faceIndex)"
            if seenSampleKeys.insert(key).inserted {
                samplesByAsset[sample.assetID, default: []].append(sample)
            }
        }
        for seed in seedIDs {
            let key = "\(seed.assetID)#\(seed.faceIndex)"
            if seenSampleKeys.insert(key).inserted {
                samplesByAsset[seed.assetID, default: []].append(seed)
            }
        }

        let positiveKeySet = Set(seedIDs.map { "\($0.assetID)#\($0.faceIndex)" })

        // Build effective negative prototypes = explicit negatives + Auto-Hard-Negatives from 2+ face seed photos
        var effectiveNegatives: [FaceSample] = []
        var negativeKeySet = Set<String>()

        func addNegative(_ sample: FaceSample) {
            let key = "\(sample.assetID)#\(sample.faceIndex)"
            guard !positiveKeySet.contains(key) else { return }
            if negativeKeySet.insert(key).inserted {
                effectiveNegatives.append(sample)
            }
        }

        for neg in negativeSeedIDs {
            addNegative(neg)
        }
        for seed in seedIDs {
            if let coFaces = samplesByAsset[seed.assetID], coFaces.count > 1 {
                for other in coFaces where other.faceIndex != seed.faceIndex {
                    addNegative(other)
                }
            }
        }

        func isBlockedBySoloRule(_ assetID: String) -> Bool {
            guard soloFaceOnly else { return false }
            return (samplesByAsset[assetID]?.count ?? 0) > 1
        }

        var bestDistanceByAsset: [String: Float] = [:]

        // Manual inclusions always match with distance 0 (unless excluded or blocked by soloFaceOnly)
        for assetID in includedAssetIDs where !excludedAssetIDs.contains(assetID) && !isBlockedBySoloRule(assetID) {
            bestDistanceByAsset[assetID] = 0.0
        }

        // Seed photos themselves match with distance 0 (unless excluded or blocked by soloFaceOnly)
        for seed in seedIDs where !excludedAssetIDs.contains(seed.assetID) && !isBlockedBySoloRule(seed.assetID) {
            bestDistanceByAsset[seed.assetID] = 0.0
        }

        if !seedIDs.isEmpty {
            for sample in allSamples {
                if Task.isCancelled { return [] }
                if excludedAssetIDs.contains(sample.assetID) { continue }
                if isBlockedBySoloRule(sample.assetID) { continue }

                let sampleKey = "\(sample.assetID)#\(sample.faceIndex)"
                let isExactPositiveSeed = positiveKeySet.contains(sampleKey)

                var minPosDist: Float = .greatestFiniteMagnitude
                for seed in seedIDs {
                    let dist: Float?
                    if sample.assetID == seed.assetID && sample.faceIndex == seed.faceIndex {
                        dist = 0.0
                    } else {
                        dist = distances(seed, sample) ?? distances(sample, seed)
                    }
                    if let dist, dist < minPosDist {
                        minPosDist = dist
                    }
                }

                guard minPosDist <= threshold else { continue }

                // Contrastive rejection against explicit & auto hard negatives
                if !isExactPositiveSeed && !effectiveNegatives.isEmpty {
                    var minNegDist: Float?
                    for neg in effectiveNegatives {
                        let dist: Float?
                        if sample.assetID == neg.assetID && sample.faceIndex == neg.faceIndex {
                            dist = 0.0
                        } else {
                            dist = distances(neg, sample) ?? distances(sample, neg)
                        }
                        if let dist {
                            if let cur = minNegDist {
                                if dist < cur { minNegDist = dist }
                            } else {
                                minNegDist = dist
                            }
                        }
                    }

                    if let negDist = minNegDist, !(minPosDist < negDist - contrastiveMargin) {
                        continue
                    }
                }

                if let existing = bestDistanceByAsset[sample.assetID] {
                    if minPosDist < existing {
                        bestDistanceByAsset[sample.assetID] = minPosDist
                    }
                } else {
                    bestDistanceByAsset[sample.assetID] = minPosDist
                }
            }
        }

        return bestDistanceByAsset
            .map { (assetID: $0.key, bestDistance: $0.value) }
            .sorted { lhs, rhs in
                if abs(lhs.bestDistance - rhs.bestDistance) > 1e-6 {
                    return lhs.bestDistance < rhs.bestDistance
                }
                return lhs.assetID < rhs.assetID
            }
    }

    // MARK: - OCR Live Text, Semantic Search & Storage Breakdown (v8)

    public func runOCR(for image: CGImage) -> String? {
        Self.extractOCRText(from: image)
    }

    public static func extractOCRText(from image: CGImage) -> String? {
        autoreleasepool {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .fast
            request.recognitionLanguages = ["vi-VN", "en-US"]
            request.usesLanguageCorrection = false

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return nil
            }

            let lines = (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard !lines.isEmpty else { return nil }

            let joined = lines.joined(separator: " ")
            if joined.count > Self.maxOCRTextLength {
                return String(joined.prefix(Self.maxOCRTextLength))
            }
            return joined
        }
    }

    private static let semanticSynonyms: [(phrase: String, terms: [String])] = [
        ("bien", ["beach", "ocean", "sea", "seashore", "coast", "coastline", "shore", "sand_beach", "sand_dune", "wave", "surf"]),
        ("hoang hon", ["sunset", "sunrise", "sunset_sunrise", "dusk", "twilight"]),
        ("ho boi", ["pool", "swimming_pool"]),
        ("song", ["river", "water_body"]),
        ("ho", ["lake", "pond", "water_body"]),
        ("cafe", ["coffee", "cafe", "espresso", "latte", "cappuccino", "beverage", "cup"]),
        ("ca phe", ["coffee", "cafe", "espresso", "latte", "cappuccino", "beverage", "cup"]),
        ("do an", ["food", "meal", "dish", "restaurant", "cuisine", "snack", "lunch", "dinner"]),
        ("banh", ["cake", "dessert", "bakery", "pastry", "bread"]),
        ("meo", ["cat", "kitten", "feline", "pet"]),
        ("cho", ["dog", "puppy", "canine", "pet"]),
        ("nui", ["mountain", "hill", "peak", "hiking", "landscape"]),
        ("hoa don", ["receipt", "invoice", "bill"]),
        ("hoa", ["flower", "blossom", "plant", "garden", "bouquet"]),
        ("tai lieu", ["document", "paper", "text", "book", "receipt", "slide", "screenshot", "handwriting"]),
        ("xe", ["car", "vehicle", "motorcycle", "automobile", "traffic", "street"]),
        ("dem", ["night", "evening", "cityscape", "neon"]),
        ("mua", ["rain", "umbrella", "wet", "storm"]),
        ("bau troi", ["sky", "cloud", "sunset", "sunrise"]),
        ("chan dung", ["portrait", "person", "people", "selfie", "face"]),
        ("du lich", ["travel", "landscape", "beach", "mountain", "scenery", "outdoor"])
    ]

    private static let personIndicatorLabelTokens: Set<String> = [
        "people", "person", "adult", "child", "teen", "human",
        "portrait", "selfie", "face", "crowd", "baby", "toddler", "man", "woman"
    ]

    public static func hasAnyPersonSignal(in photo: PhotoItem) -> Bool {
        if effectiveFaceCount(for: photo) > 0 { return true }
        if photo.categories.contains(.people) { return true }
        return photo.rawLabels.contains { raw in
            let norm = normalizeSearchText(raw)
            let tokens = norm.split { $0 == "_" || $0.isWhitespace }
            return tokens.contains { personIndicatorLabelTokens.contains(String($0)) }
        }
    }

    private static func labelMatchesTerm(_ normalizedLabel: String, term: String) -> Bool {
        if normalizedLabel == term { return true }
        let labelSpaced = normalizedLabel.replacingOccurrences(of: "_", with: " ")
        let termSpaced = term.replacingOccurrences(of: "_", with: " ")
        if termSpaced.contains(" ") {
            return labelSpaced == termSpaced
        }
        let tokens = normalizedLabel.split { $0 == "_" || $0.isWhitespace }
        return tokens.contains { String($0) == term }
    }

    private static func hasVietnameseDiacritics(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower != normalizeSearchText(lower)
    }

    private static func ocrMatchesPhrase(
        rawOCRLower: String,
        paddedFoldedOCR: String,
        ocrWords: Set<String>,
        rawPhrase: String?,
        foldedPhrase: String,
        preferExactDiacritics: Bool
    ) -> Bool {
        guard !foldedPhrase.isEmpty else { return false }

        // Exclude Vietnamese license-plate text ("biển số" / "biển số xe") when searching "biển" (beach)
        let candidateFolded: String
        if foldedPhrase == "bien" {
            candidateFolded = paddedFoldedOCR
                .replacingOccurrences(of: " bien so xe ", with: " ")
                .replacingOccurrences(of: " bien so ", with: " ")
        } else {
            candidateFolded = paddedFoldedOCR
        }

        if preferExactDiacritics, let rawPhrase, hasVietnameseDiacritics(rawPhrase) {
            let lowerRawPhrase = rawPhrase.lowercased()
            let paddedRaw = " " + rawOCRLower.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
            let filteredRaw = foldedPhrase == "bien"
                ? paddedRaw
                    .replacingOccurrences(of: " biển số xe ", with: " ")
                    .replacingOccurrences(of: " biển số ", with: " ")
                : paddedRaw
            return filteredRaw.contains(" \(lowerRawPhrase) ")
        }

        if foldedPhrase.contains(" ") {
            return candidateFolded.contains(" \(foldedPhrase) ")
        }
        if foldedPhrase == "bien" {
            return candidateFolded.contains(" bien ")
        }
        return ocrWords.contains(foldedPhrase)
    }

    public static func normalizeSearchText(_ raw: String) -> String {
        let prefolded = raw
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
        return prefolded
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum FaceCountIntent {
        case exact(Int)
        case atLeast(Int)

        func matches(_ count: Int) -> Bool {
            switch self {
            case .exact(let target): return count == target
            case .atLeast(let minCount): return count >= minCount
            }
        }
    }

    private struct SearchSemanticUnit {
        let phrase: String
        let rawPhrase: String?
        let expandedTerms: Set<String>
        let isPureSingleDigit: Bool
        let isSynonymExpanded: Bool
    }

    private static func effectiveFaceCount(for photo: PhotoItem) -> Int {
        max(photo.scoreBreakdown?.faceCount ?? 0, photo.hasFaces ? 1 : 0)
    }

    private static func isAutoGeneratedPersonName(_ normalizedName: String) -> Bool {
        guard normalizedName.hasPrefix("nguoi #") else { return false }
        let suffix = normalizedName.dropFirst("nguoi #".count)
        return !suffix.isEmpty && suffix.allSatisfy(\.isNumber)
    }

    private static func parseFaceCountIntent(from normalizedQuery: String) -> (intent: FaceCountIntent?, remainingQuery: String) {
        let padded = " " + normalizedQuery.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") + " "

        let explicitPatterns: [(phrase: String, intent: FaceCountIntent)] = [
            ("khong co nguoi", .exact(0)),
            ("khong nguoi", .exact(0)),
            ("no people", .exact(0)),
            ("0 nguoi", .exact(0)),
            ("0 people", .exact(0)),
            ("chup 1 minh", .exact(1)),
            ("chup mot minh", .exact(1)),
            ("1 minh", .exact(1)),
            ("mot minh", .exact(1)),
            ("1 nguoi", .exact(1)),
            ("mot nguoi", .exact(1)),
            ("1 person", .exact(1)),
            ("solo", .exact(1)),
            ("2 nguoi", .exact(2)),
            ("hai nguoi", .exact(2)),
            ("2 people", .exact(2)),
            ("chup doi", .exact(2)),
            ("cap doi", .exact(2)),
            ("couple", .exact(2)),
            ("chup chung", .atLeast(2)),
            ("nhieu nguoi", .atLeast(2)),
            ("nhom nguoi", .atLeast(2)),
            ("nhom", .atLeast(2)),
            ("group", .atLeast(2))
        ]

        for entry in explicitPatterns {
            let needle = " \(entry.phrase) "
            if let range = padded.range(of: needle) {
                var stripped = padded
                stripped.replaceSubrange(range, with: " ")
                let cleanRemaining = stripped
                    .split(whereSeparator: { $0.isWhitespace })
                    .joined(separator: " ")
                return (entry.intent, cleanRemaining)
            }
        }

        // Dynamic numeric pattern: "<n> nguoi" / "<n> people" / "<n> person"
        if let regex = try? NSRegularExpression(pattern: #"(?:^|\s)(\d+)\s*(?:nguoi|people|person)(?=\s|$)"#) {
            let nsString = normalizedQuery as NSString
            let fullRange = NSRange(location: 0, length: nsString.length)
            if let match = regex.firstMatch(in: normalizedQuery, options: [], range: fullRange),
               let numberRange = Range(match.range(at: 1), in: normalizedQuery),
               let count = Int(normalizedQuery[numberRange]),
               let matchRange = Range(match.range, in: normalizedQuery) {
                let intent: FaceCountIntent = count >= 3 ? .atLeast(count) : .exact(count)
                var stripped = normalizedQuery
                stripped.replaceSubrange(matchRange, with: " ")
                let cleanRemaining = stripped
                    .split(whereSeparator: { $0.isWhitespace })
                    .joined(separator: " ")
                return (intent, cleanRemaining)
            }
        }

        return (nil, normalizedQuery)
    }

    private static func buildSemanticUnits(from remainingQuery: String, rawQuery: String) -> [SearchSemanticUnit] {
        var working = " " + remainingQuery.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") + " "
        let rawTokens = rawQuery
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        var rawTokenByFolded: [String: String] = [:]
        for tok in rawTokens {
            let folded = normalizeSearchText(tok)
            if rawTokenByFolded[folded] == nil {
                rawTokenByFolded[folded] = tok
            }
        }
        let rawLowerNormalized = rawTokens.joined(separator: " ")
        var units: [SearchSemanticUnit] = []

        // Greedily extract multi-word synonym phrases first (e.g. "hoa don", "hoang hon", "do an")
        let multiWordSynonyms = semanticSynonyms
            .filter { $0.phrase.contains(" ") }
            .sorted { $0.phrase.count > $1.phrase.count }

        for entry in multiWordSynonyms {
            let needle = " \(entry.phrase) "
            while let range = working.range(of: needle) {
                working.replaceSubrange(range, with: " ")
                var terms = Set<String>([entry.phrase])
                for term in entry.terms { terms.insert(term) }
                let matchedRaw = extractRawPhraseMatching(foldedPhrase: entry.phrase, in: rawLowerNormalized)
                units.append(
                    SearchSemanticUnit(
                        phrase: entry.phrase,
                        rawPhrase: matchedRaw,
                        expandedTerms: terms,
                        isPureSingleDigit: false,
                        isSynonymExpanded: true
                    )
                )
            }
        }

        let singleWordLookup: [String: [String]] = Dictionary(
            semanticSynonyms.filter { !$0.phrase.contains(" ") }.map { ($0.phrase, $0.terms) },
            uniquingKeysWith: { first, second in first + second }
        )

        let leftoverTokens = working
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }

        for token in leftoverTokens {
            var terms = Set<String>([token])
            let hasSyns = singleWordLookup[token] != nil
            if let syns = singleWordLookup[token] {
                for term in syns { terms.insert(term) }
            }
            let isSingleDigit = token.count == 1 && token.allSatisfy(\.isNumber)
            units.append(
                SearchSemanticUnit(
                    phrase: token,
                    rawPhrase: rawTokenByFolded[token],
                    expandedTerms: terms,
                    isPureSingleDigit: isSingleDigit,
                    isSynonymExpanded: hasSyns
                )
            )
        }

        return units
    }

    private static func extractRawPhraseMatching(foldedPhrase: String, in rawLowerNormalized: String) -> String? {
        let targetTokens = foldedPhrase.split(whereSeparator: \.isWhitespace).map(String.init)
        let rawWords = rawLowerNormalized.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !targetTokens.isEmpty, targetTokens.count <= rawWords.count else { return nil }
        for start in 0...(rawWords.count - targetTokens.count) {
            let slice = rawWords[start..<(start + targetTokens.count)]
            if zip(slice, targetTokens).allSatisfy({ normalizeSearchText($0.0) == $0.1 }) {
                return slice.joined(separator: " ")
            }
        }
        return nil
    }

    /// Returns a compact OCR snippet centered around the matched query token, or `nil` for pure face-count filters.
    public static func matchedOCRSnippet(for photo: PhotoItem, query: String) -> String? {
        guard let rawOCR = photo.ocrText, !rawOCR.isEmpty else { return nil }
        let trimmedRawQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRawQuery.isEmpty else { return nil }

        let normalizedQuery = normalizeSearchText(trimmedRawQuery)
        guard !normalizedQuery.isEmpty else { return nil }

        let (_, remainingQuery) = parseFaceCountIntent(from: normalizedQuery)
        guard !remainingQuery.isEmpty else { return nil }

        let queryHasDiacritics = hasVietnameseDiacritics(trimmedRawQuery)
        let units = buildSemanticUnits(from: remainingQuery, rawQuery: trimmedRawQuery)
        guard !units.isEmpty else { return nil }

        let rawOCRLower = rawOCR.lowercased()
        let foldedOCR = normalizeSearchText(rawOCR)
        let ocrWords = Set(foldedOCR.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let paddedFoldedOCR = " " + foldedOCR.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "

        for unit in units {
            let matched = ocrMatchesPhrase(
                rawOCRLower: rawOCRLower,
                paddedFoldedOCR: paddedFoldedOCR,
                ocrWords: ocrWords,
                rawPhrase: unit.rawPhrase,
                foldedPhrase: unit.phrase,
                preferExactDiacritics: queryHasDiacritics
            )
            guard matched else { continue }

            let searchTarget = (queryHasDiacritics ? unit.rawPhrase : nil) ?? unit.phrase
            let matchRange: Range<String.Index>?
            if queryHasDiacritics, let rawPhrase = unit.rawPhrase, hasVietnameseDiacritics(rawPhrase) {
                matchRange = rawOCR.range(of: rawPhrase, options: [.caseInsensitive])
            } else {
                matchRange = rawOCR.range(of: searchTarget, options: [.caseInsensitive, .diacriticInsensitive])
            }

            let collapsed = rawOCR.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard collapsed.count > 90, let range = matchRange else {
                return String(collapsed.prefix(90))
            }

            let lowerOffset = rawOCR.distance(from: rawOCR.startIndex, to: range.lowerBound)
            let clampedOffset = max(0, min(collapsed.count, lowerOffset))
            let windowStartOffset = max(0, clampedOffset - 30)
            let windowEndOffset = min(collapsed.count, windowStartOffset + 90)
            let startIdx = collapsed.index(collapsed.startIndex, offsetBy: windowStartOffset)
            let endIdx = collapsed.index(collapsed.startIndex, offsetBy: windowEndOffset)
            let prefix = windowStartOffset > 0 ? "…" : ""
            let suffix = windowEndOffset < collapsed.count ? "…" : ""
            return "\(prefix)\(collapsed[startIdx..<endIdx].trimmingCharacters(in: .whitespaces))\(suffix)"
        }

        return nil
    }

    /// Accent-insensitive & VI<->EN semantic search with explicit face-count intent parsing,
    /// exact Vision label matching, diacritic-aware OCR matching, and strict multi-token AND.
    public static func searchPhotos(
        query: String,
        in photos: [PhotoItem],
        personClusters: [PersonCluster]
    ) -> [PhotoItem] {
        let trimmedRawQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedQuery = normalizeSearchText(trimmedRawQuery)
        guard !normalizedQuery.isEmpty else { return photos }

        let queryHasDiacritics = hasVietnameseDiacritics(trimmedRawQuery)
        let (faceIntent, remainingQuery) = parseFaceCountIntent(from: normalizedQuery)

        // Apply face-count intent FIRST so queries like "2 người" / "không có người" never leak wrong counts
        let pool: [PhotoItem]
        if let faceIntent {
            switch faceIntent {
            case .exact(0):
                pool = photos.filter { !$0.isVideo && !Self.hasAnyPersonSignal(in: $0) }
            default:
                pool = photos.filter { faceIntent.matches(effectiveFaceCount(for: $0)) }
            }
        } else {
            pool = photos
        }

        guard !remainingQuery.isEmpty else {
            return pool
        }

        let units = buildSemanticUnits(from: remainingQuery, rawQuery: trimmedRawQuery)
        guard !units.isEmpty else {
            return pool
        }

        // Pre-index person clusters: custom names match tokens; auto-generated "Người #N" requires explicit full match
        let normalizedClusters: [(normName: String, isAuto: Bool, assetSet: Set<String>)] = personClusters.map { cluster in
            let norm = normalizeSearchText(cluster.displayName)
            return (normName: norm, isAuto: isAutoGeneratedPersonName(norm), assetSet: Set(cluster.assetIDs))
        }

        let fullQueryPersonAssetIDs: Set<String> = {
            var ids = Set<String>()
            for cluster in normalizedClusters {
                if cluster.isAuto {
                    if remainingQuery == cluster.normName {
                        ids.formUnion(cluster.assetSet)
                    }
                } else if cluster.normName.contains(remainingQuery) {
                    ids.formUnion(cluster.assetSet)
                }
            }
            return ids
        }()

        // Per-unit person cluster asset sets (custom names ONLY so "2" never matches "Người #2")
        let unitPersonAssetSets: [Set<String>] = units.map { unit in
            var ids = Set<String>()
            guard !unit.isPureSingleDigit else { return ids }
            for cluster in normalizedClusters where !cluster.isAuto {
                if cluster.normName.contains(unit.phrase) {
                    ids.formUnion(cluster.assetSet)
                }
            }
            return ids
        }

        var scored: [(photo: PhotoItem, rank: Int, originalIndex: Int)] = []
        scored.reserveCapacity(min(pool.count, 128))

        for (index, photo) in pool.enumerated() {
            // Fast path: full remaining query matched a person's custom name (or exact auto name like "nguoi #2")
            if fullQueryPersonAssetIDs.contains(photo.id) {
                scored.append((photo: photo, rank: 1, originalIndex: index))
                continue
            }

            let rawOCRLower = photo.ocrText.flatMap { $0.isEmpty ? nil : $0.lowercased() }
            let normOCR: String? = photo.ocrText.flatMap { $0.isEmpty ? nil : normalizeSearchText($0) }
            let ocrWords: Set<String> = normOCR.map { text in
                Set(text.split { !$0.isLetter && !$0.isNumber }.map(String.init))
            } ?? []
            let paddedFoldedOCR: String = normOCR.map { text in
                " " + text.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
            } ?? ""
            let normLabels: [String] = photo.rawLabels.map { normalizeSearchText($0) }
            let normCategories: [(display: String, raw: String)] = photo.categories.map {
                (display: normalizeSearchText($0.displayName), raw: normalizeSearchText($0.rawValue))
            }

            var allUnitsMatched = true
            var worstUnitRank = 0

            for (unitIdx, unit) in units.enumerated() {
                var unitRank: Int?

                let ocrHit: Bool
                if let rawOCRLower, normOCR != nil {
                    if unit.isPureSingleDigit {
                        ocrHit = ocrWords.contains(unit.phrase)
                    } else {
                        ocrHit = ocrMatchesPhrase(
                            rawOCRLower: rawOCRLower,
                            paddedFoldedOCR: paddedFoldedOCR,
                            ocrWords: ocrWords,
                            rawPhrase: unit.rawPhrase,
                            foldedPhrase: unit.phrase,
                            preferExactDiacritics: queryHasDiacritics
                        )
                    }
                } else {
                    ocrHit = false
                }

                let labelHit: Bool
                if !unit.isPureSingleDigit && !normLabels.isEmpty {
                    labelHit = normLabels.contains { label in
                        unit.expandedTerms.contains { term in
                            Self.labelMatchesTerm(label, term: term)
                        }
                    }
                } else {
                    labelHit = false
                }

                let personHit = unitPersonAssetSets[unitIdx].contains(photo.id)

                let catHit: Bool
                if !unit.isPureSingleDigit && !normCategories.isEmpty {
                    catHit = normCategories.contains { cat in
                        cat.display.contains(unit.phrase)
                            || cat.raw.contains(unit.phrase)
                            || unit.expandedTerms.contains { term in cat.display.contains(term) || cat.raw.contains(term) }
                    }
                } else {
                    catHit = false
                }

                if unit.isSynonymExpanded {
                    // For scene intents ("biển", "đồ ăn", "hoàng hôn"): Vision label > Person > OCR > Category
                    if labelHit {
                        unitRank = 0
                    } else if personHit {
                        unitRank = 1
                    } else if ocrHit {
                        unitRank = 2
                    } else if catHit {
                        unitRank = 3
                    }
                } else {
                    // For literal queries (names, brands, invoice codes): OCR > Person > Vision label > Category
                    if ocrHit {
                        unitRank = 0
                    } else if personHit {
                        unitRank = 1
                    } else if labelHit {
                        unitRank = 2
                    } else if catHit {
                        unitRank = 3
                    }
                }

                if let matchedRank = unitRank {
                    worstUnitRank = max(worstUnitRank, matchedRank)
                } else {
                    allUnitsMatched = false
                    break
                }
            }

            if allUnitsMatched {
                scored.append((photo: photo, rank: worstUnitRank, originalIndex: index))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            return lhs.originalIndex < rhs.originalIndex
        }
        return scored.map(\.photo)
    }

    public static func computeStorageBreakdown(
        items: [PhotoItem],
        junkItems: [JunkItem],
        similarGroups: [SimilarGroup]
    ) -> StorageBreakdown {
        var totalBytes: Int64 = 0
        var videoCount = 0
        var videoBytes: Int64 = 0
        var liveCount = 0
        var liveBytes: Int64 = 0
        var screenshotCount = 0
        var screenshotBytes: Int64 = 0
        var rawCount = 0
        var rawBytes: Int64 = 0

        for item in items {
            let size = max(0, item.estimatedFileSize)
            totalBytes += size
            if item.isVideo {
                videoCount += 1
                videoBytes += size
            }
            if item.isLivePhoto {
                liveCount += 1
                liveBytes += size
            }
            if item.isScreenshot {
                screenshotCount += 1
                screenshotBytes += size
            }
            if item.isRAW {
                rawCount += 1
                rawBytes += size
            }
        }

        var duplicateByID: [String: Int64] = [:]
        for group in similarGroups {
            for item in group.items where item.id != group.recommendedKeepID {
                duplicateByID[item.id] = max(0, item.estimatedFileSize)
            }
        }
        let duplicateCount = duplicateByID.count
        let duplicateBytes = duplicateByID.values.reduce(0, +)

        var blurryByID: [String: Int64] = [:]
        var reclaimableByID: [String: Int64] = duplicateByID
        for junk in junkItems {
            let size = max(0, junk.photo.estimatedFileSize)
            reclaimableByID[junk.id] = size
            if junk.category == .blurryOrLowQuality {
                blurryByID[junk.id] = size
            }
        }
        let blurryCount = blurryByID.count
        let blurryBytes = blurryByID.values.reduce(0, +)
        let reclaimableBytes = reclaimableByID.values.reduce(0, +)

        let categories: [StorageCategoryStat] = [
            StorageCategoryStat(id: "videos", titleVI: "Video", titleEN: "Videos", count: videoCount, bytes: videoBytes, colorKey: "accent"),
            StorageCategoryStat(id: "livePhotos", titleVI: "Live Photos", titleEN: "Live Photos", count: liveCount, bytes: liveBytes, colorKey: "favorite"),
            StorageCategoryStat(id: "duplicates", titleVI: "Ảnh trùng lặp", titleEN: "Duplicates", count: duplicateCount, bytes: duplicateBytes, colorKey: "destructive"),
            StorageCategoryStat(id: "screenshots", titleVI: "Ảnh chụp màn hình", titleEN: "Screenshots", count: screenshotCount, bytes: screenshotBytes, colorKey: "warning"),
            StorageCategoryStat(id: "blurry", titleVI: "Ảnh mờ / điểm thấp", titleEN: "Blurry / Low Quality", count: blurryCount, bytes: blurryBytes, colorKey: "warning"),
            StorageCategoryStat(id: "raw", titleVI: "Ảnh RAW", titleEN: "RAW Photos", count: rawCount, bytes: rawBytes, colorKey: "keep")
        ]

        let topHeaviest = Array(
            items.sorted { lhs, rhs in
                if lhs.estimatedFileSize != rhs.estimatedFileSize {
                    return lhs.estimatedFileSize > rhs.estimatedFileSize
                }
                return lhs.id < rhs.id
            }.prefix(20)
        )

        return StorageBreakdown(
            totalScannedBytes: totalBytes,
            reclaimableBytes: reclaimableBytes,
            categories: categories,
            topHeaviest: topHeaviest
        )
    }

    // MARK: - Pure Testable Algorithms

    /// Returns `true` ONLY when a face is tiny (`max(width, height) < 0.14`) AND tucked into an extreme corner
    /// (typical FaceTime / Locket / video-call PiP overlay), preserving full-body beach/travel shots in center frame.
    public static func isCornerPiPFace(_ box: CGRect) -> Bool {
        guard max(box.width, box.height) < 0.14 else { return false }
        let centerX = box.midX
        let centerY = box.midY
        let inHorizontalCorner = centerX < 0.28 || centerX > 0.72
        let inVerticalCorner = centerY < 0.28 || centerY > 0.72
        return inHorizontalCorner && inVerticalCorner
    }

    public static func autoPickStoryPhotos(
        from photos: [PhotoItem],
        personClusters: [PersonCluster],
        options: StoryAutoPickOptions
    ) -> [PhotoItem] {
        guard options.targetCount > 0, !photos.isEmpty else { return [] }

        // 1. Exclude videos & junk items
        var eligible = photos.filter { photo in
            !photo.isVideo && !options.excludeJunkIDs.contains(photo.id)
        }
        guard !eligible.isEmpty else { return [] }

        var directPersonMatchedIDs = Set<String>()

        // 2. Filter by selected people (allSelected = intersection for couple/group shots, anySelected = union)
        if !options.selectedPersonIDs.isEmpty {
            let clustersByID = Dictionary(
                personClusters.map { ($0.id, Set($0.assetIDs)) },
                uniquingKeysWith: { first, second in first.union(second) }
            )
            let allowedIDs: Set<String>
            switch options.peopleMatchMode {
            case .allSelected:
                var intersection: Set<String>?
                for personID in options.selectedPersonIDs {
                    guard let assetSet = clustersByID[personID] else {
                        intersection = []
                        break
                    }
                    if let current = intersection {
                        intersection = current.intersection(assetSet)
                    } else {
                        intersection = assetSet
                    }
                }
                allowedIDs = intersection ?? []
            case .anySelected:
                var union = Set<String>()
                for personID in options.selectedPersonIDs {
                    if let assetSet = clustersByID[personID] {
                        union.formUnion(assetSet)
                    }
                }
                allowedIDs = union
            }

            directPersonMatchedIDs = allowedIDs

            if options.includeSameTripPhotos && !allowedIDs.isEmpty {
                // Merge ±4h trip windows into sorted disjoint intervals for O(log M) lookup
                let rawTimestamps: [TimeInterval] = eligible.compactMap { photo in
                    allowedIDs.contains(photo.id) ? photo.creationDate?.timeIntervalSince1970 : nil
                }.sorted()

                var mergedIntervals: [(start: TimeInterval, end: TimeInterval)] = []
                mergedIntervals.reserveCapacity(rawTimestamps.count)
                for ts in rawTimestamps {
                    let s = ts - Self.sameTripWindowSeconds
                    let e = ts + Self.sameTripWindowSeconds
                    if let last = mergedIntervals.last, s <= last.end {
                        mergedIntervals[mergedIntervals.count - 1].end = max(last.end, e)
                    } else {
                        mergedIntervals.append((start: s, end: e))
                    }
                }

                func containsInMergedIntervals(_ ts: TimeInterval) -> Bool {
                    var lo = 0
                    var hi = mergedIntervals.count - 1
                    while lo <= hi {
                        let mid = (lo + hi) / 2
                        let interval = mergedIntervals[mid]
                        if ts < interval.start {
                            hi = mid - 1
                        } else if ts > interval.end {
                            lo = mid + 1
                        } else {
                            return true
                        }
                    }
                    return false
                }

                eligible = eligible.filter { photo in
                    if allowedIDs.contains(photo.id) { return true }
                    guard !mergedIntervals.isEmpty, let photoDate = photo.creationDate else { return false }
                    guard containsInMergedIntervals(photoDate.timeIntervalSince1970) else { return false }

                    let isTripOrPeopleCategory = photo.categories.contains(.travelNature) || photo.categories.contains(.people)
                    let aestheticStrength = photo.scoreBreakdown?.aestheticNorm ?? photo.qualityScore
                    return isTripOrPeopleCategory || aestheticStrength >= 0.55
                }
            } else {
                eligible = eligible.filter { allowedIDs.contains($0.id) }
            }
            guard !eligible.isEmpty else { return [] }
        }

        // 3. Filter by optional categories
        if !options.selectedCategories.isEmpty {
            eligible = eligible.filter { photo in
                !Set(photo.categories).isDisjoint(with: options.selectedCategories)
            }
            guard !eligible.isEmpty else { return [] }
        }

        // 4. Filter by optional date range
        if let dateRange = options.dateRange {
            eligible = eligible.filter { photo in
                guard let date = photo.creationDate else { return false }
                return dateRange.contains(date)
            }
            guard !eligible.isEmpty else { return [] }
        }

        // 5. Exclude blinking/closed-eyes photos (fall back only if zero non-blinking photos exist)
        if options.excludeClosedEyes {
            let openEyesOnly = eligible.filter { !($0.scoreBreakdown?.hasClosedEyes ?? false) }
            if !openEyesOnly.isEmpty {
                eligible = openEyesOnly
            }
        }

        // 6. Sort chronologically ascending (nil dates at end, deterministic ID tie-break)
        let chronological = eligible.sorted(by: Self.chronologicalOrder)
        if chronological.count <= options.targetCount {
            return chronological
        }

        let targetCount = options.targetCount
        var buckets: [[PhotoItem]] = Array(repeating: [], count: targetCount)

        let datedPhotos = chronological.filter { $0.creationDate != nil }
        let useTimeBuckets: Bool
        if let firstDate = datedPhotos.first?.creationDate,
           let lastDate = datedPhotos.last?.creationDate,
           lastDate.timeIntervalSince(firstDate) >= 60 {
            let span = lastDate.timeIntervalSince(firstDate)
            var populatedBuckets = Set<Int>()
            for photo in datedPhotos {
                let offset = photo.creationDate!.timeIntervalSince(firstDate)
                let idx = min(targetCount - 1, max(0, Int((offset / span) * Double(targetCount))))
                populatedBuckets.insert(idx)
            }
            useTimeBuckets = populatedBuckets.count >= max(2, targetCount / 4)
        } else {
            useTimeBuckets = false
        }

        if useTimeBuckets,
           let firstDate = datedPhotos.first?.creationDate,
           let lastDate = datedPhotos.last?.creationDate {
            let span = lastDate.timeIntervalSince(firstDate)
            for photo in chronological {
                if let date = photo.creationDate {
                    let offset = date.timeIntervalSince(firstDate)
                    let idx = min(targetCount - 1, max(0, Int((offset / span) * Double(targetCount))))
                    buckets[idx].append(photo)
                } else {
                    buckets[targetCount - 1].append(photo)
                }
            }
        } else {
            for (i, photo) in chronological.enumerated() {
                let idx = min(targetCount - 1, (i * targetCount) / chronological.count)
                buckets[idx].append(photo)
            }
        }

        let priorityComparator: (PhotoItem, PhotoItem) -> Bool = { lhs, rhs in
            Self.storyPhotoLowerPriority(lhs, rhs, directMatchedIDs: directPersonMatchedIDs)
        }

        var picked: [PhotoItem] = []
        var pickedIDs = Set<String>()
        picked.reserveCapacity(targetCount)

        for bucket in buckets where !bucket.isEmpty {
            if let winner = bucket.max(by: priorityComparator) {
                picked.append(winner)
                pickedIDs.insert(winner.id)
            }
        }

        if picked.count < targetCount {
            let remaining = chronological
                .filter { !pickedIDs.contains($0.id) }
                .sorted { priorityComparator($1, $0) }
            for photo in remaining {
                if picked.count >= targetCount { break }
                picked.append(photo)
                pickedIDs.insert(photo.id)
            }
        }

        return picked.sorted(by: Self.chronologicalOrder)
    }

    private static func chronologicalOrder(_ lhs: PhotoItem, _ rhs: PhotoItem) -> Bool {
        switch (lhs.creationDate, rhs.creationDate) {
        case let (l?, r?):
            if l != r { return l < r }
            return lhs.id < rhs.id
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            return lhs.id < rhs.id
        }
    }

    /// Strict weak ordering (`lhs` has strictly lower priority than `rhs`).
    /// Uses a pure scalar effective score (no pairwise epsilon or window) so transitivity & irreflexivity always hold.
    private static func storyPhotoLowerPriority(
        _ lhs: PhotoItem,
        _ rhs: PhotoItem,
        directMatchedIDs: Set<String> = []
    ) -> Bool {
        let lhsScore = lhs.qualityScore + (directMatchedIDs.contains(lhs.id) ? 0.08 : 0.0)
        let rhsScore = rhs.qualityScore + (directMatchedIDs.contains(rhs.id) ? 0.08 : 0.0)
        if lhsScore != rhsScore {
            return lhsScore < rhsScore
        }
        if lhs.isFavorite != rhs.isFavorite {
            return !lhs.isFavorite && rhs.isFavorite
        }
        if lhs.hasFaces != rhs.hasFaces {
            return !lhs.hasFaces && rhs.hasFaces
        }
        let lhsPixels = lhs.pixelWidth * lhs.pixelHeight
        let rhsPixels = rhs.pixelWidth * rhs.pixelHeight
        if lhsPixels != rhsPixels {
            return lhsPixels < rhsPixels
        }
        return lhs.id > rhs.id
    }

    public static func clusterFaceCrops(
        samples: [FaceSample],
        distances: (FaceSample, FaceSample) -> Float?,
        threshold: Float = VisionAnalyzerService.defaultFaceClusterThreshold,
        minPhotosPerPerson: Int = 2,
        savedNames: [String: String] = [:],
        photoDates: [String: Date?] = [:],
        photoDistances: ((String, String) -> Float?)? = nil,
        sameSessionMaxGapSeconds: TimeInterval = VisionAnalyzerService.defaultSameSessionMaxGapSeconds,
        sameSessionPhotoThreshold: Float = VisionAnalyzerService.defaultSameSessionPhotoThreshold,
        sameSessionFaceThreshold: Float = VisionAnalyzerService.defaultFaceMergeThreshold
    ) -> [PersonCluster] {
        guard samples.count >= minPhotosPerPerson else { return [] }

        let sortedSamples = samples.sorted { lhs, rhs in
            if lhs.assetID != rhs.assetID { return lhs.assetID < rhs.assetID }
            return lhs.faceIndex < rhs.faceIndex
        }

        // Index all faces per asset so Pass 2 can extract co-occurring hard negatives
        var samplesByAsset: [String: [FaceSample]] = [:]
        for sample in sortedSamples {
            samplesByAsset[sample.assetID, default: []].append(sample)
        }

        struct RawPersonCluster {
            var anchorSample: FaceSample
            var coreMembers: [(sample: FaceSample, distanceToAnchor: Float)]
            var memberKeys: Set<String>
            var assetIDs: [String]
            var assetSet: Set<String>
            var minDate: Date?
            var maxDate: Date?
        }

        var clusters: [RawPersonCluster] = []

        // MARK: Pass 1 — Strict Anchor-Locked Identity Core (threshold = 0.30)
        for sample in sortedSamples {
            var bestIndex: Int?
            var bestDistance: Float = .greatestFiniteMagnitude

            for (index, cluster) in clusters.enumerated() {
                // Two faces inside the same photo are distinct people
                if cluster.assetSet.contains(sample.assetID) { continue }
                // LOCKED ANCHOR: ALWAYS compare against immutable anchorSample (prevents A->B drift!)
                let dist = distances(cluster.anchorSample, sample)
                    ?? distances(sample, cluster.anchorSample)
                if let dist, dist <= threshold, dist < bestDistance {
                    bestDistance = dist
                    bestIndex = index
                }
            }

            let sampleDate = photoDates[sample.assetID] ?? nil
            let sampleKey = "\(sample.assetID)#\(sample.faceIndex)"

            if let matchIdx = bestIndex {
                clusters[matchIdx].assetIDs.append(sample.assetID)
                clusters[matchIdx].assetSet.insert(sample.assetID)
                clusters[matchIdx].memberKeys.insert(sampleKey)
                clusters[matchIdx].coreMembers.append((sample: sample, distanceToAnchor: bestDistance))
                if let d = sampleDate {
                    if let curMin = clusters[matchIdx].minDate {
                        if d < curMin { clusters[matchIdx].minDate = d }
                    } else {
                        clusters[matchIdx].minDate = d
                    }
                    if let curMax = clusters[matchIdx].maxDate {
                        if d > curMax { clusters[matchIdx].maxDate = d }
                    } else {
                        clusters[matchIdx].maxDate = d
                    }
                }
            } else {
                clusters.append(
                    RawPersonCluster(
                        anchorSample: sample,
                        coreMembers: [(sample: sample, distanceToAnchor: 0.0)],
                        memberKeys: [sampleKey],
                        assetIDs: [sample.assetID],
                        assetSet: [sample.assetID],
                        minDate: sampleDate,
                        maxDate: sampleDate
                    )
                )
            }
        }

        // MARK: Pass 2 — Same-Session Outfit/Angle Merge (collapses same-person angle shifts without merging distinct people)
        if let photoDistances, clusters.count >= 2 {
            let margin = Self.defaultContrastiveMargin

            func coOccurringNegatives(for cluster: RawPersonCluster) -> [FaceSample] {
                var negs: [FaceSample] = []
                for assetID in cluster.assetIDs {
                    guard let faces = samplesByAsset[assetID], faces.count > 1 else { continue }
                    for face in faces {
                        let key = "\(face.assetID)#\(face.faceIndex)"
                        if !cluster.memberKeys.contains(key) {
                            negs.append(face)
                        }
                    }
                }
                return negs
            }

            func passesNegativeGuard(anchor: FaceSample, candidateAnchor: FaceSample, faceDist: Float, negatives: [FaceSample]) -> Bool {
                guard !negatives.isEmpty else { return true }
                var minNegDist: Float?
                for neg in negatives {
                    let d = distances(candidateAnchor, neg) ?? distances(neg, candidateAnchor)
                    if let d {
                        if let cur = minNegDist {
                            if d < cur { minNegDist = d }
                        } else {
                            minNegDist = d
                        }
                    }
                }
                if let negDist = minNegDist {
                    return faceDist < negDist - margin
                }
                return true
            }

            func hasSameSessionOutfitMatch(_ a: RawPersonCluster, _ b: RawPersonCluster) -> Bool {
                // Fast bounding-interval check
                if let aMin = a.minDate, let aMax = a.maxDate,
                   let bMin = b.minDate, let bMax = b.maxDate {
                    if aMax.addingTimeInterval(sameSessionMaxGapSeconds) < bMin ||
                       bMax.addingTimeInterval(sameSessionMaxGapSeconds) < aMin {
                        return false
                    }
                } else {
                    return false
                }

                // Compare dated asset pairs within sameSessionMaxGapSeconds (2 hours)
                var checks = 0
                for assetA in a.assetIDs {
                    guard let dateA = photoDates[assetA] ?? nil else { continue }
                    for assetB in b.assetIDs {
                        guard let dateB = photoDates[assetB] ?? nil else { continue }
                        guard abs(dateA.timeIntervalSince(dateB)) <= sameSessionMaxGapSeconds else { continue }
                        checks += 1
                        let pDist = photoDistances(assetA, assetB) ?? photoDistances(assetB, assetA)
                        if let pDist, pDist <= sameSessionPhotoThreshold {
                            return true
                        }
                        if checks >= 24 { return false }
                    }
                }
                return false
            }

            while true {
                var bestPair: (i: Int, j: Int, faceDist: Float)?

                for i in 0..<clusters.count {
                    let clusterA = clusters[i]
                    let negsA = coOccurringNegatives(for: clusterA)

                    for j in (i + 1)..<clusters.count {
                        let clusterB = clusters[j]

                        // Rule 1: Hard Co-Occurrence Block — NEVER merge clusters that share ANY photo!
                        guard clusterA.assetSet.isDisjoint(with: clusterB.assetSet) else { continue }

                        // Rule 3a: Compatible face distance (<= 0.44)
                        guard let faceDist = distances(clusterA.anchorSample, clusterB.anchorSample)
                                ?? distances(clusterB.anchorSample, clusterA.anchorSample),
                              faceDist <= sameSessionFaceThreshold else {
                            continue
                        }

                        if let curBest = bestPair, faceDist >= curBest.faceDist {
                            continue
                        }

                        // Rule 3b: Contrastive co-occurring negative guard on both sides
                        guard passesNegativeGuard(
                            anchor: clusterA.anchorSample,
                            candidateAnchor: clusterB.anchorSample,
                            faceDist: faceDist,
                            negatives: negsA
                        ) else { continue }

                        let negsB = coOccurringNegatives(for: clusterB)
                        guard passesNegativeGuard(
                            anchor: clusterB.anchorSample,
                            candidateAnchor: clusterA.anchorSample,
                            faceDist: faceDist,
                            negatives: negsB
                        ) else { continue }

                        // Rule 2: Same-Session (<= 2h) + Same-Outfit/Scene Match (photoDist <= 0.52)
                        guard hasSameSessionOutfitMatch(clusterA, clusterB) else { continue }

                        bestPair = (i: i, j: j, faceDist: faceDist)
                    }
                }

                guard let merge = bestPair else { break }

                // Merge smaller cluster into larger cluster (keep larger cluster's anchor stable)
                let keepIdx: Int
                let absorbIdx: Int
                if clusters[merge.i].assetIDs.count >= clusters[merge.j].assetIDs.count {
                    keepIdx = merge.i
                    absorbIdx = merge.j
                } else {
                    keepIdx = merge.j
                    absorbIdx = merge.i
                }

                let absorbed = clusters[absorbIdx]
                clusters[keepIdx].assetIDs.append(contentsOf: absorbed.assetIDs)
                clusters[keepIdx].assetSet.formUnion(absorbed.assetSet)
                clusters[keepIdx].memberKeys.formUnion(absorbed.memberKeys)
                for member in absorbed.coreMembers {
                    let distToKeptAnchor = distances(clusters[keepIdx].anchorSample, member.sample)
                        ?? distances(member.sample, clusters[keepIdx].anchorSample)
                        ?? merge.faceDist
                    clusters[keepIdx].coreMembers.append((sample: member.sample, distanceToAnchor: distToKeptAnchor))
                }
                if let aMin = absorbed.minDate {
                    if let kMin = clusters[keepIdx].minDate {
                        if aMin < kMin { clusters[keepIdx].minDate = aMin }
                    } else {
                        clusters[keepIdx].minDate = aMin
                    }
                }
                if let aMax = absorbed.maxDate {
                    if let kMax = clusters[keepIdx].maxDate {
                        if aMax > kMax { clusters[keepIdx].maxDate = aMax }
                    } else {
                        clusters[keepIdx].maxDate = aMax
                    }
                }

                clusters.remove(at: absorbIdx)
            }
        }

        let qualified = clusters
            .filter { $0.assetIDs.count >= minPhotosPerPerson }
            .sorted { lhs, rhs in
                if lhs.assetIDs.count != rhs.assetIDs.count {
                    return lhs.assetIDs.count > rhs.assetIDs.count
                }
                return lhs.anchorSample.assetID < rhs.anchorSample.assetID
            }

        let tightAvatarRadius = threshold * 0.75

        return qualified.enumerated().map { index, cluster in
            let clusterID = "person-\(cluster.anchorSample.assetID)-\(cluster.anchorSample.faceIndex)"
            let customName = savedNames[clusterID]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (customName?.isEmpty == false) ? customName! : "Người #\(index + 1)"

            let avatarCandidate = cluster.coreMembers
                .filter { $0.distanceToAnchor <= tightAvatarRadius }
                .max { lhs, rhs in
                    let areaL = lhs.sample.boundingBox.width * lhs.sample.boundingBox.height
                    let areaR = rhs.sample.boundingBox.width * rhs.sample.boundingBox.height
                    if abs(areaL - areaR) > 1e-6 { return areaL < areaR }
                    return lhs.distanceToAnchor > rhs.distanceToAnchor
                }?.sample ?? cluster.anchorSample

            return PersonCluster(
                id: clusterID,
                displayName: displayName,
                representativeAssetID: avatarCandidate.assetID,
                representativeFaceBox: avatarCandidate.boundingBox,
                assetIDs: cluster.assetIDs.sorted()
            )
        }
    }

    /// Two-pass 512-D L2-normalized centroid clustering for CoreML ArcFace embeddings.
    /// - Pass 1 (`pass1Threshold = 0.46`): assigns each face to its closest non-co-occurring cluster centroid and updates the centroid.
    /// - Pass 2 (`centroidMergeThreshold = 0.58`): greedily merges closest cluster pairs whose `assetSet`s are strictly disjoint
    ///   (Hard Co-Occurrence Block — two people appearing in the same photo NEVER merge).
    public static func clusterArcFaceEmbeddings(
        samples: [(sample: FaceSample, vector: [Float])],
        pass1Threshold: Float = VisionAnalyzerService.defaultFaceClusterThreshold,
        centroidMergeThreshold: Float = VisionAnalyzerService.defaultArcFaceCentroidMergeThreshold,
        minPhotosPerPerson: Int = 2,
        savedNames: [String: String] = [:]
    ) -> [PersonCluster] {
        guard samples.count >= minPhotosPerPerson else { return [] }

        let normalizedSorted: [(sample: FaceSample, vector: [Float])] = samples
            .filter { !$0.vector.isEmpty }
            .sorted { lhs, rhs in
                if lhs.sample.assetID != rhs.sample.assetID {
                    return lhs.sample.assetID < rhs.sample.assetID
                }
                return lhs.sample.faceIndex < rhs.sample.faceIndex
            }
            .map { (sample: $0.sample, vector: FaceIdentityService.l2Normalize($0.vector)) }

        guard normalizedSorted.count >= minPhotosPerPerson else { return [] }

        func unitCosineDistance(_ a: [Float], _ b: [Float]) -> Float {
            guard a.count == b.count, !a.isEmpty else { return 2.0 }
            var dot: Float = 0
            vDSP_dotpr(a, 1, b, 1, &dot, vDSP_Length(a.count))
            return max(0.0, min(2.0, 1.0 - dot))
        }

        func addVectors(_ a: [Float], _ b: [Float]) -> [Float] {
            guard a.count == b.count else { return a }
            var out = [Float](repeating: 0, count: a.count)
            vDSP_vadd(a, 1, b, 1, &out, 1, vDSP_Length(a.count))
            return out
        }

        struct CentroidCluster {
            var anchorSample: FaceSample
            var members: [(sample: FaceSample, vector: [Float])]
            var assetSet: Set<String>
            var vectorSum: [Float]
            var centroid: [Float]
        }

        var clusters: [CentroidCluster] = []

        // MARK: Pass 1 — Online Centroid Clustering
        for entry in normalizedSorted {
            var bestIndex: Int?
            var bestDistance: Float = .greatestFiniteMagnitude

            for (idx, cluster) in clusters.enumerated() {
                guard !cluster.assetSet.contains(entry.sample.assetID) else { continue }
                let dist = unitCosineDistance(cluster.centroid, entry.vector)
                if dist <= pass1Threshold, dist < bestDistance {
                    bestDistance = dist
                    bestIndex = idx
                }
            }

            if let matchIdx = bestIndex {
                clusters[matchIdx].members.append(entry)
                clusters[matchIdx].assetSet.insert(entry.sample.assetID)
                let newSum = addVectors(clusters[matchIdx].vectorSum, entry.vector)
                clusters[matchIdx].vectorSum = newSum
                clusters[matchIdx].centroid = FaceIdentityService.l2Normalize(newSum)
            } else {
                clusters.append(
                    CentroidCluster(
                        anchorSample: entry.sample,
                        members: [entry],
                        assetSet: [entry.sample.assetID],
                        vectorSum: entry.vector,
                        centroid: entry.vector
                    )
                )
            }
        }

        // MARK: Pass 2 — O(C²) Incremental Greedy Centroid Merge with Hard Co-Occurrence Block
        if clusters.count >= 2 {
            let initialCount = clusters.count
            var active = [Bool](repeating: true, count: initialCount)
            var activeIndices = Array(0..<initialCount)
            var distMatrix = [Float](repeating: Float.greatestFiniteMagnitude, count: initialCount * initialCount)

            @inline(__always)
            func pairDist(_ i: Int, _ j: Int) -> Float {
                distMatrix[i * initialCount + j]
            }

            @inline(__always)
            func setPairDist(_ i: Int, _ j: Int, _ value: Float) {
                distMatrix[i * initialCount + j] = value
                distMatrix[j * initialCount + i] = value
            }

            // Compute initial pairwise centroid distances once: O(C²)
            for i in 0..<initialCount {
                if Task.isCancelled { break }
                for j in (i + 1)..<initialCount {
                    if clusters[i].assetSet.isDisjoint(with: clusters[j].assetSet) {
                        setPairDist(i, j, unitCosineDistance(clusters[i].centroid, clusters[j].centroid))
                    } else {
                        setPairDist(i, j, .greatestFiniteMagnitude)
                    }
                }
            }

            // Track each cluster's best valid neighbor (O(C) refresh only for invalidated entries)
            var bestNeighbor = [Int](repeating: -1, count: initialCount)
            var bestNeighborDist = [Float](repeating: .greatestFiniteMagnitude, count: initialCount)

            func recomputeBestNeighbor(for i: Int) {
                var bestJ = -1
                var bestD: Float = .greatestFiniteMagnitude
                let rowOffset = i * initialCount
                for j in activeIndices where j != i {
                    let d = distMatrix[rowOffset + j]
                    if d <= centroidMergeThreshold && d < bestD {
                        bestD = d
                        bestJ = j
                    }
                }
                bestNeighbor[i] = bestJ
                bestNeighborDist[i] = bestD
            }

            for i in activeIndices {
                recomputeBestNeighbor(for: i)
            }

            while activeIndices.count >= 2 {
                if Task.isCancelled { break }

                // Find global minimum pair in O(C)
                var bestI = -1
                var bestJ = -1
                var bestD: Float = .greatestFiniteMagnitude
                for i in activeIndices {
                    let d = bestNeighborDist[i]
                    if d < bestD {
                        bestD = d
                        bestI = i
                        bestJ = bestNeighbor[i]
                    }
                }

                guard bestI >= 0, bestJ >= 0, bestD <= centroidMergeThreshold else { break }

                let keepIdx: Int
                let absorbIdx: Int
                if clusters[bestI].assetSet.count >= clusters[bestJ].assetSet.count {
                    keepIdx = bestI
                    absorbIdx = bestJ
                } else {
                    keepIdx = bestJ
                    absorbIdx = bestI
                }

                let absorbed = clusters[absorbIdx]
                clusters[keepIdx].members.append(contentsOf: absorbed.members)
                clusters[keepIdx].assetSet.formUnion(absorbed.assetSet)
                let mergedSum = addVectors(clusters[keepIdx].vectorSum, absorbed.vectorSum)
                clusters[keepIdx].vectorSum = mergedSum
                clusters[keepIdx].centroid = FaceIdentityService.l2Normalize(mergedSum)

                active[absorbIdx] = false
                activeIndices.removeAll { $0 == absorbIdx }

                // Incrementally update ONLY row/col `keepIdx` in O(C)
                for other in activeIndices where other != keepIdx {
                    let newDist: Float
                    if clusters[keepIdx].assetSet.isDisjoint(with: clusters[other].assetSet) {
                        newDist = unitCosineDistance(clusters[keepIdx].centroid, clusters[other].centroid)
                    } else {
                        newDist = .greatestFiniteMagnitude
                    }
                    setPairDist(keepIdx, other, newDist)

                    if bestNeighbor[other] == absorbIdx || bestNeighbor[other] == keepIdx {
                        recomputeBestNeighbor(for: other)
                    } else if newDist <= centroidMergeThreshold && newDist < bestNeighborDist[other] {
                        bestNeighbor[other] = keepIdx
                        bestNeighborDist[other] = newDist
                    }
                }
                recomputeBestNeighbor(for: keepIdx)
            }

            clusters = activeIndices.map { clusters[$0] }
        }

        let qualified = clusters
            .filter { $0.assetSet.count >= minPhotosPerPerson }
            .sorted { lhs, rhs in
                if lhs.assetSet.count != rhs.assetSet.count {
                    return lhs.assetSet.count > rhs.assetSet.count
                }
                return lhs.anchorSample.assetID < rhs.anchorSample.assetID
            }

        return qualified.enumerated().map { index, cluster in
            let clusterID = "person-\(cluster.anchorSample.assetID)-\(cluster.anchorSample.faceIndex)"
            let customName = savedNames[clusterID]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (customName?.isEmpty == false) ? customName! : "Người #\(index + 1)"

            // Pick sharpest/largest face among top-5 closest to final cluster centroid
            let topByCentroid = cluster.members
                .map { (sample: $0.sample, dist: unitCosineDistance(cluster.centroid, $0.vector)) }
                .sorted { lhs, rhs in
                    if abs(lhs.dist - rhs.dist) > 1e-6 { return lhs.dist < rhs.dist }
                    return lhs.sample.assetID < rhs.sample.assetID
                }
                .prefix(5)

            let avatarSample = topByCentroid.max { lhs, rhs in
                let areaL = lhs.sample.boundingBox.width * lhs.sample.boundingBox.height
                let areaR = rhs.sample.boundingBox.width * rhs.sample.boundingBox.height
                if abs(areaL - areaR) > 1e-6 { return areaL < areaR }
                return lhs.dist > rhs.dist
            }?.sample ?? cluster.anchorSample

            return PersonCluster(
                id: clusterID,
                displayName: displayName,
                representativeAssetID: avatarSample.assetID,
                representativeFaceBox: avatarSample.boundingBox,
                assetIDs: cluster.assetSet.sorted()
            )
        }
    }

    public static func clusterFaceCrops(
        cropsByAssetID: [String: [FaceCropRecord]],
        threshold: Float = VisionAnalyzerService.defaultFaceClusterThreshold,
        minPhotosPerPerson: Int = 2,
        savedNames: [String: String] = [:],
        photoDates: [String: Date?] = [:],
        photoDistances: ((String, String) -> Float?)? = nil
    ) -> [PersonCluster] {
        var v2Samples: [(sample: FaceSample, vector: [Float])] = []
        var v1Samples: [FaceSample] = []
        var v1Representations: [FaceSample: FaceEmbeddingRepresentation] = [:]

        for (assetID, records) in cropsByAssetID {
            for (idx, record) in records.enumerated() {
                let sample = FaceSample(assetID: assetID, faceIndex: idx, boundingBox: record.boundingBox)
                if record.embeddingVersion == 2 {
                    if let vec = FaceIdentityService.unpackEmbedding(record.featurePrintData),
                       vec.count == FaceIdentityService.embeddingDimension {
                        v2Samples.append((sample: sample, vector: vec))
                    }
                } else if let rep = Self.makeFaceRepresentation(from: record) {
                    v1Samples.append(sample)
                    v1Representations[sample] = rep
                }
            }
        }

        var combined: [PersonCluster] = []

        if v2Samples.count >= minPhotosPerPerson {
            let v2Clusters = clusterArcFaceEmbeddings(
                samples: v2Samples,
                pass1Threshold: threshold,
                centroidMergeThreshold: Self.defaultArcFaceCentroidMergeThreshold,
                minPhotosPerPerson: minPhotosPerPerson,
                savedNames: savedNames
            )
            combined.append(contentsOf: v2Clusters)
        }

        if v1Samples.count >= minPhotosPerPerson {
            let v1Clusters = clusterFaceCrops(
                samples: v1Samples,
                distances: { a, b in
                    guard let repA = v1Representations[a], let repB = v1Representations[b] else { return nil }
                    return Self.faceRepresentationDistance(repA, repB)
                },
                threshold: threshold,
                minPhotosPerPerson: minPhotosPerPerson,
                savedNames: savedNames,
                photoDates: photoDates,
                photoDistances: photoDistances
            )
            combined.append(contentsOf: v1Clusters)
        }

        if combined.count > 1 {
            combined.sort { lhs, rhs in
                if lhs.photoCount != rhs.photoCount { return lhs.photoCount > rhs.photoCount }
                return lhs.id < rhs.id
            }
        }
        return combined
    }

    public static func mapClassificationLabels(
        _ labels: [(identifier: String, confidence: Float)],
        hasFaces: Bool,
        isVideo: Bool
    ) -> [PhotoCategory] {
        if isVideo { return [.video] }

        var matched = Set<PhotoCategory>()
        if hasFaces {
            matched.insert(.people)
        }

        let peopleKeywords = ["person", "people", "portrait", "selfie", "human", "face", "crowd", "bride", "groom", "baby", "child", "smile", "couple", "family"]
        let foodKeywords = ["food", "meal", "dish", "dessert", "cake", "drink", "coffee", "tea", "beverage", "restaurant", "pizza", "noodle", "soup", "fruit", "salad", "bread", "sushi", "burger", "steak", "breakfast", "lunch", "dinner", "snack", "bakery", "cuisine", "ice_cream"]
        let travelKeywords = ["landscape", "nature", "mountain", "beach", "ocean", "sea", "sky", "sunset", "sunrise", "forest", "tree", "flower", "plant", "garden", "park", "lake", "river", "waterfall", "architecture", "building", "city", "street", "bridge", "temple", "church", "monument", "outdoor", "scenery", "travel", "airplane", "boat", "island", "cloud", "hiking"]
        let petsKeywords = ["dog", "cat", "pet", "puppy", "kitten", "animal", "bird", "hamster", "rabbit", "horse", "fish", "canine", "feline"]
        let docsKeywords = ["document", "text", "receipt", "handwriting", "screenshot", "whiteboard", "blackboard", "book", "newspaper", "magazine", "menu", "invoice", "sign", "screen", "monitor", "computer", "laptop", "paper", "diagram", "chart", "presentation", "slide"]

        for (rawID, confidence) in labels where confidence >= 0.35 {
            let id = rawID.lowercased()
            if peopleKeywords.contains(where: { id.contains($0) }) {
                matched.insert(.people)
            }
            if foodKeywords.contains(where: { id.contains($0) }) {
                matched.insert(.food)
            }
            if travelKeywords.contains(where: { id.contains($0) }) {
                matched.insert(.travelNature)
            }
            if petsKeywords.contains(where: { id.contains($0) }) {
                matched.insert(.pets)
            }
            if docsKeywords.contains(where: { id.contains($0) }) {
                matched.insert(.documentsText)
            }
        }

        let ordered: [PhotoCategory] = [.people, .food, .travelNature, .pets, .documentsText]
        let result = ordered.filter { matched.contains($0) }
        return result.isEmpty ? [.other] : result
    }

    public static func clusterByDistance(
        ids: [String],
        dates: [String: Date?],
        distances: (String, String) -> Float?,
        threshold: Float,
        maxTimeGapSeconds: TimeInterval = VisionAnalyzerService.defaultMaxTimeGapSeconds,
        aspectRatios: [String: Double] = [:],
        maxAspectRatioDiff: Double = 0.15
    ) -> [[String]] {
        guard ids.count >= 2 else { return [] }

        let indexedIDs = ids.enumerated().map { ($0.offset, $0.element) }
        let sortedIDs = indexedIDs.sorted { lhs, rhs in
            let dateL = dates[lhs.1] ?? nil
            let dateR = dates[rhs.1] ?? nil
            switch (dateL, dateR) {
            case let (l?, r?):
                if l != r { return l < r }
                return lhs.0 < rhs.0
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.0 < rhs.0
            }
        }.map(\.1)

        struct Cluster {
            var members: [String]
            let representativeID: String
            var latestDate: Date?
        }

        // Strictly compare against immutable anchor representativeID ONLY (prevents burst-chain drift!)
        func distanceToCluster(_ cluster: Cluster, candidateID: String) -> Float? {
            if let ratioA = aspectRatios[cluster.representativeID],
               let ratioB = aspectRatios[candidateID],
               abs(ratioA - ratioB) > maxAspectRatioDiff {
                return nil
            }
            return distances(cluster.representativeID, candidateID)
                ?? distances(candidateID, cluster.representativeID)
        }

        var clusters: [Cluster] = []
        var activeClusterIndices: [Int] = []
        clusters.reserveCapacity(sortedIDs.count / 2)

        for id in sortedIDs {
            let currentDate = dates[id] ?? nil
            var bestClusterIndex: Int?
            var bestDistance: Float = .greatestFiniteMagnitude

            if let cDate = currentDate {
                activeClusterIndices.removeAll { index in
                    guard let clusterDate = clusters[index].latestDate else { return false }
                    return cDate.timeIntervalSince(clusterDate) > maxTimeGapSeconds
                }

                for index in activeClusterIndices.reversed() {
                    let cluster = clusters[index]
                    if let clusterDate = cluster.latestDate,
                       abs(cDate.timeIntervalSince(clusterDate)) > maxTimeGapSeconds {
                        continue
                    }
                    if let dist = distanceToCluster(cluster, candidateID: id),
                       dist <= threshold,
                       dist < bestDistance {
                        bestDistance = dist
                        bestClusterIndex = index
                    }
                }
            } else {
                for index in stride(from: clusters.count - 1, through: 0, by: -1) {
                    let cluster = clusters[index]
                    if let dist = distanceToCluster(cluster, candidateID: id),
                       dist <= threshold,
                       dist < bestDistance {
                        bestDistance = dist
                        bestClusterIndex = index
                    }
                }
            }

            if let matchIndex = bestClusterIndex {
                clusters[matchIndex].members.append(id)
                if let cDate = currentDate {
                    if let existing = clusters[matchIndex].latestDate {
                        if cDate > existing {
                            clusters[matchIndex].latestDate = cDate
                        }
                    } else {
                        clusters[matchIndex].latestDate = cDate
                    }
                }
            } else {
                let newIndex = clusters.count
                clusters.append(
                    Cluster(
                        members: [id],
                        representativeID: id,
                        latestDate: currentDate
                    )
                )
                activeClusterIndices.append(newIndex)
            }
        }

        return clusters
            .filter { $0.members.count >= 2 }
            .map(\.members)
    }

    public static func selectBestPhotoID(in items: [PhotoItem]) -> String {
        selectBestPhotoID(in: items, rule: .bestQuality)
    }

    public static func selectBestPhotoID(in items: [PhotoItem], rule: AutoMarkRule) -> String {
        guard let first = items.first else { return "" }
        let epsilon = 1e-6
        let closedEyeSafetyMargin = 0.15

        func preferByBestQuality(_ currentBest: PhotoItem, _ candidate: PhotoItem) -> PhotoItem {
            let candidateClosed = candidate.scoreBreakdown?.hasClosedEyes ?? false
            let bestClosed = currentBest.scoreBreakdown?.hasClosedEyes ?? false
            let scoreDiff = candidate.qualityScore - currentBest.qualityScore

            if candidateClosed != bestClosed && abs(scoreDiff) <= closedEyeSafetyMargin {
                return !candidateClosed ? candidate : currentBest
            }
            if abs(scoreDiff) > epsilon {
                return scoreDiff > 0 ? candidate : currentBest
            }
            if candidate.isFavorite != currentBest.isFavorite {
                return candidate.isFavorite ? candidate : currentBest
            }
            let candidatePixels = candidate.pixelWidth * candidate.pixelHeight
            let bestPixels = currentBest.pixelWidth * currentBest.pixelHeight
            if candidatePixels != bestPixels {
                return candidatePixels > bestPixels ? candidate : currentBest
            }
            return candidate.id < currentBest.id ? candidate : currentBest
        }

        let best = items.dropFirst().reduce(first) { currentBest, candidate in
            switch rule {
            case .bestQuality:
                return preferByBestQuality(currentBest, candidate)
            case .highestResolution:
                let candPixels = candidate.pixelWidth * candidate.pixelHeight
                let bestPixels = currentBest.pixelWidth * currentBest.pixelHeight
                if candPixels != bestPixels {
                    return candPixels > bestPixels ? candidate : currentBest
                }
                return preferByBestQuality(currentBest, candidate)
            case .preferFavorites:
                if candidate.isFavorite != currentBest.isFavorite {
                    return candidate.isFavorite ? candidate : currentBest
                }
                return preferByBestQuality(currentBest, candidate)
            case .preferRAW:
                if candidate.isRAW != currentBest.isRAW {
                    return candidate.isRAW ? candidate : currentBest
                }
                return preferByBestQuality(currentBest, candidate)
            case .preferNewest:
                switch (candidate.creationDate, currentBest.creationDate) {
                case let (c?, b?) where c != b:
                    return c > b ? candidate : currentBest
                case (_?, nil):
                    return candidate
                case (nil, _?):
                    return currentBest
                default:
                    return preferByBestQuality(currentBest, candidate)
                }
            case .preferOldest:
                switch (candidate.creationDate, currentBest.creationDate) {
                case let (c?, b?) where c != b:
                    return c < b ? candidate : currentBest
                case (_?, nil):
                    return candidate
                case (nil, _?):
                    return currentBest
                default:
                    return preferByBestQuality(currentBest, candidate)
                }
            }
        }

        return best.id
    }

    /// Computes rotation-invariant Eye Aspect Ratio (vertical opening / horizontal eye width)
    /// from normalized eye contour landmark points.
    public static func computeEyeAspectRatio(points: [CGPoint]) -> Double? {
        guard points.count >= 4 else { return nil }

        var cornerAIndex = 0
        var cornerBIndex = 1
        var maxDistSq: Double = -1

        for i in 0..<points.count {
            for j in (i + 1)..<points.count {
                let dx = Double(points[j].x - points[i].x)
                let dy = Double(points[j].y - points[i].y)
                let distSq = dx * dx + dy * dy
                if distSq > maxDistSq {
                    maxDistSq = distSq
                    cornerAIndex = i
                    cornerBIndex = j
                }
            }
        }

        let eyeWidth = sqrt(max(0, maxDistSq))
        guard eyeWidth > 1e-6 else { return nil }

        let cornerA = points[cornerAIndex]
        let cornerB = points[cornerBIndex]
        let ux = Double(cornerB.x - cornerA.x) / eyeWidth
        let uy = Double(cornerB.y - cornerA.y) / eyeWidth
        let nx = -uy
        let ny = ux

        var upperHeights: [Double] = []
        var lowerHeights: [Double] = []
        var allHeights: [Double] = []
        allHeights.reserveCapacity(points.count - 2)

        for idx in 0..<points.count where idx != cornerAIndex && idx != cornerBIndex {
            let rx = Double(points[idx].x - cornerA.x)
            let ry = Double(points[idx].y - cornerA.y)
            let signedHeight = rx * nx + ry * ny
            allHeights.append(signedHeight)
            if signedHeight >= 0 {
                upperHeights.append(signedHeight)
            } else {
                lowerHeights.append(signedHeight)
            }
        }

        let verticalOpening: Double
        if !upperHeights.isEmpty && !lowerHeights.isEmpty {
            let meanUpper = upperHeights.reduce(0, +) / Double(upperHeights.count)
            let meanLower = lowerHeights.reduce(0, +) / Double(lowerHeights.count)
            verticalOpening = meanUpper - meanLower
        } else if let maxH = allHeights.max(), let minH = allHeights.min() {
            verticalOpening = maxH - minH
        } else {
            return nil
        }

        return max(0.0, verticalOpening / eyeWidth)
    }

    // MARK: - Cache Serialization & Assembly Helpers

    private static func assembleAllScannedPhotos(
        originalItems: [PhotoItem],
        analyzedByID: [String: PhotoItem],
        nonCandidateUpdatedByID: [String: PhotoItem]
    ) -> [PhotoItem] {
        originalItems.map { item in
            if let analyzed = analyzedByID[item.id] {
                return analyzed
            }
            if let nonCand = nonCandidateUpdatedByID[item.id] {
                return nonCand
            }
            return item
        }
    }

    private static func modificationTimestampsMatch(_ cached: Double?, _ current: Date?) -> Bool {
        switch (cached, current) {
        case (nil, nil):
            return true
        case let (c?, d?):
            return abs(c - d.timeIntervalSince1970) < 0.5
        default:
            return false
        }
    }

    private static func archiveFeaturePrint(_ observation: VNFeaturePrintObservation) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: observation, requiringSecureCoding: true)
    }

    private static func unarchiveFeaturePrint(_ data: Data) -> VNFeaturePrintObservation? {
        autoreleasepool {
            try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data)
        }
    }

    // MARK: - Cross-Day Duplicate Merging

    private static func mergeCrossDayDuplicates(
        orderedIDs: [String],
        initialClusters: [[String]],
        photosByID: [String: PhotoItem],
        distances: (String, String) -> Float?,
        strictThreshold: Float
    ) -> [[String]] {
        var clusteredSet = Set<String>()
        struct MergeUnit {
            var members: [String]
            let representativeID: String
            let aspectBucket: Int
        }

        func aspectBucket(for id: String) -> Int {
            guard let photo = photosByID[id], photo.pixelWidth > 0, photo.pixelHeight > 0 else {
                return -1
            }
            let ratio = Double(photo.pixelWidth) / Double(photo.pixelHeight)
            return Int((ratio / 0.15).rounded())
        }

        var units: [MergeUnit] = []
        units.reserveCapacity(initialClusters.count + orderedIDs.count / 2)

        for cluster in initialClusters where !cluster.isEmpty {
            for id in cluster { clusteredSet.insert(id) }
            let rep = cluster[0]
            units.append(MergeUnit(members: cluster, representativeID: rep, aspectBucket: aspectBucket(for: rep)))
        }

        for id in orderedIDs where !clusteredSet.contains(id) {
            units.append(MergeUnit(members: [id], representativeID: id, aspectBucket: aspectBucket(for: id)))
        }

        var merged: [MergeUnit] = []
        var indicesByBucket: [Int: [Int]] = [:]
        let maxComparisonsPerUnit = 300

        for unit in units {
            var candidateIndices: [Int] = []
            if unit.aspectBucket == -1 {
                let start = max(0, merged.count - maxComparisonsPerUnit)
                candidateIndices = Array(start..<merged.count)
            } else {
                let sameBucket = indicesByBucket[unit.aspectBucket] ?? []
                let prevBucket = indicesByBucket[unit.aspectBucket - 1] ?? []
                let nextBucket = indicesByBucket[unit.aspectBucket + 1] ?? []
                let unknownBucket = indicesByBucket[-1] ?? []
                let combined = sameBucket + prevBucket + nextBucket + unknownBucket
                if combined.count > maxComparisonsPerUnit {
                    candidateIndices = Array(combined.suffix(maxComparisonsPerUnit))
                } else {
                    candidateIndices = combined
                }
            }

            var bestMatchIndex: Int?
            var bestDistance: Float = .greatestFiniteMagnitude

            for idx in candidateIndices.reversed() {
                let targetRep = merged[idx].representativeID
                let dist = distances(targetRep, unit.representativeID)
                    ?? distances(unit.representativeID, targetRep)
                if let dist, dist <= strictThreshold, dist < bestDistance {
                    bestDistance = dist
                    bestMatchIndex = idx
                }
            }

            if let matchIdx = bestMatchIndex {
                merged[matchIdx].members.append(contentsOf: unit.members)
            } else {
                let newIdx = merged.count
                merged.append(unit)
                indicesByBucket[unit.aspectBucket, default: []].append(newIdx)
            }
        }

        return merged
            .filter { $0.members.count >= 2 }
            .map(\.members)
    }

    // MARK: - Stage 1 Lightweight Analysis (299×299 + High-Res 640px Face Crops when Faces Detected)

    private struct Stage1PreFaceData: Sendable {
        let stats: ImageStats
        let featurePrint: SendableFeaturePrint?
        let featurePrintData: Data?
        let aestheticScore: Double?
        let isUtility: Bool
        let faceCount: Int
        let categories: [PhotoCategory]
        let rawLabels: [String]
        let ocrText: String?
        let significantFaceBoxes: [CGRect]
        let pixelWidth: Int
        let pixelHeight: Int
    }

    private static func analyzeStage1Photo(
        _ photo: PhotoItem,
        cgImage: CGImage?,
        imageLoader: @escaping @Sendable (String, CGSize) async -> CGImage?
    ) async -> Stage1PhotoOutcome {
        guard let cgImage else {
            return Stage1PhotoOutcome(item: photo, featurePrint: nil, junkItem: nil, stats: nil, cachedEntry: nil, faceCrops: [])
        }

        let preFace: Stage1PreFaceData = autoreleasepool {
            let stats = computeImageStats(cgImage: cgImage)

            let featurePrintRequest = VNGenerateImageFeaturePrintRequest()
            let aestheticsRequest = VNCalculateImageAestheticsScoresRequest()
            let classifyRequest = VNClassifyImageRequest()
            let faceRectanglesRequest = VNDetectFaceRectanglesRequest()

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([featurePrintRequest, aestheticsRequest, classifyRequest, faceRectanglesRequest])
            } catch {
                try? handler.perform([featurePrintRequest])
                try? handler.perform([aestheticsRequest])
                try? handler.perform([classifyRequest])
                try? handler.perform([faceRectanglesRequest])
            }

            let featurePrintObs = featurePrintRequest.results?.first as? VNFeaturePrintObservation
            let featurePrint = featurePrintObs.map { SendableFeaturePrint(observation: $0) }
            let featurePrintData = featurePrintObs.flatMap { Self.archiveFeaturePrint($0) }

            let aestheticsObs = aestheticsRequest.results?.first
            let aestheticScore: Double? = aestheticsObs.map { Double($0.overallScore) }
            let isUtility = aestheticsObs?.isUtility ?? false

            let faceObservations = faceRectanglesRequest.results ?? []
            let hasDetectedFaces = !faceObservations.isEmpty

            let rawObservations = (classifyRequest.results ?? [])
                .sorted { $0.confidence > $1.confidence }
            let rawLabelsPairs: [(identifier: String, confidence: Float)] = rawObservations
                .map { ($0.identifier, $0.confidence) }
            let topRawLabels = rawObservations
                .filter { $0.confidence >= 0.20 }
                .prefix(12)
                .map(\.identifier)

            let categories = Self.mapClassificationLabels(
                rawLabelsPairs,
                hasFaces: hasDetectedFaces,
                isVideo: photo.isVideo
            )

            let shouldRunOCR = photo.isScreenshot || categories.contains(.documentsText) || isUtility
            let ocrText: String? = shouldRunOCR ? Self.extractOCRText(from: cgImage) : nil

            let significantFaceBoxes = faceObservations
                .filter {
                    $0.boundingBox.width >= Self.minFaceBoundingBoxEdge
                        && $0.boundingBox.height >= Self.minFaceBoundingBoxEdge
                }
                .sorted { ($0.boundingBox.width * $0.boundingBox.height) > ($1.boundingBox.width * $1.boundingBox.height) }
                .prefix(Self.maxFacesPerPhoto)
                .map(\.boundingBox)

            return Stage1PreFaceData(
                stats: stats,
                featurePrint: featurePrint,
                featurePrintData: featurePrintData,
                aestheticScore: aestheticScore,
                isUtility: isUtility,
                faceCount: faceObservations.count,
                categories: categories,
                rawLabels: Array(topRawLabels),
                ocrText: ocrText,
                significantFaceBoxes: Array(significantFaceBoxes),
                pixelWidth: photo.pixelWidth > 0 ? photo.pixelWidth : cgImage.width,
                pixelHeight: photo.pixelHeight > 0 ? photo.pixelHeight : cgImage.height
            )
        }

        // Load crisp 640×640 image when >= 1 face detected (>= 0.03) OR category is travelNature/people
        // so distant full-body beach/travel faces invisible at 299×299 are detected cleanly at 640×640!
        let shouldRunHighResFaceScan = !preFace.significantFaceBoxes.isEmpty
            || preFace.categories.contains(.travelNature)
            || preFace.categories.contains(.people)

        let highResFaceSource: CGImage?
        if shouldRunHighResFaceScan && !Task.isCancelled {
            highResFaceSource = await imageLoader(photo.id, Self.faceSourceImageSize)
        } else {
            highResFaceSource = nil
        }

        return autoreleasepool {
            var faceCrops: [FaceCropRecord] = []
            var detectedFaceCount = preFace.faceCount

            if shouldRunHighResFaceScan {
                let sourceForCrop = highResFaceSource ?? cgImage
                let identityService = FaceIdentityService.shared

                if identityService.isModelAvailable {
                    // Run 5-point landmark detection on crisp 640×640 (also discovers small distant beach faces!)
                    let landmarksRequest = VNDetectFaceLandmarksRequest()
                    let landmarksHandler = VNImageRequestHandler(cgImage: sourceForCrop, options: [:])
                    try? landmarksHandler.perform([landmarksRequest])

                    let landmarkFaces = landmarksRequest.results ?? []
                    detectedFaceCount = max(detectedFaceCount, landmarkFaces.count)

                    let alignedCandidates = landmarkFaces
                        .filter {
                            $0.boundingBox.width >= Self.minFaceBoundingBoxEdge
                                && $0.boundingBox.height >= Self.minFaceBoundingBoxEdge
                        }
                        .sorted { ($0.boundingBox.width * $0.boundingBox.height) > ($1.boundingBox.width * $1.boundingBox.height) }
                        .prefix(Self.maxFacesPerPhoto)

                    if !alignedCandidates.isEmpty {
                        for faceObs in alignedCandidates {
                            if let aligned = FaceIdentityService.alignFace(
                                from: sourceForCrop,
                                faceObservation: faceObs,
                                outputSize: identityService.inputEdge
                            ),
                               let embeddingData = identityService.computeEmbeddingData(for: aligned) {
                                faceCrops.append(
                                    FaceCropRecord(
                                        boundingBox: faceObs.boundingBox,
                                        featurePrintData: embeddingData,
                                        embeddingVersion: 2
                                    )
                                )
                            }
                        }
                    }

                    // Graceful fallback if landmarks failed on an extreme profile: crop detected bbox cleanly into ArcFace
                    if faceCrops.isEmpty && !preFace.significantFaceBoxes.isEmpty {
                        for bbox in preFace.significantFaceBoxes {
                            if let crop = Self.cropAndResizeFace(
                                from: sourceForCrop,
                                visionBoundingBox: bbox,
                                targetEdge: identityService.inputEdge,
                                marginRatio: 0.10
                            ),
                               let embeddingData = identityService.computeEmbeddingData(for: crop) {
                                faceCrops.append(
                                    FaceCropRecord(
                                        boundingBox: bbox,
                                        featurePrintData: embeddingData,
                                        embeddingVersion: 2
                                    )
                                )
                            }
                        }
                    }
                } else if !preFace.significantFaceBoxes.isEmpty {
                    // Legacy fallback ONLY when CoreML FaceIdentity model is unavailable
                    for bbox in preFace.significantFaceBoxes {
                        if let crop = Self.cropAndResizeFace(
                            from: sourceForCrop,
                            visionBoundingBox: bbox,
                            targetEdge: Self.faceCropImageSize,
                            marginRatio: -0.05
                        ),
                           let cropFP = Self.computeFeaturePrint(for: crop),
                           let cropData = Self.archiveFeaturePrint(cropFP.observation) {
                            faceCrops.append(
                                FaceCropRecord(
                                    boundingBox: bbox,
                                    featurePrintData: cropData,
                                    embeddingVersion: 1
                                )
                            )
                        }
                    }
                }
            }

            let hasDetectedFaces = detectedFaceCount > 0 || !faceCrops.isEmpty
            var finalCategories = preFace.categories
            if hasDetectedFaces && !finalCategories.contains(.people) {
                finalCategories = finalCategories.filter { $0 != .other }
                finalCategories.insert(.people, at: 0)
            }

            let (qualityScore, breakdown) = buildScoreAndBreakdown(
                pixelWidth: preFace.pixelWidth,
                pixelHeight: preFace.pixelHeight,
                aestheticScore: preFace.aestheticScore,
                faceQualityNorm: nil,
                faceSharpnessNorm: nil,
                eyesOpenScore: nil,
                hasClosedEyes: false,
                faceCount: max(detectedFaceCount, faceCrops.count),
                stats: preFace.stats
            )

            var updatedPhoto = photo
            updatedPhoto.qualityScore = qualityScore
            updatedPhoto.aestheticScore = preFace.aestheticScore
            updatedPhoto.faceQualityScore = nil
            updatedPhoto.hasFaces = hasDetectedFaces
            updatedPhoto.scoreBreakdown = breakdown
            updatedPhoto.categories = finalCategories
            updatedPhoto.ocrText = preFace.ocrText
            updatedPhoto.rawLabels = preFace.rawLabels

            let junkItem = classifyLowQualityJunk(
                photo: updatedPhoto,
                isUtility: preFace.isUtility,
                aestheticScore: preFace.aestheticScore,
                stats: preFace.stats
            )

            let cachedEntry = CachedPhotoAnalysis(
                assetID: photo.id,
                cacheVersion: Self.currentCacheVersion,
                modificationTimestamp: photo.modificationDate?.timeIntervalSince1970,
                stage1Done: true,
                stage2Done: false,
                featurePrintData: preFace.featurePrintData,
                aestheticScore: preFace.aestheticScore,
                isUtility: preFace.isUtility,
                laplacianVariance: preFace.stats.laplacianVariance,
                meanLuma: preFace.stats.meanLuma,
                lumaStdDev: preFace.stats.lumaStdDev,
                qualityScore: qualityScore,
                faceQualityScore: nil,
                hasFaces: hasDetectedFaces,
                scoreBreakdown: breakdown,
                categories: finalCategories,
                faceCrops: faceCrops,
                ocrText: preFace.ocrText,
                rawLabels: preFace.rawLabels
            )

            return Stage1PhotoOutcome(
                item: updatedPhoto,
                featurePrint: preFace.featurePrint,
                junkItem: junkItem,
                stats: preFace.stats,
                cachedEntry: cachedEntry,
                faceCrops: faceCrops
            )
        }
    }

    // MARK: - Stage 2 Deep Portrait & Sharpness Analysis (512×512, Grouped Photos Only)

    private static func analyzeStage2Portrait(
        _ basePhoto: PhotoItem,
        cgImage: CGImage?,
        fallbackStats: ImageStats?,
        existingCacheEntry: CachedPhotoAnalysis?
    ) -> Stage2PhotoOutcome {
        guard let cgImage else {
            return Stage2PhotoOutcome(item: basePhoto, cachedEntry: nil)
        }

        return autoreleasepool {
            let stats = computeImageStats(cgImage: cgImage)

            let faceQualityRequest = VNDetectFaceCaptureQualityRequest()
            let faceLandmarksRequest = VNDetectFaceLandmarksRequest()

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([faceQualityRequest, faceLandmarksRequest])
            } catch {
                try? handler.perform([faceQualityRequest])
                try? handler.perform([faceLandmarksRequest])
            }

            let qualityFaces = faceQualityRequest.results ?? []
            let landmarkFaces = faceLandmarksRequest.results ?? []
            let faceCount = max(qualityFaces.count, landmarkFaces.count)
            let hasFaces = faceCount > 0

            var faceQualityNorm: Double?
            var faceSharpnessNorm: Double?
            var eyesOpenScore: Double?
            var hasClosedEyes = false

            if hasFaces {
                let primaryQualityFaces = Self.filterPrimaryFaces(qualityFaces)
                let primaryLandmarkFaces = Self.filterPrimaryFaces(landmarkFaces)

                let qualities = primaryQualityFaces.compactMap { $0.faceCaptureQuality.map(Double.init) }
                if !qualities.isEmpty {
                    faceQualityNorm = min(1.0, max(0.0, qualities.reduce(0, +) / Double(qualities.count)))
                }

                let bboxSources = !primaryLandmarkFaces.isEmpty ? primaryLandmarkFaces : primaryQualityFaces
                var sharpnessSamples: [Double] = []
                for face in bboxSources {
                    if let crop = Self.cropFaceRegion(from: cgImage, visionBoundingBox: face.boundingBox) {
                        let faceStats = computeImageStats(cgImage: crop)
                        let norm = min(1.0, max(0.0, log1p(faceStats.laplacianVariance) / log1p(1200.0)))
                        sharpnessSamples.append(norm)
                    }
                }
                if !sharpnessSamples.isEmpty {
                    faceSharpnessNorm = sharpnessSamples.reduce(0, +) / Double(sharpnessSamples.count)
                }

                var faceOpenScores: [Double] = []
                for face in primaryLandmarkFaces {
                    guard let landmarks = face.landmarks else { continue }
                    let leftEAR = landmarks.leftEye.flatMap { Self.computeEyeAspectRatio(points: $0.normalizedPoints) }
                    let rightEAR = landmarks.rightEye.flatMap { Self.computeEyeAspectRatio(points: $0.normalizedPoints) }

                    let validEARs = [leftEAR, rightEAR].compactMap { $0 }
                    guard !validEARs.isEmpty else { continue }

                    let avgEAR = validEARs.reduce(0, +) / Double(validEARs.count)
                    let minEAR = validEARs.min() ?? avgEAR

                    if avgEAR < Self.closedEyeEARThreshold || minEAR < 0.14 {
                        hasClosedEyes = true
                    }

                    let openNorm = min(1.0, max(0.0, (avgEAR - 0.10) / 0.24))
                    faceOpenScores.append(openNorm)
                }

                if !faceOpenScores.isEmpty {
                    eyesOpenScore = faceOpenScores.min()
                }
            }

            let effectiveStats = ImageStats(
                laplacianVariance: max(stats.laplacianVariance, fallbackStats?.laplacianVariance ?? 0),
                meanLuma: stats.meanLuma,
                lumaStdDev: stats.lumaStdDev
            )

            let pixelWidth = basePhoto.pixelWidth > 0 ? basePhoto.pixelWidth : cgImage.width
            let pixelHeight = basePhoto.pixelHeight > 0 ? basePhoto.pixelHeight : cgImage.height

            let (qualityScore, breakdown) = buildScoreAndBreakdown(
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                aestheticScore: basePhoto.aestheticScore,
                faceQualityNorm: faceQualityNorm,
                faceSharpnessNorm: faceSharpnessNorm,
                eyesOpenScore: eyesOpenScore,
                hasClosedEyes: hasClosedEyes,
                faceCount: faceCount,
                stats: effectiveStats
            )

            var updated = basePhoto
            updated.qualityScore = qualityScore
            updated.faceQualityScore = faceQualityNorm
            updated.hasFaces = hasFaces
            updated.scoreBreakdown = breakdown
            if hasFaces && !updated.categories.contains(.people) {
                var cats = updated.categories.filter { $0 != .other }
                cats.insert(.people, at: 0)
                updated.categories = cats
            }

            let cachedEntry = CachedPhotoAnalysis(
                assetID: basePhoto.id,
                cacheVersion: Self.currentCacheVersion,
                modificationTimestamp: basePhoto.modificationDate?.timeIntervalSince1970 ?? existingCacheEntry?.modificationTimestamp,
                stage1Done: true,
                stage2Done: true,
                featurePrintData: existingCacheEntry?.featurePrintData,
                aestheticScore: basePhoto.aestheticScore ?? existingCacheEntry?.aestheticScore,
                isUtility: existingCacheEntry?.isUtility ?? false,
                laplacianVariance: effectiveStats.laplacianVariance,
                meanLuma: effectiveStats.meanLuma,
                lumaStdDev: effectiveStats.lumaStdDev,
                qualityScore: qualityScore,
                faceQualityScore: faceQualityNorm,
                hasFaces: hasFaces,
                scoreBreakdown: breakdown,
                categories: updated.categories,
                faceCrops: existingCacheEntry?.faceCrops ?? [],
                ocrText: basePhoto.ocrText ?? existingCacheEntry?.ocrText,
                rawLabels: basePhoto.rawLabels.isEmpty ? (existingCacheEntry?.rawLabels ?? []) : basePhoto.rawLabels
            )

            return Stage2PhotoOutcome(item: updated, cachedEntry: cachedEntry)
        }
    }

    private static func filterPrimaryFaces(_ faces: [VNFaceObservation]) -> [VNFaceObservation] {
        guard faces.count > 1 else { return faces }
        let maxArea = faces.map { $0.boundingBox.width * $0.boundingBox.height }.max() ?? 0
        guard maxArea > 0 else { return faces }
        let threshold = maxArea * 0.15
        let filtered = faces.filter { ($0.boundingBox.width * $0.boundingBox.height) >= threshold }
        return filtered.isEmpty ? faces : filtered
    }

    private static func cropFaceRegion(from cgImage: CGImage, visionBoundingBox: CGRect, marginRatio: CGFloat = 0.0) -> CGImage? {
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let padX = visionBoundingBox.width * marginRatio
        let padY = visionBoundingBox.height * marginRatio
        let expandedX = visionBoundingBox.origin.x - padX
        let expandedY = visionBoundingBox.origin.y - padY
        let expandedW = visionBoundingBox.width + 2 * padX
        let expandedH = visionBoundingBox.height + 2 * padY

        let rawRect = CGRect(
            x: expandedX * w,
            y: (1.0 - expandedY - expandedH) * h,
            width: expandedW * w,
            height: expandedH * h
        )
        let clamped = rawRect.intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
        guard clamped.width >= 8, clamped.height >= 8 else { return nil }
        return cgImage.cropping(to: clamped)
    }

    private static func cropAndResizeFace(
        from cgImage: CGImage,
        visionBoundingBox: CGRect,
        targetEdge: Int,
        marginRatio: CGFloat = -0.05
    ) -> CGImage? {
        guard let cropped = cropFaceRegion(from: cgImage, visionBoundingBox: visionBoundingBox, marginRatio: marginRatio) else {
            return nil
        }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: targetEdge,
                height: targetEdge,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return cropped
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: targetEdge, height: targetEdge))
        return ctx.makeImage() ?? cropped
    }

    // MARK: - Image Stats & Composite Scoring

    private static func computeImageStats(cgImage: CGImage) -> ImageStats {
        let sampleSize = 64
        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize)
        let colorSpace = CGColorSpaceCreateDeviceGray()

        guard let ctx = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: sampleSize,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return ImageStats(laplacianVariance: 100, meanLuma: 0.5, lumaStdDev: 0.2)
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        let count = Double(pixels.count)
        var lumaSum = 0.0
        for p in pixels {
            lumaSum += Double(p) / 255.0
        }
        let meanLuma = lumaSum / count

        var lumaSqDiffSum = 0.0
        for p in pixels {
            let diff = (Double(p) / 255.0) - meanLuma
            lumaSqDiffSum += diff * diff
        }
        let lumaStdDev = sqrt(lumaSqDiffSum / count)

        var lapSum = 0.0
        var lapSqSum = 0.0
        let interiorCount = Double((sampleSize - 2) * (sampleSize - 2))

        for y in 1..<(sampleSize - 1) {
            let row = y * sampleSize
            let prevRow = (y - 1) * sampleSize
            let nextRow = (y + 1) * sampleSize
            for x in 1..<(sampleSize - 1) {
                let center = Double(pixels[row + x])
                let lap = 4.0 * center
                    - Double(pixels[prevRow + x])
                    - Double(pixels[nextRow + x])
                    - Double(pixels[row + x - 1])
                    - Double(pixels[row + x + 1])
                lapSum += lap
                lapSqSum += lap * lap
            }
        }

        let lapMean = lapSum / interiorCount
        let lapVariance = max(0.0, (lapSqSum / interiorCount) - (lapMean * lapMean))

        return ImageStats(
            laplacianVariance: lapVariance,
            meanLuma: meanLuma,
            lumaStdDev: lumaStdDev
        )
    }

    private static func buildScoreAndBreakdown(
        pixelWidth: Int,
        pixelHeight: Int,
        aestheticScore: Double?,
        faceQualityNorm: Double?,
        faceSharpnessNorm: Double?,
        eyesOpenScore: Double?,
        hasClosedEyes: Bool,
        faceCount: Int,
        stats: ImageStats
    ) -> (Double, PhotoScoreBreakdown) {
        let aestheticNorm: Double
        if let aestheticScore {
            aestheticNorm = min(1.0, max(0.0, (aestheticScore + 1.0) / 2.0))
        } else {
            aestheticNorm = 0.5
        }

        let sharpnessNorm = min(1.0, max(0.0, log1p(stats.laplacianVariance) / log1p(1500.0)))
        let resolutionNorm = min(1.0, max(0.0, Double(max(0, pixelWidth * pixelHeight)) / 12_000_000.0))

        let exposurePenalty: Double
        if stats.meanLuma < 0.08 || stats.meanLuma > 0.96 {
            exposurePenalty = 0.25
        } else {
            exposurePenalty = 0.0
        }

        let hasFaces = faceCount > 0
        let closedEyesPenalty = hasClosedEyes ? 0.25 : 0.0

        let rawScore: Double
        if hasFaces && (faceQualityNorm != nil || faceSharpnessNorm != nil || eyesOpenScore != nil) {
            let faceQ = min(1.0, max(0.0, faceQualityNorm ?? 0.5))
            let faceSharp = min(1.0, max(0.0, faceSharpnessNorm ?? sharpnessNorm))
            let eyesOpen = min(1.0, max(0.0, eyesOpenScore ?? (hasClosedEyes ? 0.0 : 0.7)))
            rawScore = 0.30 * aestheticNorm
                + 0.25 * faceQ
                + 0.20 * faceSharp
                + 0.15 * eyesOpen
                + 0.10 * resolutionNorm
        } else {
            rawScore = 0.50 * aestheticNorm
                + 0.35 * sharpnessNorm
                + 0.15 * resolutionNorm
        }

        let finalScore = min(1.0, max(0.0, rawScore - closedEyesPenalty - exposurePenalty))

        var tags: [String] = []
        if hasClosedEyes {
            tags.append("Nhắm mắt")
        }
        if let faceSharp = faceSharpnessNorm, faceSharp < 0.35 {
            tags.append("Mờ mặt")
        } else if sharpnessNorm < 0.35 {
            tags.append("Hơi mờ")
        }
        if exposurePenalty > 0 {
            tags.append(stats.meanLuma < 0.08 ? "Thiếu sáng" : "Cháy sáng")
        }

        if let faceSharp = faceSharpnessNorm, faceSharp >= 0.55 {
            tags.append("Mặt nét")
        }
        if hasFaces && !hasClosedEyes, let eyesOpen = eyesOpenScore, eyesOpen >= 0.50 {
            tags.append("Mắt mở")
        }
        if aestheticNorm >= 0.65 {
            tags.append("Thẩm mỹ cao")
        }
        if !hasFaces && sharpnessNorm >= 0.60 {
            tags.append("Ảnh nét")
        }
        if tags.isEmpty && resolutionNorm >= 0.75 {
            tags.append("Độ phân giải cao")
        }

        let breakdown = PhotoScoreBreakdown(
            aestheticNorm: aestheticNorm,
            sharpnessNorm: sharpnessNorm,
            faceQualityNorm: faceQualityNorm,
            faceSharpnessNorm: faceSharpnessNorm,
            eyesOpenScore: eyesOpenScore,
            hasClosedEyes: hasClosedEyes,
            faceCount: faceCount,
            resolutionNorm: resolutionNorm,
            exposurePenalty: exposurePenalty,
            summaryTags: Array(tags.prefix(3))
        )

        return (finalScore, breakdown)
    }

    private static func classifyLowQualityJunk(
        photo: PhotoItem,
        isUtility: Bool,
        aestheticScore: Double?,
        stats: ImageStats
    ) -> JunkItem? {
        let isVeryDark = stats.meanLuma < 0.08 && stats.lumaStdDev < 0.05
        if isVeryDark {
            return JunkItem(
                photo: photo,
                category: .blurryOrLowQuality,
                reason: "Ảnh quá tối / chụp nhầm trong túi"
            )
        }

        if let aestheticScore {
            if aestheticScore < -0.25 {
                return JunkItem(
                    photo: photo,
                    category: .blurryOrLowQuality,
                    reason: String(format: "Điểm thẩm mỹ thấp (%.2f)", aestheticScore)
                )
            }
            if isUtility && aestheticScore < 0.05 {
                return JunkItem(
                    photo: photo,
                    category: .blurryOrLowQuality,
                    reason: "Ảnh chụp tài liệu / bố cục kém"
                )
            }
            if stats.laplacianVariance < 25.0 && aestheticScore < 0.15 {
                return JunkItem(
                    photo: photo,
                    category: .blurryOrLowQuality,
                    reason: "Ảnh bị mờ / mất nét"
                )
            }
        } else if stats.laplacianVariance < 35.0 {
            return JunkItem(
                photo: photo,
                category: .blurryOrLowQuality,
                reason: "Ảnh bị mờ / thiếu chi tiết"
            )
        }

        return nil
    }

    private static func formatLargeVideoReason(sizeBytes: Int64, duration: TimeInterval) -> String {
        let mb = Double(sizeBytes) / 1_000_000.0
        let totalSeconds = Int(duration.rounded())
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        if sizeBytes > 0 && totalSeconds > 0 {
            return String(format: "Video nặng (%.1f MB, %d:%02d)", mb, minutes, seconds)
        } else if sizeBytes > 0 {
            return String(format: "Video nặng (%.1f MB)", mb)
        } else {
            return String(format: "Video dài (%d:%02d)", minutes, seconds)
        }
    }
}
