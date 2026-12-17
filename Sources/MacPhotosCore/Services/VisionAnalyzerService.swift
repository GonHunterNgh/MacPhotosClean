import Foundation
import CoreGraphics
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

public final class VisionAnalyzerService: VisionAnalyzing, Sendable {
    public static let currentCacheVersion: Int = 4
    public static let stage1ImageSize = CGSize(width: 299, height: 299)
    public static let stage2ImageSize = CGSize(width: 512, height: 512)
    public static let analysisImageSize = CGSize(width: 512, height: 512)
    public static let faceCropImageSize: Int = 128
    public static let defaultMaxTimeGapSeconds: TimeInterval = 3600
    public static let largeVideoSizeThresholdBytes: Int64 = 50_000_000
    public static let largeVideoDurationThresholdSeconds: TimeInterval = 30
    public static let closedEyeEARThreshold: Double = 0.18
    public static let defaultFaceClusterThreshold: Float = 0.40
    private static let cacheFlushBatchSize: Int = 25

    private let maxConcurrency: Int
    private let maxTimeGapSeconds: TimeInterval
    private let cache: (any AnalysisCaching)?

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
                            return Self.analyzeStage1Photo(photo, cgImage: cgImage)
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
        datesByID.reserveCapacity(clusterablePhotos.count)
        for photo in clusterablePhotos {
            datesByID[photo.id] = photo.creationDate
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
            maxTimeGapSeconds: self.maxTimeGapSeconds
        )

        if options.includeCrossDayDuplicates && !Task.isCancelled && orderedIDs.count >= 2 {
            let strictThreshold = min(0.32, options.similarityThreshold * 0.55)
            rawClusters = Self.mergeCrossDayDuplicates(
                orderedIDs: orderedIDs,
                initialClusters: rawClusters,
                photosByID: analyzedByID,
                distances: computeFeatureDistance,
                strictThreshold: strictThreshold
            )
        }

        // Immediately drop feature prints to free RAM before Stage 2 deep analysis
        featurePrintsByID.removeAll(keepingCapacity: false)

        // MARK: Offline People Clustering (from cached/extracted 128×128 face crops)
        let personClusters: [PersonCluster]
        if !faceCropsByAssetID.isEmpty && !Task.isCancelled {
            let savedNames = await cache?.loadPersonNames() ?? [:]
            personClusters = Self.clusterFaceCrops(
                cropsByAssetID: faceCropsByAssetID,
                threshold: Self.defaultFaceClusterThreshold,
                minPhotosPerPerson: 2,
                savedNames: savedNames
            )
        } else {
            personClusters = []
        }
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

        progress(ScanProgress(phase: "Hoàn tất", completed: items.count, total: items.count))

        return ScanResult(
            totalScanned: items.count,
            junkItems: junkItems,
            similarGroups: similarGroups,
            durationSeconds: Date().timeIntervalSince(startTime),
            cachedHitsCount: cachedHitsCount,
            newlyAnalyzedCount: newlyAnalyzedCount,
            reclusteredFromCache: newlyAnalyzedCount == 0 && cachedHitsCount > 0,
            allScannedPhotos: allScannedPhotos,
            personClusters: personClusters
        )
    }

    // MARK: - Instant Reverse Visual Search (< 0.1s from SQLite Cache)

    public func findSimilarPhotos(
        to queryImage: CGImage,
        candidates: [PhotoItem],
        maxDistance: Float = 0.70,
        maxResults: Int = 120
    ) async -> [VisualSearchMatch] {
        guard !candidates.isEmpty else { return [] }
        guard let queryObservation = Self.computeFeaturePrint(for: queryImage) else {
            return []
        }

        let cachedPrints = await cache?.loadAllFeaturePrints() ?? [:]
        guard !cachedPrints.isEmpty else { return [] }

        return Self.matchFeaturePrints(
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
        guard !candidates.isEmpty else { return [] }
        let cachedPrints = await cache?.loadAllFeaturePrints() ?? [:]

        let queryObservation: SendableFeaturePrint?
        if let cachedData = cachedPrints[toAssetID],
           let obs = Self.unarchiveFeaturePrint(cachedData) {
            queryObservation = SendableFeaturePrint(observation: obs)
        } else if let cgImage = await imageLoader(toAssetID, Self.stage1ImageSize) {
            queryObservation = Self.computeFeaturePrint(for: cgImage)
        } else {
            queryObservation = nil
        }

        guard let queryObservation else { return [] }

        return Self.matchFeaturePrints(
            queryObservation: queryObservation,
            candidates: candidates,
            cachedPrints: cachedPrints,
            excludingAssetID: toAssetID,
            maxDistance: maxDistance,
            maxResults: maxResults
        )
    }

    public static func similarityPercent(for distance: Float) -> Int {
        let clamped = min(Double(max(0, distance)) / 1.4, 1.0)
        return max(0, min(100, Int(((1.0 - clamped) * 100.0).rounded())))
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

    private static func matchFeaturePrints(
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
            if Task.isCancelled { break }
            if candidate.id == excludingAssetID || candidate.isVideo { continue }
            guard let printData = cachedPrints[candidate.id] else { continue }

            let computedDistance: Float? = autoreleasepool {
                guard let obs = Self.unarchiveFeaturePrint(printData) else { return nil }
                var dist: Float = .greatestFiniteMagnitude
                do {
                    try queryObservation.observation.computeDistance(&dist, to: obs)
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
            if abs(lhs.distance - rhs.distance) > 1e-6 {
                return lhs.distance < rhs.distance
            }
            return lhs.id < rhs.id
        }

        let limit = max(1, maxResults)
        return matches.count > limit ? Array(matches.prefix(limit)) : matches
    }

    // MARK: - Interactive Multi-Seed People Matching (< 0.08s from SQLite Face Crops)

    public func matchPhotosForFaceSeeds(
        seedFaces: [FaceSeed],
        candidates: [PhotoItem],
        excludedAssetIDs: Set<String> = [],
        includedAssetIDs: Set<String> = [],
        threshold: Float = 0.42
    ) async -> [VisualSearchMatch] {
        guard !candidates.isEmpty else { return [] }
        guard !seedFaces.isEmpty || !includedAssetIDs.isEmpty else { return [] }

        let allFaceCrops = await cache?.loadAllFaceCrops() ?? [:]
        let candidateByID = Dictionary(
            uniqueKeysWithValues: candidates.filter { !$0.isVideo }.map { ($0.id, $0) }
        )

        var seedSamples: [FaceSample] = []
        var allSamples: [FaceSample] = []
        var observations: [FaceSample: SendableFeaturePrint] = [:]

        autoreleasepool {
            for seed in seedFaces {
                let sample = FaceSample(
                    assetID: seed.assetID,
                    faceIndex: seed.faceIndex,
                    boundingBox: seed.cgRect
                )
                seedSamples.append(sample)
                if let crops = allFaceCrops[seed.assetID],
                   seed.faceIndex >= 0,
                   seed.faceIndex < crops.count,
                   let obs = Self.unarchiveFeaturePrint(crops[seed.faceIndex].featurePrintData) {
                    observations[sample] = SendableFeaturePrint(observation: obs)
                }
            }

            for (assetID, _) in candidateByID {
                guard let crops = allFaceCrops[assetID], !crops.isEmpty else { continue }
                for (index, record) in crops.enumerated() {
                    let sample = FaceSample(
                        assetID: assetID,
                        faceIndex: index,
                        boundingBox: record.boundingBox
                    )
                    allSamples.append(sample)
                    if observations[sample] == nil,
                       let obs = Self.unarchiveFeaturePrint(record.featurePrintData) {
                        observations[sample] = SendableFeaturePrint(observation: obs)
                    }
                }
            }
        }

        let matched = Self.matchFaceSeeds(
            seedIDs: seedSamples,
            allSamples: allSamples,
            distances: { a, b in
                guard let obsA = observations[a], let obsB = observations[b] else { return nil }
                return autoreleasepool {
                    var dist: Float = .greatestFiniteMagnitude
                    do {
                        try obsA.observation.computeDistance(&dist, to: obsB.observation)
                        return dist
                    } catch {
                        return nil
                    }
                }
            },
            excludedAssetIDs: excludedAssetIDs,
            includedAssetIDs: includedAssetIDs,
            threshold: threshold
        )

        return matched.compactMap { entry in
            guard let photo = candidateByID[entry.assetID] else { return nil }
            return VisualSearchMatch(
                photo: photo,
                distance: entry.bestDistance,
                similarityPercent: Self.similarityPercent(for: entry.bestDistance)
            )
        }
    }

    /// Pure deterministic multi-seed face matching helper.
    /// Computes the minimum distance between any face in a photo and any seed face in `seedIDs`.
    /// Respects `excludedAssetIDs` (highest priority) and `includedAssetIDs` (guaranteed inclusion at distance 0).
    public static func matchFaceSeeds(
        seedIDs: [FaceSample],
        allSamples: [FaceSample],
        distances: (FaceSample, FaceSample) -> Float?,
        excludedAssetIDs: Set<String> = [],
        includedAssetIDs: Set<String> = [],
        threshold: Float = 0.42
    ) -> [(assetID: String, bestDistance: Float)] {
        var bestDistanceByAsset: [String: Float] = [:]

        // Manual inclusions always match with distance 0 (unless explicitly excluded)
        for assetID in includedAssetIDs where !excludedAssetIDs.contains(assetID) {
            bestDistanceByAsset[assetID] = 0.0
        }

        // Seed photos themselves always match with distance 0 (unless explicitly excluded)
        for seed in seedIDs where !excludedAssetIDs.contains(seed.assetID) {
            bestDistanceByAsset[seed.assetID] = 0.0
        }

        if !seedIDs.isEmpty {
            for sample in allSamples {
                if excludedAssetIDs.contains(sample.assetID) { continue }

                var minDist: Float = .greatestFiniteMagnitude
                for seed in seedIDs {
                    let dist: Float?
                    if sample.assetID == seed.assetID && sample.faceIndex == seed.faceIndex {
                        dist = 0.0
                    } else {
                        dist = distances(seed, sample) ?? distances(sample, seed)
                    }
                    if let dist, dist < minDist {
                        minDist = dist
                    }
                }

                if minDist <= threshold {
                    if let existing = bestDistanceByAsset[sample.assetID] {
                        if minDist < existing {
                            bestDistanceByAsset[sample.assetID] = minDist
                        }
                    } else {
                        bestDistanceByAsset[sample.assetID] = minDist
                    }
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

    // MARK: - Pure Testable Algorithms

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

        // 2. Filter by selected people (allSelected = intersection for couple/group shots, anySelected = union)
        if !options.selectedPersonIDs.isEmpty {
            let clustersByID = Dictionary(uniqueKeysWithValues: personClusters.map { ($0.id, Set($0.assetIDs)) })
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

            eligible = eligible.filter { allowedIDs.contains($0.id) }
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
            // Use equal-time buckets when timeline spreads nicely; fall back to equal-index strata if heavily clustered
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

        // Pick best photo per populated bucket
        var picked: [PhotoItem] = []
        var pickedIDs = Set<String>()
        picked.reserveCapacity(targetCount)

        for bucket in buckets where !bucket.isEmpty {
            if let winner = bucket.max(by: Self.storyPhotoLowerPriority) {
                picked.append(winner)
                pickedIDs.insert(winner.id)
            }
        }

        // Backfill remaining slots from best unpicked photos so final count == targetCount
        if picked.count < targetCount {
            let remaining = chronological
                .filter { !pickedIDs.contains($0.id) }
                .sorted { !Self.storyPhotoLowerPriority($0, $1) }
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

    private static func storyPhotoLowerPriority(_ lhs: PhotoItem, _ rhs: PhotoItem) -> Bool {
        let epsilon = 1e-6
        let scoreDiff = lhs.qualityScore - rhs.qualityScore
        if abs(scoreDiff) > epsilon {
            return scoreDiff < 0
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
        savedNames: [String: String] = [:]
    ) -> [PersonCluster] {
        guard samples.count >= minPhotosPerPerson else { return [] }

        let sortedSamples = samples.sorted { lhs, rhs in
            if lhs.assetID != rhs.assetID { return lhs.assetID < rhs.assetID }
            return lhs.faceIndex < rhs.faceIndex
        }

        struct RawPersonCluster {
            let anchorSample: FaceSample
            var coreMembers: [(sample: FaceSample, distanceToAnchor: Float)]
            var assetIDs: [String]
            var assetSet: Set<String>
        }

        var clusters: [RawPersonCluster] = []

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

            if let matchIdx = bestIndex {
                clusters[matchIdx].assetIDs.append(sample.assetID)
                clusters[matchIdx].assetSet.insert(sample.assetID)
                clusters[matchIdx].coreMembers.append((sample: sample, distanceToAnchor: bestDistance))
            } else {
                clusters.append(
                    RawPersonCluster(
                        anchorSample: sample,
                        coreMembers: [(sample: sample, distanceToAnchor: 0.0)],
                        assetIDs: [sample.assetID],
                        assetSet: [sample.assetID]
                    )
                )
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

            // Choose sharpest/largest face ONLY among tight core members near anchorSample (never a borderline match)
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
                assetIDs: cluster.assetIDs
            )
        }
    }

    public static func clusterFaceCrops(
        cropsByAssetID: [String: [FaceCropRecord]],
        threshold: Float = VisionAnalyzerService.defaultFaceClusterThreshold,
        minPhotosPerPerson: Int = 2,
        savedNames: [String: String] = [:]
    ) -> [PersonCluster] {
        var samples: [FaceSample] = []
        var observations: [FaceSample: SendableFeaturePrint] = [:]

        for (assetID, records) in cropsByAssetID {
            for (idx, record) in records.enumerated() {
                guard let obs = Self.unarchiveFeaturePrint(record.featurePrintData) else { continue }
                let sample = FaceSample(assetID: assetID, faceIndex: idx, boundingBox: record.boundingBox)
                samples.append(sample)
                observations[sample] = SendableFeaturePrint(observation: obs)
            }
        }

        guard samples.count >= minPhotosPerPerson else { return [] }

        return clusterFaceCrops(
            samples: samples,
            distances: { a, b in
                guard let obsA = observations[a], let obsB = observations[b] else { return nil }
                return autoreleasepool {
                    var dist: Float = .greatestFiniteMagnitude
                    do {
                        try obsA.observation.computeDistance(&dist, to: obsB.observation)
                        return dist
                    } catch {
                        return nil
                    }
                }
            },
            threshold: threshold,
            minPhotosPerPerson: minPhotosPerPerson,
            savedNames: savedNames
        )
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
        maxTimeGapSeconds: TimeInterval = VisionAnalyzerService.defaultMaxTimeGapSeconds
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
            var lastMemberID: String
            var latestDate: Date?
        }

        func distanceToCluster(_ cluster: Cluster, candidateID: String) -> Float? {
            let repDist = distances(cluster.representativeID, candidateID)
                ?? distances(candidateID, cluster.representativeID)

            let lastDist: Float?
            if cluster.lastMemberID != cluster.representativeID {
                lastDist = distances(cluster.lastMemberID, candidateID)
                    ?? distances(candidateID, cluster.lastMemberID)
            } else {
                lastDist = nil
            }

            switch (repDist, lastDist) {
            case let (r?, l?): return min(r, l)
            case let (r?, nil): return r
            case let (nil, l?): return l
            case (nil, nil): return nil
            }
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
                clusters[matchIndex].lastMemberID = id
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
                        lastMemberID: id,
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
        guard let first = items.first else { return "" }
        let epsilon = 1e-6
        let closedEyeSafetyMargin = 0.15

        let best = items.dropFirst().reduce(first) { currentBest, candidate in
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
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data)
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

    // MARK: - Stage 1 Lightweight Analysis (299×299, FeaturePrint + Aesthetics + Classify + FaceRectangles)

    private static func analyzeStage1Photo(_ photo: PhotoItem, cgImage: CGImage?) -> Stage1PhotoOutcome {
        guard let cgImage else {
            return Stage1PhotoOutcome(item: photo, featurePrint: nil, junkItem: nil, stats: nil, cachedEntry: nil, faceCrops: [])
        }

        return autoreleasepool {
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

            let rawLabels: [(identifier: String, confidence: Float)] = (classifyRequest.results ?? [])
                .map { ($0.identifier, $0.confidence) }
            let categories = Self.mapClassificationLabels(
                rawLabels,
                hasFaces: hasDetectedFaces,
                isVideo: photo.isVideo
            )

            // Extract up to 2 largest face crops (128×128) for offline People clustering
            let significantFaces = faceObservations
                .filter { $0.boundingBox.width >= 0.06 && $0.boundingBox.height >= 0.06 }
                .sorted { ($0.boundingBox.width * $0.boundingBox.height) > ($1.boundingBox.width * $1.boundingBox.height) }
                .prefix(2)

            var faceCrops: [FaceCropRecord] = []
            for face in significantFaces {
                if let crop = Self.cropAndResizeFace(
                    from: cgImage,
                    visionBoundingBox: face.boundingBox,
                    targetEdge: Self.faceCropImageSize
                ),
                   let cropFP = Self.computeFeaturePrint(for: crop),
                   let cropData = Self.archiveFeaturePrint(cropFP.observation) {
                    faceCrops.append(FaceCropRecord(boundingBox: face.boundingBox, featurePrintData: cropData))
                }
            }

            let pixelWidth = photo.pixelWidth > 0 ? photo.pixelWidth : cgImage.width
            let pixelHeight = photo.pixelHeight > 0 ? photo.pixelHeight : cgImage.height

            let (qualityScore, breakdown) = buildScoreAndBreakdown(
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                aestheticScore: aestheticScore,
                faceQualityNorm: nil,
                faceSharpnessNorm: nil,
                eyesOpenScore: nil,
                hasClosedEyes: false,
                faceCount: faceObservations.count,
                stats: stats
            )

            var updatedPhoto = photo
            updatedPhoto.qualityScore = qualityScore
            updatedPhoto.aestheticScore = aestheticScore
            updatedPhoto.faceQualityScore = nil
            updatedPhoto.hasFaces = hasDetectedFaces
            updatedPhoto.scoreBreakdown = breakdown
            updatedPhoto.categories = categories

            let junkItem = classifyLowQualityJunk(
                photo: updatedPhoto,
                isUtility: isUtility,
                aestheticScore: aestheticScore,
                stats: stats
            )

            let cachedEntry = CachedPhotoAnalysis(
                assetID: photo.id,
                cacheVersion: Self.currentCacheVersion,
                modificationTimestamp: photo.modificationDate?.timeIntervalSince1970,
                stage1Done: true,
                stage2Done: false,
                featurePrintData: featurePrintData,
                aestheticScore: aestheticScore,
                isUtility: isUtility,
                laplacianVariance: stats.laplacianVariance,
                meanLuma: stats.meanLuma,
                lumaStdDev: stats.lumaStdDev,
                qualityScore: qualityScore,
                faceQualityScore: nil,
                hasFaces: hasDetectedFaces,
                scoreBreakdown: breakdown,
                categories: categories,
                faceCrops: faceCrops
            )

            return Stage1PhotoOutcome(
                item: updatedPhoto,
                featurePrint: featurePrint,
                junkItem: junkItem,
                stats: stats,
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
                faceCrops: existingCacheEntry?.faceCrops ?? []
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
        targetEdge: Int
    ) -> CGImage? {
        // Inset slightly (-5%) so background wall/hair doesn't dominate face feature prints
        guard let cropped = cropFaceRegion(from: cgImage, visionBoundingBox: visionBoundingBox, marginRatio: -0.05) else {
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
