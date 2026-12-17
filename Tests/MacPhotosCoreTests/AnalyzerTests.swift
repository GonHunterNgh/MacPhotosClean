import XCTest
import CoreGraphics
import AVFoundation
import SQLite3
@testable import MacPhotosCore

final class AnalyzerTests: XCTestCase {

    // MARK: - clusterByDistance Tests

    func testClusterByDistance_clustersWithinThresholdAndTimeWindow() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let ids = ["p1", "p2", "p3"]
        let dates: [String: Date?] = [
            "p1": base,
            "p2": base.addingTimeInterval(15),
            "p3": base.addingTimeInterval(45)
        ]

        let clusters = VisionAnalyzerService.clusterByDistance(
            ids: ids,
            dates: dates,
            distances: { a, b in
                let pair = Set([a, b])
                if pair == Set(["p1", "p2"]) { return 0.20 }
                if pair == Set(["p1", "p3"]) { return 0.45 }
                return 0.90
            },
            threshold: 0.65,
            maxTimeGapSeconds: 3600
        )

        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters.first, ["p1", "p2", "p3"])
    }

    func testClusterByDistance_separatesBeyondDistanceThreshold() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let ids = ["a1", "a2", "b1", "b2"]
        let dates: [String: Date?] = [
            "a1": base,
            "a2": base.addingTimeInterval(5),
            "b1": base.addingTimeInterval(10),
            "b2": base.addingTimeInterval(15)
        ]

        let clusters = VisionAnalyzerService.clusterByDistance(
            ids: ids,
            dates: dates,
            distances: { a, b in
                let pair = Set([a, b])
                if pair == Set(["a1", "a2"]) { return 0.30 }
                if pair == Set(["b1", "b2"]) { return 0.25 }
                return 0.95
            },
            threshold: 0.65,
            maxTimeGapSeconds: 3600
        )

        XCTAssertEqual(clusters.count, 2)
        XCTAssertEqual(clusters[0], ["a1", "a2"])
        XCTAssertEqual(clusters[1], ["b1", "b2"])
    }

    func testClusterByDistance_separatesBeyondTimeGap() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let ids = ["p1", "p2", "p3", "p4"]
        let dates: [String: Date?] = [
            "p1": base,
            "p2": base.addingTimeInterval(20),
            "p3": base.addingTimeInterval(7200), // 2 hours later (> 1h gap)
            "p4": base.addingTimeInterval(7210)
        ]

        // Visually identical across all pairs, but separated by 2 hours
        let clusters = VisionAnalyzerService.clusterByDistance(
            ids: ids,
            dates: dates,
            distances: { _, _ in 0.05 },
            threshold: 0.65,
            maxTimeGapSeconds: 3600
        )

        XCTAssertEqual(clusters.count, 2)
        XCTAssertEqual(clusters[0], ["p1", "p2"])
        XCTAssertEqual(clusters[1], ["p3", "p4"])
    }

    func testClusterByDistance_excludesSingletons() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let ids = ["solo1", "pair1", "pair2", "solo2"]
        let dates: [String: Date?] = [
            "solo1": base,
            "pair1": base.addingTimeInterval(10),
            "pair2": base.addingTimeInterval(20),
            "solo2": base.addingTimeInterval(30)
        ]

        let clusters = VisionAnalyzerService.clusterByDistance(
            ids: ids,
            dates: dates,
            distances: { a, b in
                Set([a, b]) == Set(["pair1", "pair2"]) ? 0.15 : 1.50
            },
            threshold: 0.65,
            maxTimeGapSeconds: 3600
        )

        XCTAssertEqual(clusters, [["pair1", "pair2"]])
    }

    func testClusterByDistance_handlesEmptyAndSingleInput() {
        let emptyClusters = VisionAnalyzerService.clusterByDistance(
            ids: [],
            dates: [:],
            distances: { _, _ in 0.0 },
            threshold: 0.65
        )
        XCTAssertTrue(emptyClusters.isEmpty)

        let singleClusters = VisionAnalyzerService.clusterByDistance(
            ids: ["only-one"],
            dates: ["only-one": Date()],
            distances: { _, _ in 0.0 },
            threshold: 0.65
        )
        XCTAssertTrue(singleClusters.isEmpty)
    }

    func testClusterByDistance_handlesMissingDates() {
        let ids = ["n1", "n2", "n3"]
        let dates: [String: Date?] = [
            "n1": nil,
            "n2": nil,
            "n3": nil
        ]

        let clusters = VisionAnalyzerService.clusterByDistance(
            ids: ids,
            dates: dates,
            distances: { a, b in
                Set([a, b]) == Set(["n1", "n2"]) ? 0.12 : 1.20
            },
            threshold: 0.65,
            maxTimeGapSeconds: 3600
        )

        XCTAssertEqual(clusters, [["n1", "n2"]])
    }

    func testClusterByDistance_picksClosestRepresentative() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let ids = ["c1", "c2", "target"]
        let dates: [String: Date?] = [
            "c1": base,
            "c2": base.addingTimeInterval(10),
            "target": base.addingTimeInterval(20)
        ]

        let clusters = VisionAnalyzerService.clusterByDistance(
            ids: ids,
            dates: dates,
            distances: { a, b in
                let pair = Set([a, b])
                if pair == Set(["c1", "c2"]) { return 1.0 }
                if pair == Set(["c1", "target"]) { return 0.50 }
                if pair == Set(["c2", "target"]) { return 0.10 }
                return 1.0
            },
            threshold: 0.65,
            maxTimeGapSeconds: 3600
        )

        XCTAssertEqual(clusters, [["c2", "target"]])
    }

    func testClusterByDistance_burstChainLinksViaLastMemberID() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let ids = ["A", "B", "C"]
        let dates: [String: Date?] = [
            "A": base,
            "B": base.addingTimeInterval(2),
            "C": base.addingTimeInterval(4)
        ]

        // Gradual angle shift: A~B (0.40), B~C (0.40), but A~C (0.95 > threshold 0.65)
        let clusters = VisionAnalyzerService.clusterByDistance(
            ids: ids,
            dates: dates,
            distances: { a, b in
                let pair = Set([a, b])
                if pair == Set(["A", "B"]) { return 0.40 }
                if pair == Set(["B", "C"]) { return 0.40 }
                if pair == Set(["A", "C"]) { return 0.95 }
                return 1.20
            },
            threshold: 0.65,
            maxTimeGapSeconds: 3600
        )

        XCTAssertEqual(clusters, [["A", "B", "C"]])
    }

    // MARK: - computeEyeAspectRatio Tests

    func testComputeEyeAspectRatio_openEyeReturnsHighEAR() {
        // Horizontal open eye: width = 1.0, upper y = +0.20, lower y = -0.20 -> EAR = 0.40
        let openEye: [CGPoint] = [
            CGPoint(x: 0.0, y: 0.5),
            CGPoint(x: 0.33, y: 0.70),
            CGPoint(x: 0.66, y: 0.70),
            CGPoint(x: 1.0, y: 0.5),
            CGPoint(x: 0.66, y: 0.30),
            CGPoint(x: 0.33, y: 0.30)
        ]

        let ear = VisionAnalyzerService.computeEyeAspectRatio(points: openEye)
        XCTAssertNotNil(ear)
        XCTAssertEqual(ear ?? 0, 0.40, accuracy: 0.01)
        XCTAssertGreaterThan(ear ?? 0, VisionAnalyzerService.closedEyeEARThreshold)
    }

    func testComputeEyeAspectRatio_isRotationInvariant() {
        let basePoints: [CGPoint] = [
            CGPoint(x: 0.0, y: 0.0),
            CGPoint(x: 0.33, y: 0.18),
            CGPoint(x: 0.66, y: 0.18),
            CGPoint(x: 1.0, y: 0.0),
            CGPoint(x: 0.66, y: -0.18),
            CGPoint(x: 0.33, y: -0.18)
        ]
        let angle = Double.pi / 5.0 // 36 degrees head tilt
        let rotated = basePoints.map { pt in
            CGPoint(
                x: pt.x * cos(angle) - pt.y * sin(angle),
                y: pt.x * sin(angle) + pt.y * cos(angle)
            )
        }

        let baseEAR = VisionAnalyzerService.computeEyeAspectRatio(points: basePoints)
        let rotatedEAR = VisionAnalyzerService.computeEyeAspectRatio(points: rotated)
        XCTAssertNotNil(baseEAR)
        XCTAssertNotNil(rotatedEAR)
        XCTAssertEqual(baseEAR ?? 0, rotatedEAR ?? 0, accuracy: 1e-4)
    }

    func testComputeEyeAspectRatio_closedOrBlinkingEyeReturnsLowEAR() {
        // Blinking/closed eye slit: width = 1.0, vertical opening = 0.06 -> EAR = 0.06 < 0.18
        let closedEye: [CGPoint] = [
            CGPoint(x: 0.0, y: 0.50),
            CGPoint(x: 0.33, y: 0.53),
            CGPoint(x: 0.66, y: 0.53),
            CGPoint(x: 1.0, y: 0.50),
            CGPoint(x: 0.66, y: 0.47),
            CGPoint(x: 0.33, y: 0.47)
        ]

        let ear = VisionAnalyzerService.computeEyeAspectRatio(points: closedEye)
        XCTAssertNotNil(ear)
        XCTAssertEqual(ear ?? 1, 0.06, accuracy: 0.01)
        XCTAssertLessThan(ear ?? 1, VisionAnalyzerService.closedEyeEARThreshold)
    }

    func testComputeEyeAspectRatio_invalidOrDegeneratePointsReturnNil() {
        XCTAssertNil(VisionAnalyzerService.computeEyeAspectRatio(points: []))
        XCTAssertNil(VisionAnalyzerService.computeEyeAspectRatio(points: [
            CGPoint(x: 0, y: 0),
            CGPoint(x: 0.5, y: 0.1),
            CGPoint(x: 1.0, y: 0)
        ]))
        // Degenerate zero-width eye (all identical points)
        let identical = Array(repeating: CGPoint(x: 0.5, y: 0.5), count: 6)
        XCTAssertNil(VisionAnalyzerService.computeEyeAspectRatio(points: identical))
    }

    // MARK: - selectBestPhotoID Tests

    func testSelectBestPhotoID_eyesOpenPortraitBeatsClosedEyesShot() {
        let openBreakdown = PhotoScoreBreakdown(
            aestheticNorm: 0.72,
            sharpnessNorm: 0.75,
            faceQualityNorm: 0.78,
            faceSharpnessNorm: 0.80,
            eyesOpenScore: 0.85,
            hasClosedEyes: false,
            faceCount: 1,
            resolutionNorm: 1.0,
            exposurePenalty: 0.0,
            summaryTags: ["Mặt nét", "Mắt mở", "Thẩm mỹ cao"]
        )
        let closedBreakdown = PhotoScoreBreakdown(
            aestheticNorm: 0.82,
            sharpnessNorm: 0.80,
            faceQualityNorm: 0.80,
            faceSharpnessNorm: 0.82,
            eyesOpenScore: 0.08,
            hasClosedEyes: true,
            faceCount: 1,
            resolutionNorm: 1.0,
            exposurePenalty: 0.0,
            summaryTags: ["Nhắm mắt", "Mặt nét"]
        )

        // Even if closed-eyes photo has a slightly higher raw score (within 0.15 safety margin),
        // eyes-open portrait must win recommendedKeepID.
        let closedEyesShot = PhotoItem(
            id: "blinking",
            pixelWidth: 4000,
            pixelHeight: 3000,
            isFavorite: true,
            qualityScore: 0.82,
            hasFaces: true,
            scoreBreakdown: closedBreakdown
        )
        let sharpOpenShot = PhotoItem(
            id: "eyes-open",
            pixelWidth: 4000,
            pixelHeight: 3000,
            isFavorite: false,
            qualityScore: 0.74,
            hasFaces: true,
            scoreBreakdown: openBreakdown
        )

        XCTAssertEqual(
            VisionAnalyzerService.selectBestPhotoID(in: [closedEyesShot, sharpOpenShot]),
            "eyes-open"
        )
        XCTAssertEqual(
            VisionAnalyzerService.selectBestPhotoID(in: [sharpOpenShot, closedEyesShot]),
            "eyes-open"
        )
    }

    func testSelectBestPhotoID_picksHighestQualityScore() {
        let items = [
            PhotoItem(id: "low", pixelWidth: 4000, pixelHeight: 3000, qualityScore: 0.42),
            PhotoItem(id: "high", pixelWidth: 4000, pixelHeight: 3000, qualityScore: 0.88),
            PhotoItem(id: "mid", pixelWidth: 4000, pixelHeight: 3000, qualityScore: 0.65)
        ]

        XCTAssertEqual(VisionAnalyzerService.selectBestPhotoID(in: items), "high")
    }

    func testSelectBestPhotoID_handlesFavoriteTieBreaking() {
        let items = [
            PhotoItem(id: "regular", pixelWidth: 4000, pixelHeight: 3000, isFavorite: false, qualityScore: 0.80),
            PhotoItem(id: "favorite", pixelWidth: 2000, pixelHeight: 1500, isFavorite: true, qualityScore: 0.80)
        ]

        XCTAssertEqual(VisionAnalyzerService.selectBestPhotoID(in: items), "favorite")
    }

    func testSelectBestPhotoID_handlesResolutionTieBreakingWhenNotFavorite() {
        let items = [
            PhotoItem(id: "small", pixelWidth: 1000, pixelHeight: 1000, isFavorite: false, qualityScore: 0.75),
            PhotoItem(id: "large", pixelWidth: 4000, pixelHeight: 3000, isFavorite: false, qualityScore: 0.75)
        ]

        XCTAssertEqual(VisionAnalyzerService.selectBestPhotoID(in: items), "large")
    }

    func testSelectBestPhotoID_handlesSingleItemAndEmpty() {
        let single = PhotoItem(id: "solo", qualityScore: 0.1)
        XCTAssertEqual(VisionAnalyzerService.selectBestPhotoID(in: [single]), "solo")
        XCTAssertEqual(VisionAnalyzerService.selectBestPhotoID(in: []), "")
    }

    // MARK: - Junk Classification & End-to-End Pipeline Tests

    func testAnalyze_classifiesScreenshotsLargeVideosAndDarkLowQualityPhotos() async {
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        let screenshot = PhotoItem(
            id: "shot-1",
            creationDate: base,
            pixelWidth: 1179,
            pixelHeight: 2556,
            isScreenshot: true,
            estimatedFileSize: 800_000
        )
        let bigVideoBySize = PhotoItem(
            id: "vid-big-size",
            creationDate: base.addingTimeInterval(5),
            pixelWidth: 3840,
            pixelHeight: 2160,
            isVideo: true,
            duration: 12,
            estimatedFileSize: 65_000_000
        )
        let bigVideoByDuration = PhotoItem(
            id: "vid-long",
            creationDate: base.addingTimeInterval(10),
            pixelWidth: 1920,
            pixelHeight: 1080,
            isVideo: true,
            duration: 45,
            estimatedFileSize: 20_000_000
        )
        let shortSmallVideo = PhotoItem(
            id: "vid-small",
            creationDate: base.addingTimeInterval(15),
            pixelWidth: 1280,
            pixelHeight: 720,
            isVideo: true,
            duration: 5,
            estimatedFileSize: 4_000_000
        )
        let pocketDarkPhoto = PhotoItem(
            id: "dark-1",
            creationDate: base.addingTimeInterval(20),
            pixelWidth: 4032,
            pixelHeight: 3024,
            estimatedFileSize: 1_200_000
        )

        let blackImage = Self.makeSolidCGImage(width: 128, height: 128, red: 2, green: 2, blue: 2)
        let service = VisionAnalyzerService(maxConcurrency: 2)

        let result = await service.analyze(
            items: [screenshot, bigVideoBySize, bigVideoByDuration, shortSmallVideo, pocketDarkPhoto],
            imageLoader: { id, _ in
                if id == "dark-1" {
                    return blackImage
                }
                return nil
            },
            similarityThreshold: 0.65,
            progress: { _ in }
        )

        XCTAssertEqual(result.totalScanned, 5)

        let junkByID = Dictionary(uniqueKeysWithValues: result.junkItems.map { ($0.id, $0) })
        XCTAssertEqual(junkByID["shot-1"]?.category, .screenshot)
        XCTAssertEqual(junkByID["vid-big-size"]?.category, .largeVideo)
        XCTAssertEqual(junkByID["vid-long"]?.category, .largeVideo)
        XCTAssertNil(junkByID["vid-small"], "Short small video should not be flagged as junk")
        XCTAssertEqual(junkByID["dark-1"]?.category, .blurryOrLowQuality)
        XCTAssertTrue(result.similarGroups.isEmpty)
    }

    func testAnalyze_groupsIdenticalPatternedPhotosAndSelectsBest() async {
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        let photoA = PhotoItem(
            id: "burst-1",
            creationDate: base,
            pixelWidth: 2000,
            pixelHeight: 1500,
            isFavorite: false
        )
        let photoB = PhotoItem(
            id: "burst-2",
            creationDate: base.addingTimeInterval(3),
            pixelWidth: 4000,
            pixelHeight: 3000,
            isFavorite: true
        )

        let richImage = Self.makeCheckerboardCGImage(width: 256, height: 256, tileSize: 16)
        let service = VisionAnalyzerService(maxConcurrency: 2)

        let result = await service.analyze(
            items: [photoA, photoB],
            imageLoader: { _, _ in richImage },
            similarityThreshold: 0.65,
            progress: { _ in }
        )

        XCTAssertEqual(result.totalScanned, 2)
        XCTAssertEqual(result.similarGroups.count, 1)
        guard let group = result.similarGroups.first else {
            XCTFail("Expected one similar group for identical images")
            return
        }
        XCTAssertEqual(Set(group.items.map(\.id)), Set(["burst-1", "burst-2"]))
        // Higher resolution + favorite on identical image must win recommendedKeepID
        XCTAssertEqual(group.recommendedKeepID, "burst-2")
        XCTAssertEqual(group.captureDate, base)
        XCTAssertNotNil(group.items.first?.scoreBreakdown)
    }

    func testAnalyze_crossDayDuplicatesGroupedOnlyWhenEnabled() async {
        let day1 = Date(timeIntervalSince1970: 1_700_000_000)
        let day3 = day1.addingTimeInterval(48 * 3600) // 48 hours apart (> 24h)

        let photoDay1 = PhotoItem(
            id: "orig-day1",
            creationDate: day1,
            pixelWidth: 3000,
            pixelHeight: 2000
        )
        let photoDay3 = PhotoItem(
            id: "resaved-day3",
            creationDate: day3,
            pixelWidth: 1500,
            pixelHeight: 1000 // Same 3:2 aspect ratio, e.g. Messenger/Zalo re-save
        )

        let identicalPattern = Self.makeCheckerboardCGImage(width: 256, height: 256, tileSize: 16)
        let service = VisionAnalyzerService(maxConcurrency: 2)

        let disabledResult = await service.analyze(
            items: [photoDay1, photoDay3],
            imageLoader: { _, _ in identicalPattern },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: false, maxConcurrency: 2),
            progress: { _ in }
        )
        XCTAssertTrue(
            disabledResult.similarGroups.isEmpty,
            "Photos >24h apart must remain ungrouped when includeCrossDayDuplicates is false"
        )

        let enabledResult = await service.analyze(
            items: [photoDay1, photoDay3],
            imageLoader: { _, _ in identicalPattern },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: true, maxConcurrency: 2),
            progress: { _ in }
        )
        XCTAssertEqual(enabledResult.similarGroups.count, 1)
        XCTAssertEqual(
            Set(enabledResult.similarGroups.first?.items.map(\.id) ?? []),
            Set(["orig-day1", "resaved-day3"])
        )
    }

    func testAnalyze_twoStageCascadeLoads299InStage1And512OnlyForGroupedPhotos() async {
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        let dup1 = PhotoItem(id: "dup-1", creationDate: base, pixelWidth: 3000, pixelHeight: 2000)
        let dup2 = PhotoItem(id: "dup-2", creationDate: base.addingTimeInterval(5), pixelWidth: 3000, pixelHeight: 2000)
        let solo = PhotoItem(id: "solo", creationDate: base.addingTimeInterval(10000), pixelWidth: 3000, pixelHeight: 2000)

        let dupImage = Self.makeCheckerboardCGImage(width: 256, height: 256, tileSize: 16)
        let soloImage = Self.makeDiagonalStripesCGImage(width: 256, height: 256)

        final class SizeRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var map: [String: [CGSize]] = [:]

            func record(id: String, size: CGSize) {
                lock.lock()
                map[id, default: []].append(size)
                lock.unlock()
            }

            func sizes(for id: String) -> [CGSize] {
                lock.lock()
                defer { lock.unlock() }
                return map[id] ?? []
            }
        }

        let recorder = SizeRecorder()
        let service = VisionAnalyzerService(maxConcurrency: 2)

        let result = await service.analyze(
            items: [dup1, dup2, solo],
            imageLoader: { id, size in
                recorder.record(id: id, size: size)
                return id == "solo" ? soloImage : dupImage
            },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: false, maxConcurrency: 2),
            progress: { _ in }
        )

        XCTAssertEqual(result.similarGroups.count, 1)
        // Stage 1: every photo requested at 299x299; Stage 2: 512x512 ONLY for grouped photos!
        XCTAssertEqual(recorder.sizes(for: "solo"), [VisionAnalyzerService.stage1ImageSize])
        XCTAssertEqual(
            recorder.sizes(for: "dup-1"),
            [VisionAnalyzerService.stage1ImageSize, VisionAnalyzerService.stage2ImageSize]
        )
        XCTAssertEqual(
            recorder.sizes(for: "dup-2"),
            [VisionAnalyzerService.stage1ImageSize, VisionAnalyzerService.stage2ImageSize]
        )
    }

    // MARK: - v3 Persistent Incremental SQLite Cache Tests

    func testCache_coldToWarm100PercentHitWithZeroImageLoads() async throws {
        let dbURL = Self.makeTempSQLiteURL()
        defer { Self.cleanupTempSQLiteFiles(at: dbURL) }

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let modDate = Date(timeIntervalSince1970: 1_700_000_500)

        let dup1 = PhotoItem(id: "cache-dup-1", creationDate: base, modificationDate: modDate, pixelWidth: 2000, pixelHeight: 1500)
        let dup2 = PhotoItem(id: "cache-dup-2", creationDate: base.addingTimeInterval(5), modificationDate: modDate, pixelWidth: 4000, pixelHeight: 3000, isFavorite: true)
        let darkJunk = PhotoItem(id: "cache-dark", creationDate: base.addingTimeInterval(10_000), modificationDate: modDate, pixelWidth: 3000, pixelHeight: 2000)
        let items = [dup1, dup2, darkJunk]

        let patternImg = Self.makeCheckerboardCGImage(width: 256, height: 256, tileSize: 16)
        let blackImg = Self.makeSolidCGImage(width: 128, height: 128, red: 2, green: 2, blue: 2)

        final class CallCounter: @unchecked Sendable {
            private let lock = NSLock()
            private var calls: [(String, CGSize)] = []

            func record(_ id: String, _ size: CGSize) {
                lock.lock()
                calls.append((id, size))
                lock.unlock()
            }

            func allCalls() -> [(String, CGSize)] {
                lock.lock()
                defer { lock.unlock() }
                return calls
            }
        }

        let store = AnalysisCacheStore(databaseURL: dbURL)

        // 1st Run (Cold): analyzes all 3 photos and persists both Stage 1 & Stage 2 to SQLite
        let coldCounter = CallCounter()
        let coldService = VisionAnalyzerService(maxConcurrency: 2, cache: store)
        let coldResult = await coldService.analyze(
            items: items,
            imageLoader: { id, size in
                coldCounter.record(id, size)
                return id == "cache-dark" ? blackImg : patternImg
            },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: false, maxConcurrency: 2),
            progress: { _ in }
        )

        XCTAssertEqual(coldResult.cachedHitsCount, 0)
        XCTAssertEqual(coldResult.newlyAnalyzedCount, 3)
        XCTAssertFalse(coldResult.reclusteredFromCache)
        XCTAssertGreaterThan(coldCounter.allCalls().count, 0)
        XCTAssertEqual(coldResult.similarGroups.count, 1)
        XCTAssertEqual(coldResult.junkItems.map(\.id), ["cache-dark"])

        // 2nd Run (Warm) with a brand-new VisionAnalyzerService sharing the same SQLite store
        let warmCounter = CallCounter()
        let warmService = VisionAnalyzerService(maxConcurrency: 2, cache: store)
        let warmResult = await warmService.analyze(
            items: items,
            imageLoader: { id, size in
                warmCounter.record(id, size)
                return id == "cache-dark" ? blackImg : patternImg
            },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: false, maxConcurrency: 2),
            progress: { _ in }
        )

        XCTAssertEqual(warmCounter.allCalls().count, 0, "Warm cache hit must invoke imageLoader ZERO times")
        XCTAssertEqual(warmResult.cachedHitsCount, 3)
        XCTAssertEqual(warmResult.newlyAnalyzedCount, 0)
        XCTAssertTrue(warmResult.reclusteredFromCache)
        XCTAssertEqual(warmResult.similarGroups.count, coldResult.similarGroups.count)
        XCTAssertEqual(
            Set(warmResult.similarGroups.first?.items.map(\.id) ?? []),
            Set(coldResult.similarGroups.first?.items.map(\.id) ?? [])
        )
        XCTAssertEqual(
            warmResult.similarGroups.first?.recommendedKeepID,
            coldResult.similarGroups.first?.recommendedKeepID
        )
        XCTAssertEqual(warmResult.junkItems.map(\.id), coldResult.junkItems.map(\.id))
        XCTAssertEqual(warmResult.junkItems.first?.category, .blurryOrLowQuality)
    }

    func testCache_incrementalSyncAnalyzesOnlyNewAndModifiedPhotosAndPreservesOtherEntries() async {
        let dbURL = Self.makeTempSQLiteURL()
        defer { Self.cleanupTempSQLiteFiles(at: dbURL) }

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let initialMod = Date(timeIntervalSince1970: 1_700_000_100)
        let updatedMod = Date(timeIntervalSince1970: 1_700_009_999)

        let p1 = PhotoItem(id: "inc-1", creationDate: base, modificationDate: initialMod, pixelWidth: 3000, pixelHeight: 2000)
        let p2 = PhotoItem(id: "inc-2", creationDate: base.addingTimeInterval(5), modificationDate: initialMod, pixelWidth: 3000, pixelHeight: 2000)
        let solo = PhotoItem(id: "inc-solo", creationDate: base.addingTimeInterval(20_000), modificationDate: initialMod, pixelWidth: 3000, pixelHeight: 2000)

        let patternImg = Self.makeCheckerboardCGImage(width: 256, height: 256, tileSize: 16)
        let stripesImg = Self.makeDiagonalStripesCGImage(width: 256, height: 256)

        final class IDRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var ids: [String] = []

            func record(_ id: String) {
                lock.lock()
                ids.append(id)
                lock.unlock()
            }

            func recordedSet() -> Set<String> {
                lock.lock()
                defer { lock.unlock() }
                return Set(ids)
            }
        }

        let store = AnalysisCacheStore(databaseURL: dbURL)
        let service = VisionAnalyzerService(maxConcurrency: 2, cache: store)

        // Initial scan caches p1, p2, solo
        _ = await service.analyze(
            items: [p1, p2, solo],
            imageLoader: { id, _ in id == "inc-solo" ? stripesImg : patternImg },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: false, maxConcurrency: 2),
            progress: { _ in }
        )

        // 2nd scan: p1 & p2 unchanged; solo has bumped modificationDate; inc-new is brand new
        let soloModified = PhotoItem(id: "inc-solo", creationDate: base.addingTimeInterval(20_000), modificationDate: updatedMod, pixelWidth: 3000, pixelHeight: 2000)
        let brandNew = PhotoItem(id: "inc-new", creationDate: base.addingTimeInterval(40_000), modificationDate: updatedMod, pixelWidth: 3000, pixelHeight: 2000)

        let incRecorder = IDRecorder()
        let incResult = await service.analyze(
            items: [p1, p2, soloModified, brandNew],
            imageLoader: { id, _ in
                incRecorder.record(id)
                return (id == "inc-solo" || id == "inc-new") ? stripesImg : patternImg
            },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: false, maxConcurrency: 2),
            progress: { _ in }
        )

        XCTAssertEqual(incResult.cachedHitsCount, 2)
        XCTAssertEqual(incResult.newlyAnalyzedCount, 2)
        XCTAssertFalse(incResult.reclusteredFromCache)
        XCTAssertEqual(
            incRecorder.recordedSet(),
            Set(["inc-solo", "inc-new"]),
            "Only modified and brand-new photos should trigger imageLoader; unchanged p1/p2 must be reused from cache"
        )

        // Partial scope scan (only 1 photo) must NOT wipe other cached entries
        _ = await service.analyze(
            items: [brandNew],
            imageLoader: { _, _ in stripesImg },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: false, maxConcurrency: 2),
            progress: { _ in }
        )
        let statsAfterPartial = await store.stats()
        XCTAssertEqual(statsAfterPartial.entryCount, 4, "Partial scope scan must preserve all other cached entries")
    }

    func testCache_instantReclusterFromCachePreservesFeaturePrintAcrossStage2() async {
        let dbURL = Self.makeTempSQLiteURL()
        defer { Self.cleanupTempSQLiteFiles(at: dbURL) }

        let day1 = Date(timeIntervalSince1970: 1_700_000_000)
        let day3 = day1.addingTimeInterval(48 * 3600)
        let mod = Date(timeIntervalSince1970: 1_700_000_200)

        let pDay1 = PhotoItem(id: "recluster-1", creationDate: day1, modificationDate: mod, pixelWidth: 3000, pixelHeight: 2000)
        let pDay3 = PhotoItem(id: "recluster-2", creationDate: day3, modificationDate: mod, pixelWidth: 1500, pixelHeight: 1000)
        let identicalImg = Self.makeCheckerboardCGImage(width: 256, height: 256, tileSize: 16)

        final class SizeTracker: @unchecked Sendable {
            private let lock = NSLock()
            private var sizes: [CGSize] = []

            func record(_ size: CGSize) {
                lock.lock()
                sizes.append(size)
                lock.unlock()
            }

            func allSizes() -> [CGSize] {
                lock.lock()
                defer { lock.unlock() }
                return sizes
            }
        }

        let store = AnalysisCacheStore(databaseURL: dbURL)

        // 1st run: cross-day OFF -> cached Stage 1 only, 0 groups
        let service1 = VisionAnalyzerService(maxConcurrency: 2, cache: store)
        let run1 = await service1.analyze(
            items: [pDay1, pDay3],
            imageLoader: { _, _ in identicalImg },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: false, maxConcurrency: 2),
            progress: { _ in }
        )
        XCTAssertTrue(run1.similarGroups.isEmpty)
        XCTAssertEqual(run1.newlyAnalyzedCount, 2)

        // 2nd run: cross-day ON -> ZERO Stage 1 (299x299) loads, groups both, promotes Stage 2 (512x512)
        let tracker2 = SizeTracker()
        let service2 = VisionAnalyzerService(maxConcurrency: 2, cache: store)
        let run2 = await service2.analyze(
            items: [pDay1, pDay3],
            imageLoader: { _, size in
                tracker2.record(size)
                return identicalImg
            },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: true, maxConcurrency: 2),
            progress: { _ in }
        )
        XCTAssertEqual(run2.cachedHitsCount, 2)
        XCTAssertEqual(run2.newlyAnalyzedCount, 0)
        XCTAssertTrue(run2.reclusteredFromCache)
        XCTAssertEqual(run2.similarGroups.count, 1)
        XCTAssertFalse(
            tracker2.allSizes().contains(VisionAnalyzerService.stage1ImageSize),
            "Re-clustering from cache must perform ZERO Stage 1 (299x299) loads"
        )

        // 3rd run: verify Stage 2 upsert preserved featurePrintData AND now skips Stage 2 too (0 total image loads!)
        let tracker3 = SizeTracker()
        let service3 = VisionAnalyzerService(maxConcurrency: 2, cache: store)
        let run3 = await service3.analyze(
            items: [pDay1, pDay3],
            imageLoader: { _, size in
                tracker3.record(size)
                return identicalImg
            },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: true, maxConcurrency: 2),
            progress: { _ in }
        )
        XCTAssertTrue(tracker3.allSizes().isEmpty, "After Stage 2 promotion, 3rd run must perform ZERO image loads")
        XCTAssertEqual(run3.similarGroups.count, 1, "Feature print blob must be preserved after Stage 2 upsert")
        XCTAssertEqual(run3.cachedHitsCount, 2)
        XCTAssertTrue(run3.reclusteredFromCache)
    }

    func testAnalysisCacheStore_crudAndChunkBoundaryOver1000IDs() async {
        let dbURL = Self.makeTempSQLiteURL()
        defer { Self.cleanupTempSQLiteFiles(at: dbURL) }

        let store = AnalysisCacheStore(databaseURL: dbURL)
        let total = 1250
        let allIDs = (0..<total).map { "chunk-asset-\($0)" }

        let entries = allIDs.enumerated().map { idx, id in
            CachedPhotoAnalysis(
                assetID: id,
                cacheVersion: VisionAnalyzerService.currentCacheVersion,
                modificationTimestamp: Double(1_700_000_000 + idx),
                stage1Done: true,
                stage2Done: idx % 2 == 0,
                featurePrintData: Data([0x01, 0x02, 0x03, UInt8(idx % 255)]),
                aestheticScore: 0.42,
                isUtility: false,
                laplacianVariance: 220.5,
                meanLuma: 0.55,
                lumaStdDev: 0.18,
                qualityScore: 0.81,
                faceQualityScore: idx % 2 == 0 ? 0.77 : nil,
                hasFaces: idx % 2 == 0,
                scoreBreakdown: PhotoScoreBreakdown(
                    aestheticNorm: 0.71,
                    sharpnessNorm: 0.75,
                    faceQualityNorm: idx % 2 == 0 ? 0.77 : nil,
                    faceSharpnessNorm: nil,
                    eyesOpenScore: nil,
                    hasClosedEyes: false,
                    faceCount: idx % 2 == 0 ? 1 : 0,
                    resolutionNorm: 0.9,
                    exposurePenalty: 0,
                    summaryTags: ["Thẩm mỹ cao"]
                )
            )
        }

        await store.upsertEntries(entries)

        let statsAfterUpsert = await store.stats()
        XCTAssertEqual(statsAfterUpsert.entryCount, total)
        XCTAssertGreaterThan(statsAfterUpsert.databaseSizeBytes, 0)

        // Load > 1000 IDs across 500-ID chunk boundaries
        let loaded = await store.loadEntries(for: allIDs)
        XCTAssertEqual(loaded.count, total)
        XCTAssertEqual(loaded["chunk-asset-0"]?.scoreBreakdown?.summaryTags, ["Thẩm mỹ cao"])
        XCTAssertEqual(loaded["chunk-asset-1249"]?.featurePrintData?.count, 4)

        // Verify Stage 2 upsert with nil featurePrintData preserves existing feature_print blob via COALESCE
        let stage2OnlyUpdate = CachedPhotoAnalysis(
            assetID: "chunk-asset-1",
            cacheVersion: VisionAnalyzerService.currentCacheVersion,
            modificationTimestamp: 1_700_000_001,
            stage1Done: true,
            stage2Done: true,
            featurePrintData: nil,
            aestheticScore: 0.42,
            isUtility: false,
            laplacianVariance: 220.5,
            meanLuma: 0.55,
            lumaStdDev: 0.18,
            qualityScore: 0.90,
            faceQualityScore: 0.85,
            hasFaces: true,
            scoreBreakdown: nil
        )
        await store.upsertEntries([stage2OnlyUpdate])
        let updatedOne = await store.loadEntries(for: ["chunk-asset-1"])["chunk-asset-1"]
        XCTAssertEqual(updatedOne?.stage2Done, true)
        XCTAssertEqual(updatedOne?.featurePrintData, Data([0x01, 0x02, 0x03, 0x01]))

        // Delete 600 IDs across 500-ID chunk boundary
        let toDelete = Array(allIDs.prefix(600))
        await store.deleteEntries(for: toDelete)
        let statsAfterDelete = await store.stats()
        XCTAssertEqual(statsAfterDelete.entryCount, total - 600)

        // Clear all
        await store.clearAll()
        let statsAfterClear = await store.stats()
        XCTAssertEqual(statsAfterClear.entryCount, 0)
        let loadedAfterClear = await store.loadEntries(for: allIDs)
        XCTAssertTrue(loadedAfterClear.isEmpty)
    }

    private static func makeTempSQLiteURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("macphotosclean-cache-test-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("analysis-cache.sqlite", isDirectory: false)
    }

    private static func cleanupTempSQLiteFiles(at dbURL: URL) {
        try? FileManager.default.removeItem(at: dbURL.deletingLastPathComponent())
    }

    // MARK: - v4 MediaCompressionService Pure Helper Tests

    func testCompression_shouldAcceptCompressedOutput() {
        // Exactly 15% savings -> accepted
        XCTAssertTrue(
            MediaCompressionService.shouldAcceptCompressedOutput(
                originalBytes: 10_000_000,
                compressedBytes: 8_500_000,
                minSavingsRatio: 0.15
            )
        )
        // 50% savings -> accepted
        XCTAssertTrue(
            MediaCompressionService.shouldAcceptCompressedOutput(
                originalBytes: 10_000_000,
                compressedBytes: 5_000_000,
                minSavingsRatio: 0.15
            )
        )
        // 14% savings (< 15%) -> rejected
        XCTAssertFalse(
            MediaCompressionService.shouldAcceptCompressedOutput(
                originalBytes: 10_000_000,
                compressedBytes: 8_600_000,
                minSavingsRatio: 0.15
            )
        )
        // Equal, larger, or zero bytes -> rejected
        XCTAssertFalse(MediaCompressionService.shouldAcceptCompressedOutput(originalBytes: 1_000_000, compressedBytes: 1_000_000))
        XCTAssertFalse(MediaCompressionService.shouldAcceptCompressedOutput(originalBytes: 1_000_000, compressedBytes: 1_200_000))
        XCTAssertFalse(MediaCompressionService.shouldAcceptCompressedOutput(originalBytes: 0, compressedBytes: 500))
        XCTAssertFalse(MediaCompressionService.shouldAcceptCompressedOutput(originalBytes: 1_000_000, compressedBytes: 0))
    }

    func testCompression_targetDimensionsPreservesAspectRatioAndNeverUpscales() {
        // Landscape downscale: 6000x4000 -> max 4096 => 4096x2731
        let landscape = MediaCompressionService.targetDimensions(width: 6000, height: 4000, maxLongestEdge: 4096)
        XCTAssertEqual(landscape.width, 4096)
        XCTAssertEqual(landscape.height, 2731)

        // Portrait downscale: 3000x4000 -> max 2048 => 1536x2048
        let portrait = MediaCompressionService.targetDimensions(width: 3000, height: 4000, maxLongestEdge: 2048)
        XCTAssertEqual(portrait.width, 1536)
        XCTAssertEqual(portrait.height, 2048)

        // Smaller than cap -> never upscales
        let small = MediaCompressionService.targetDimensions(width: 1200, height: 800, maxLongestEdge: 2048)
        XCTAssertEqual(small.width, 1200)
        XCTAssertEqual(small.height, 800)

        // Nil max edge -> keeps original dimensions
        let original = MediaCompressionService.targetDimensions(width: 8000, height: 6000, maxLongestEdge: nil)
        XCTAssertEqual(original.width, 8000)
        XCTAssertEqual(original.height, 6000)

        // Non-positive dimensions handled safely
        let zero = MediaCompressionService.targetDimensions(width: 0, height: 100, maxLongestEdge: 2048)
        XCTAssertEqual(zero.width, 0)
        XCTAssertEqual(zero.height, 100)
    }

    // MARK: - v4 People Clustering & Category Mapping Tests

    func testClusterFaceCrops_clustersPeopleExcludesSingletonsAndRespectsSavedNames() {
        let p1a = FaceSample(assetID: "img-01", faceIndex: 0, boundingBox: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))
        let p1b = FaceSample(assetID: "img-02", faceIndex: 0, boundingBox: CGRect(x: 0.1, y: 0.1, width: 0.35, height: 0.35))
        let p1c = FaceSample(assetID: "img-03", faceIndex: 0, boundingBox: CGRect(x: 0.1, y: 0.1, width: 0.25, height: 0.25))

        // Second person in img-01 & img-04 (same photo img-01 must NOT merge into person 1)
        let p2a = FaceSample(assetID: "img-01", faceIndex: 1, boundingBox: CGRect(x: 0.6, y: 0.1, width: 0.2, height: 0.2))
        let p2b = FaceSample(assetID: "img-04", faceIndex: 0, boundingBox: CGRect(x: 0.5, y: 0.1, width: 0.3, height: 0.3))

        // Singleton stranger in img-05 -> must be excluded
        let solo = FaceSample(assetID: "img-05", faceIndex: 0, boundingBox: CGRect(x: 0.3, y: 0.3, width: 0.2, height: 0.2))

        let group1IDs = Set([p1a, p1b, p1c])
        let group2IDs = Set([p2a, p2b])
        let expectedPerson1ClusterID = "person-img-01-0"

        let clusters = VisionAnalyzerService.clusterFaceCrops(
            samples: [p1a, p1b, p1c, p2a, p2b, solo],
            distances: { a, b in
                if group1IDs.contains(a) && group1IDs.contains(b) { return 0.22 }
                if group2IDs.contains(a) && group2IDs.contains(b) { return 0.25 }
                return 0.95
            },
            threshold: 0.58,
            minPhotosPerPerson: 2,
            savedNames: [expectedPerson1ClusterID: "Em yêu"]
        )

        XCTAssertEqual(clusters.count, 2, "Singleton face must be excluded")
        // Sorted by photoCount descending: 3 photos first, then 2 photos
        XCTAssertEqual(clusters[0].id, expectedPerson1ClusterID)
        XCTAssertEqual(clusters[0].displayName, "Em yêu")
        XCTAssertEqual(clusters[0].photoCount, 3)
        XCTAssertEqual(clusters[0].representativeAssetID, "img-02", "Largest face bbox should be chosen as representative")
        XCTAssertEqual(Set(clusters[0].assetIDs), Set(["img-01", "img-02", "img-03"]))

        XCTAssertEqual(clusters[1].displayName, "Người #2")
        XCTAssertEqual(clusters[1].photoCount, 2)
        XCTAssertEqual(Set(clusters[1].assetIDs), Set(["img-01", "img-04"]))
    }

    func testMapClassificationLabels_mapsCategoriesCleanly() {
        XCTAssertEqual(
            VisionAnalyzerService.mapClassificationLabels([("coffee", 0.8), ("mountain", 0.5)], hasFaces: false, isVideo: true),
            [.video]
        )
        XCTAssertEqual(
            VisionAnalyzerService.mapClassificationLabels([("dessert", 0.72), ("low_conf_dog", 0.20)], hasFaces: true, isVideo: false),
            [.people, .food]
        )
        XCTAssertEqual(
            VisionAnalyzerService.mapClassificationLabels([("unknown_blob", 0.90)], hasFaces: false, isVideo: false),
            [.other]
        )
    }

    // MARK: - v4 Reverse Visual Search Tests

    func testFindSimilarPhotos_returnsSortedMatchesFromSQLiteCacheAndRespectsLimits() async {
        let dbURL = Self.makeTempSQLiteURL()
        defer { Self.cleanupTempSQLiteFiles(at: dbURL) }

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let mod = Date(timeIntervalSince1970: 1_700_000_100)

        let matchA = PhotoItem(id: "vs-check-1", creationDate: base, modificationDate: mod, pixelWidth: 2000, pixelHeight: 1500)
        let matchB = PhotoItem(id: "vs-check-2", creationDate: base.addingTimeInterval(30), modificationDate: mod, pixelWidth: 2000, pixelHeight: 1500)
        let other = PhotoItem(id: "vs-stripes", creationDate: base.addingTimeInterval(60), modificationDate: mod, pixelWidth: 2000, pixelHeight: 1500)
        let video = PhotoItem(id: "vs-video", creationDate: base.addingTimeInterval(90), modificationDate: mod, isVideo: true)

        let checkerImg = Self.makeCheckerboardCGImage(width: 256, height: 256, tileSize: 16)
        let stripesImg = Self.makeDiagonalStripesCGImage(width: 256, height: 256)

        let store = AnalysisCacheStore(databaseURL: dbURL)
        let service = VisionAnalyzerService(maxConcurrency: 2, cache: store)

        // Populate SQLite cache via analyze
        let scanResult = await service.analyze(
            items: [matchA, matchB, other, video],
            imageLoader: { id, _ in id == "vs-stripes" ? stripesImg : checkerImg },
            options: ScanOptions(similarityThreshold: 0.65, includeCrossDayDuplicates: false, maxConcurrency: 2),
            progress: { _ in }
        )
        XCTAssertEqual(scanResult.allScannedPhotos.count, 4)

        // 1. Query with external CGImage identical to checkerImg
        let matches = await service.findSimilarPhotos(
            to: checkerImg,
            candidates: scanResult.allScannedPhotos,
            maxDistance: 0.35,
            maxResults: 10
        )
        XCTAssertEqual(Set(matches.map(\.id)), Set(["vs-check-1", "vs-check-2"]))
        XCTAssertEqual(matches.first?.similarityPercent, 100)
        XCTAssertLessThanOrEqual(matches.first?.distance ?? 99, matches.last?.distance ?? 0)

        // 2. Respects maxResults cap
        let capped = await service.findSimilarPhotos(
            to: checkerImg,
            candidates: scanResult.allScannedPhotos,
            maxDistance: 1.5,
            maxResults: 1
        )
        XCTAssertEqual(capped.count, 1)

        // 3. Query by internal assetID excludes itself and skips imageLoader when cached
        let byAsset = await service.findSimilarPhotos(
            toAssetID: "vs-check-1",
            candidates: scanResult.allScannedPhotos,
            imageLoader: { _, _ in
                XCTFail("Cached query assetID must not invoke imageLoader")
                return nil
            },
            maxDistance: 0.35,
            maxResults: 10
        )
        XCTAssertEqual(byAsset.map(\.id), ["vs-check-2"])
    }

    // MARK: - v4 SQLite Migration & Persistence Tests

    func testAnalysisCacheStore_v4MigrationAndPersistence() async throws {
        let dbURL = Self.makeTempSQLiteURL()
        defer { Self.cleanupTempSQLiteFiles(at: dbURL) }

        // Seed a genuine legacy v3 SQLite schema (WITHOUT categories_json, face_crops_json, or person_names)
        try FileManager.default.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
        let legacyV3SQL = """
        CREATE TABLE photo_analysis_cache (
            asset_id TEXT PRIMARY KEY,
            cache_version INTEGER NOT NULL,
            modification_timestamp REAL,
            stage1_done INTEGER NOT NULL,
            stage2_done INTEGER NOT NULL,
            feature_print BLOB,
            aesthetic_score REAL,
            is_utility INTEGER NOT NULL,
            laplacian_variance REAL NOT NULL,
            mean_luma REAL NOT NULL,
            luma_std_dev REAL NOT NULL,
            quality_score REAL NOT NULL,
            face_quality_score REAL,
            has_faces INTEGER NOT NULL,
            score_breakdown_json BLOB,
            updated_at REAL NOT NULL
        );
        INSERT INTO photo_analysis_cache (
            asset_id, cache_version, modification_timestamp, stage1_done, stage2_done,
            feature_print, aesthetic_score, is_utility, laplacian_variance, mean_luma,
            luma_std_dev, quality_score, face_quality_score, has_faces, score_breakdown_json, updated_at
        ) VALUES ('legacy-v3-row', 3, 1700000000.0, 1, 0, X'0102', 0.5, 0, 100.0, 0.5, 0.2, 0.7, NULL, 0, NULL, 1700000000.0);
        """
        XCTAssertEqual(sqlite3_exec(rawDB, legacyV3SQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(rawDB)

        // Opening AnalysisCacheStore on the v3 DB must migrate cleanly to v4
        let store = AnalysisCacheStore(databaseURL: dbURL)
        let legacyLoaded = await store.loadEntries(for: ["legacy-v3-row"])["legacy-v3-row"]
        XCTAssertEqual(legacyLoaded?.cacheVersion, 3)
        XCTAssertEqual(legacyLoaded?.categories, [])
        XCTAssertEqual(legacyLoaded?.faceCrops, [])
        let faceCrop = FaceCropRecord(
            boundingBox: CGRect(x: 0.25, y: 0.30, width: 0.40, height: 0.45),
            featurePrintData: Data([0xAA, 0xBB, 0xCC, 0xDD])
        )
        let entry = CachedPhotoAnalysis(
            assetID: "v4-asset-1",
            cacheVersion: VisionAnalyzerService.currentCacheVersion,
            modificationTimestamp: 1_700_001_234,
            stage1Done: true,
            stage2Done: false,
            featurePrintData: Data([0x10, 0x20, 0x30]),
            aestheticScore: 0.65,
            isUtility: false,
            laplacianVariance: 300.0,
            meanLuma: 0.52,
            lumaStdDev: 0.20,
            qualityScore: 0.84,
            faceQualityScore: nil,
            hasFaces: true,
            scoreBreakdown: nil,
            categories: [.people, .travelNature],
            faceCrops: [faceCrop]
        )

        await store.upsertEntries([entry])

        let loaded = await store.loadEntries(for: ["v4-asset-1"])["v4-asset-1"]
        XCTAssertEqual(loaded?.categories, [.people, .travelNature])
        XCTAssertEqual(loaded?.faceCrops, [faceCrop])

        let allPrints = await store.loadAllFeaturePrints()
        XCTAssertEqual(allPrints["v4-asset-1"], Data([0x10, 0x20, 0x30]))

        // Custom person names CRUD
        await store.savePersonName(clusterID: "person-a-0", name: "  Em yêu  ")
        await store.savePersonName(clusterID: "person-b-0", name: "Bạn thân")
        let names = await store.loadPersonNames()
        XCTAssertEqual(names["person-a-0"], "Em yêu")
        XCTAssertEqual(names["person-b-0"], "Bạn thân")

        // Blank name removes custom name override
        await store.savePersonName(clusterID: "person-b-0", name: "   ")
        let namesAfterDelete = await store.loadPersonNames()
        XCTAssertNil(namesAfterDelete["person-b-0"])
        XCTAssertEqual(namesAfterDelete["person-a-0"], "Em yêu")

        // Verify defaultDatabaseURL points to MacPhotosClean (no old brand path)
        let defaultURL = AnalysisCacheStore.defaultDatabaseURL()
        XCTAssertTrue(defaultURL.path.hasSuffix("MacPhotosClean/analysis-cache.sqlite"))
    }

    // MARK: - v5 Story Auto-Pick (Multi-Person & Chronological Stratified Buckets) Tests

    func testAutoPickStoryPhotos_peopleAllSelectedVsAnySelectedAndFilters() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        let openBD = PhotoScoreBreakdown(aestheticNorm: 0.8, sharpnessNorm: 0.8, hasClosedEyes: false, faceCount: 2, resolutionNorm: 1.0)
        let closedBD = PhotoScoreBreakdown(aestheticNorm: 0.9, sharpnessNorm: 0.9, hasClosedEyes: true, faceCount: 2, resolutionNorm: 1.0)

        // Couple shots containing BOTH person A and person B
        let coupleGood = PhotoItem(id: "couple-1", creationDate: base, qualityScore: 0.85, hasFaces: true, scoreBreakdown: openBD)
        let coupleBlinking = PhotoItem(id: "couple-blink", creationDate: base.addingTimeInterval(100), qualityScore: 0.92, hasFaces: true, scoreBreakdown: closedBD)
        let coupleJunk = PhotoItem(id: "couple-junk", creationDate: base.addingTimeInterval(200), qualityScore: 0.95, hasFaces: true, scoreBreakdown: openBD)
        let coupleVideo = PhotoItem(id: "couple-vid", creationDate: base.addingTimeInterval(300), isVideo: true, qualityScore: 0.99)

        // Solo shots
        let soloA = PhotoItem(id: "solo-a", creationDate: base.addingTimeInterval(400), qualityScore: 0.80, hasFaces: true, scoreBreakdown: openBD)
        let soloB = PhotoItem(id: "solo-b", creationDate: base.addingTimeInterval(500), qualityScore: 0.78, hasFaces: true, scoreBreakdown: openBD)
        let stranger = PhotoItem(id: "stranger", creationDate: base.addingTimeInterval(600), qualityScore: 0.99, hasFaces: true, scoreBreakdown: openBD)

        let clusterA = PersonCluster(
            id: "person-A",
            displayName: "Person A",
            representativeAssetID: "solo-a",
            representativeFaceBox: .zero,
            assetIDs: ["couple-1", "couple-blink", "couple-junk", "couple-vid", "solo-a"]
        )
        let clusterB = PersonCluster(
            id: "person-B",
            displayName: "Person B",
            representativeAssetID: "solo-b",
            representativeFaceBox: .zero,
            assetIDs: ["couple-1", "couple-blink", "couple-junk", "couple-vid", "solo-b"]
        )

        let allPhotos = [coupleGood, coupleBlinking, coupleJunk, coupleVideo, soloA, soloB, stranger]

        // .allSelected (intersection): ONLY couple-1 survives (video, junk, blinking, and solos excluded!)
        let allSelectedResult = VisionAnalyzerService.autoPickStoryPhotos(
            from: allPhotos,
            personClusters: [clusterA, clusterB],
            options: StoryAutoPickOptions(
                targetCount: 10,
                selectedPersonIDs: ["person-A", "person-B"],
                peopleMatchMode: .allSelected,
                excludeClosedEyes: true,
                excludeJunkIDs: ["couple-junk"]
            )
        )
        XCTAssertEqual(allSelectedResult.map(\.id), ["couple-1"])

        // .anySelected (union): couple-1, solo-a, solo-b in chronological order (stranger/junk/video/blinking still excluded)
        let anySelectedResult = VisionAnalyzerService.autoPickStoryPhotos(
            from: allPhotos,
            personClusters: [clusterA, clusterB],
            options: StoryAutoPickOptions(
                targetCount: 10,
                selectedPersonIDs: ["person-A", "person-B"],
                peopleMatchMode: .anySelected,
                excludeClosedEyes: true,
                excludeJunkIDs: ["couple-junk"]
            )
        )
        XCTAssertEqual(anySelectedResult.map(\.id), ["couple-1", "solo-a", "solo-b"])
    }

    func testAutoPickStoryPhotos_chronologicalTimeStratifiedBucketsAndTargetCap() {
        // 4 distinct months, 3 photos per month -> targetCount = 4 should pick the highest-quality photo from EACH month in chronological order!
        let day: TimeInterval = 86_400
        let jan = Date(timeIntervalSince1970: 1_704_067_200) // Jan 1, 2024
        let feb = jan.addingTimeInterval(32 * day)
        let mar = jan.addingTimeInterval(62 * day)
        let apr = jan.addingTimeInterval(92 * day)

        let photos: [PhotoItem] = [
            // Unsorted input order on purpose
            PhotoItem(id: "mar-low", creationDate: mar, qualityScore: 0.40),
            PhotoItem(id: "mar-best", creationDate: mar.addingTimeInterval(3600), qualityScore: 0.91),
            PhotoItem(id: "jan-mid", creationDate: jan, qualityScore: 0.60),
            PhotoItem(id: "jan-best", creationDate: jan.addingTimeInterval(3600), qualityScore: 0.88),
            PhotoItem(id: "jan-low", creationDate: jan.addingTimeInterval(7200), qualityScore: 0.30),
            PhotoItem(id: "apr-low", creationDate: apr, qualityScore: 0.50),
            PhotoItem(id: "apr-best", creationDate: apr.addingTimeInterval(3600), qualityScore: 0.94),
            PhotoItem(id: "feb-low", creationDate: feb, qualityScore: 0.25),
            PhotoItem(id: "feb-best", creationDate: feb.addingTimeInterval(3600), qualityScore: 0.72),
            PhotoItem(id: "feb-mid", creationDate: feb.addingTimeInterval(7200), qualityScore: 0.55)
        ]

        let picked = VisionAnalyzerService.autoPickStoryPhotos(
            from: photos,
            personClusters: [],
            options: StoryAutoPickOptions(targetCount: 4, excludeClosedEyes: true)
        )

        XCTAssertEqual(picked.count, 4)
        XCTAssertEqual(picked.map(\.id), ["jan-best", "feb-best", "mar-best", "apr-best"])
    }

    // MARK: - v5 JourneyVideoExportService Tests

    func testJourneyVideoExport_pureHelpers() {
        let start = JourneyVideoExportService.kenBurnsTransform(progress: 0.0, index: 0)
        let end0 = JourneyVideoExportService.kenBurnsTransform(progress: 1.0, index: 0)
        let end1 = JourneyVideoExportService.kenBurnsTransform(progress: 1.0, index: 1)

        XCTAssertEqual(start.scale, 1.0, accuracy: 1e-4)
        XCTAssertEqual(start.offsetX, 0.0, accuracy: 1e-4)
        XCTAssertEqual(end0.scale, 1.07, accuracy: 1e-4)
        XCTAssertGreaterThan(end0.offsetX, 0)
        XCTAssertLessThan(end1.offsetX, 0, "Alternating slide indices should drift in opposite horizontal directions")

        var comps = DateComponents()
        comps.year = 2025
        comps.month = 2
        comps.day = 14
        comps.hour = 12
        let valentine = Calendar(identifier: .gregorian).date(from: comps)

        XCTAssertEqual(
            JourneyVideoExportService.numberedExportFilename(index: 1, date: valentine, ext: ".JPG"),
            "001_2025-02-14.jpg"
        )
        XCTAssertEqual(
            JourneyVideoExportService.numberedExportFilename(index: 12, date: nil, ext: "heic"),
            "012_undated.heic"
        )
    }

    func testJourneyVideoExport_rendersValid1080pMP4EndToEnd() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macphotosclean-video-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let outputURL = tempDir.appendingPathComponent("journey-test.mp4")
        let base = Date(timeIntervalSince1970: 1_739_491_200) // 2025-02-14
        let photo1 = PhotoItem(id: "slide-1", creationDate: base, pixelWidth: 1920, pixelHeight: 1080)
        let photo2 = PhotoItem(id: "slide-2", creationDate: base.addingTimeInterval(86_400), pixelWidth: 1080, pixelHeight: 1920)

        let landscapeImg = Self.makeCheckerboardCGImage(width: 640, height: 360, tileSize: 32)
        let portraitImg = Self.makeDiagonalStripesCGImage(width: 360, height: 640)

        let exporter = JourneyVideoExportService()
        let options = VideoExportOptions(
            outputURL: outputURL,
            secondsPerPhoto: 0.6,
            transitionDuration: 0.2,
            width: 1920,
            height: 1080,
            fps: 15,
            enableKenBurns: true,
            showDateOverlay: true,
            titleText: nil,
            subtitleText: nil,
            backgroundAudioURL: nil
        )

        let result = try await exporter.exportVideo(
            photos: [photo1, photo2],
            options: options,
            imageLoader: { id, _ in id == "slide-1" ? landscapeImg : portraitImg },
            progress: { _ in }
        )

        XCTAssertEqual(result.outputURL, outputURL)
        XCTAssertEqual(result.photoCount, 2)
        XCTAssertGreaterThan(result.fileSizeBytes, 0)
        XCTAssertGreaterThan(result.durationSeconds, 0.5)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))

        // Verify via AVURLAsset that the rendered .mp4 contains a valid 1920x1080 video track
        let asset = AVURLAsset(url: outputURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(videoTracks.count, 1)
        if let track = videoTracks.first {
            let naturalSize = try await track.load(.naturalSize)
            XCTAssertEqual(naturalSize.width, 1920, accuracy: 0.5)
            XCTAssertEqual(naturalSize.height, 1080, accuracy: 0.5)
        }
    }

    // MARK: - v6 Anchor-Locked Face Clustering, Multi-Seed People Linker & SQLite saved_people Tests

    func testClusterFaceCrops_anchorLockedPreventsABDriftAndAvatarHijack() {
        XCTAssertEqual(VisionAnalyzerService.defaultFaceClusterThreshold, 0.40, accuracy: 1e-5)

        // Adversarial drift scenario:
        // - a1 (anchor, small bbox 0.15x0.15)
        // - bridge (borderline distance 0.38 to a1, HUGE bbox 0.50x0.50 -> old code swapped representative to bridge!)
        // - b1, b2 (Person B: close to bridge at 0.25, far from a1 at 0.65)
        let a1 = FaceSample(assetID: "01-a1", faceIndex: 0, boundingBox: CGRect(x: 0.1, y: 0.1, width: 0.15, height: 0.15))
        let bridge = FaceSample(assetID: "02-bridge", faceIndex: 0, boundingBox: CGRect(x: 0.1, y: 0.1, width: 0.50, height: 0.50))
        let b1 = FaceSample(assetID: "03-b1", faceIndex: 0, boundingBox: CGRect(x: 0.2, y: 0.2, width: 0.25, height: 0.25))
        let b2 = FaceSample(assetID: "04-b2", faceIndex: 0, boundingBox: CGRect(x: 0.2, y: 0.2, width: 0.28, height: 0.28))

        let clusters = VisionAnalyzerService.clusterFaceCrops(
            samples: [a1, bridge, b1, b2],
            distances: { x, y in
                let pair = Set([x.assetID, y.assetID])
                if pair == Set(["01-a1", "02-bridge"]) { return 0.38 } // <= 0.40, but > 0.30 (0.75 * 0.40)
                if pair == Set(["02-bridge", "03-b1"]) { return 0.25 }
                if pair == Set(["02-bridge", "04-b2"]) { return 0.25 }
                if pair == Set(["03-b1", "04-b2"]) { return 0.18 }
                return 0.65 // a1 vs b1/b2 -> distinct people!
            }
        )

        XCTAssertEqual(clusters.count, 2, "Person B must NOT drift into Person A's cluster through a borderline bridge")

        let clusterA = clusters.first { $0.assetIDs.contains("01-a1") }
        let clusterB = clusters.first { $0.assetIDs.contains("03-b1") }

        XCTAssertNotNil(clusterA)
        XCTAssertNotNil(clusterB)
        XCTAssertEqual(Set(clusterA?.assetIDs ?? []), Set(["01-a1", "02-bridge"]))
        XCTAssertEqual(
            clusterA?.representativeAssetID,
            "01-a1",
            "Borderline match (> 0.75 * threshold) must NOT hijack cluster A's avatar even with a larger bounding box"
        )
        XCTAssertEqual(Set(clusterB?.assetIDs ?? []), Set(["03-b1", "04-b2"]))
    }

    func testMatchFaceSeeds_interactiveMultiSeedExpansionAndExcludeIncludeRules() {
        let seedA = FaceSample(assetID: "a1", faceIndex: 0, boundingBox: CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2))
        let a2 = FaceSample(assetID: "a2", faceIndex: 0, boundingBox: CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2))
        let seedB = FaceSample(assetID: "b1", faceIndex: 0, boundingBox: CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2))
        let b2 = FaceSample(assetID: "b2", faceIndex: 0, boundingBox: CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2))
        let unrelated = FaceSample(assetID: "other", faceIndex: 0, boundingBox: CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2))

        let allSamples = [seedA, a2, seedB, b2, unrelated]
        let distanceFn: (FaceSample, FaceSample) -> Float? = { x, y in
            let pair = Set([x.assetID, y.assetID])
            if pair == Set(["a1", "a2"]) { return 0.20 }
            if pair == Set(["b1", "b2"]) { return 0.24 }
            return 0.85 // A and B are different angles/lighting -> won't match on single seed
        }

        // Step 1: Pick [seedA] -> only A's photos match
        let step1 = VisionAnalyzerService.matchFaceSeeds(
            seedIDs: [seedA],
            allSamples: allSamples,
            distances: distanceFn,
            threshold: 0.42
        )
        XCTAssertEqual(step1.map(\.assetID), ["a1", "a2"])
        XCTAssertEqual(step1.first?.bestDistance ?? 99, 0.0, accuracy: 1e-5)

        // Step 2: Link missed seedB -> [seedA, seedB] expands to union A + B!
        let step2 = VisionAnalyzerService.matchFaceSeeds(
            seedIDs: [seedA, seedB],
            allSamples: allSamples,
            distances: distanceFn,
            threshold: 0.42
        )
        XCTAssertEqual(Set(step2.map(\.assetID)), Set(["a1", "a2", "b1", "b2"]))
        // Seeds (distance 0.0) sort before non-seed matches
        XCTAssertEqual(Set(step2.prefix(2).map(\.assetID)), Set(["a1", "b1"]))

        // Step 3: Exclude a1 (even though distance is 0.0!) and manually include "manual-back-view"
        let step3 = VisionAnalyzerService.matchFaceSeeds(
            seedIDs: [seedA, seedB],
            allSamples: allSamples,
            distances: distanceFn,
            excludedAssetIDs: ["a1"],
            includedAssetIDs: ["manual-back-view"],
            threshold: 0.42
        )
        let step3IDs = Set(step3.map(\.assetID))
        XCTAssertFalse(step3IDs.contains("a1"), "Excluded asset must NEVER appear even with 0.0 distance")
        XCTAssertTrue(step3IDs.contains("manual-back-view"), "Manually included asset must always appear")
        XCTAssertEqual(step3IDs, Set(["a2", "b1", "b2", "manual-back-view"]))
    }

    func testAnalysisCacheStore_savedPeopleCRUDAndLoadAllFaceCrops() async {
        let dbURL = Self.makeTempSQLiteURL()
        defer { Self.cleanupTempSQLiteFiles(at: dbURL) }

        let store = AnalysisCacheStore(databaseURL: dbURL)

        // Persist face crops and verify loadAllFaceCrops()
        let cropA = FaceCropRecord(boundingBox: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4), featurePrintData: Data([1, 2, 3]))
        await store.upsertEntries([
            CachedPhotoAnalysis(
                assetID: "face-asset-1",
                cacheVersion: VisionAnalyzerService.currentCacheVersion,
                stage1Done: true,
                hasFaces: true,
                faceCrops: [cropA]
            )
        ])
        let loadedCrops = await store.loadAllFaceCrops()
        XCTAssertEqual(loadedCrops["face-asset-1"], [cropA])

        // 1. Save new person group with seed A
        let seedA = FaceSeed(assetID: "a1", faceIndex: 0, boundingBox: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))
        let seedB = FaceSeed(assetID: "b1", faceIndex: 1, boundingBox: CGRect(x: 0.4, y: 0.2, width: 0.25, height: 0.25))

        var group = SavedPersonGroup(
            id: "saved-person-1",
            name: "Bạn gái",
            seedFaces: [seedA],
            includedAssetIDs: ["extra-1"],
            excludedAssetIDs: ["wrong-1"],
            threshold: 0.42,
            matchedAssetIDs: ["a1", "extra-1"]
        )
        await store.savePersonGroup(group)

        let afterCreate = await store.loadSavedPeople()
        XCTAssertEqual(afterCreate.count, 1)
        XCTAssertEqual(afterCreate.first?.name, "Bạn gái")
        XCTAssertEqual(afterCreate.first?.seedFaces, [seedA])
        XCTAssertEqual(afterCreate.first?.includedAssetIDs, ["extra-1"])
        XCTAssertEqual(afterCreate.first?.excludedAssetIDs, ["wrong-1"])

        // 2. Update existing group adding seed B (A -> A+B)
        group.seedFaces.append(seedB)
        group.name = "Em yêu"
        group.matchedAssetIDs = ["a1", "b1", "extra-1"]
        await store.savePersonGroup(group)

        let afterUpdate = await store.loadSavedPeople()
        XCTAssertEqual(afterUpdate.count, 1)
        XCTAssertEqual(afterUpdate.first?.name, "Em yêu")
        XCTAssertEqual(afterUpdate.first?.seedFaces, [seedA, seedB])
        XCTAssertEqual(afterUpdate.first?.matchedAssetIDs, ["a1", "b1", "extra-1"])

        // 3. Delete group
        await store.deletePersonGroup(id: "saved-person-1")
        let afterDelete = await store.loadSavedPeople()
        XCTAssertTrue(afterDelete.isEmpty)
    }

    func testAnalyze_emptyInputReturnsCleanEmptyResult() async {
        let service = VisionAnalyzerService()
        let result = await service.analyze(
            items: [],
            imageLoader: { _, _ in nil },
            similarityThreshold: 0.65,
            progress: { _ in }
        )

        XCTAssertEqual(result.totalScanned, 0)
        XCTAssertTrue(result.junkItems.isEmpty)
        XCTAssertTrue(result.similarGroups.isEmpty)
    }

    func testAnalyze_respectsTaskCancellation() async {
        let items = (0..<20).map { idx in
            PhotoItem(id: "item-\(idx)", creationDate: Date())
        }
        let service = VisionAnalyzerService(maxConcurrency: 2)

        let task = Task { () -> ScanResult in
            await service.analyze(
                items: items,
                imageLoader: { _, _ in
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    return nil
                },
                similarityThreshold: 0.65,
                progress: { _ in }
            )
        }
        task.cancel()
        let result = await task.value
        XCTAssertTrue(result.similarGroups.isEmpty)
    }

    // MARK: - Synthetic CGImage Helpers

    private static func makeSolidCGImage(width: Int, height: Int, red: UInt8, green: UInt8, blue: UInt8) -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = red
            bytes[i + 1] = green
            bytes[i + 2] = blue
            bytes[i + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return ctx.makeImage()!
    }

    private static func makeCheckerboardCGImage(width: Int, height: Int, tileSize: Int) -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let isLight = ((x / tileSize) + (y / tileSize)) % 2 == 0
                if isLight {
                    bytes[offset] = UInt8((x * 255) / max(1, width))
                    bytes[offset + 1] = UInt8((y * 255) / max(1, height))
                    bytes[offset + 2] = 210
                } else {
                    bytes[offset] = 35
                    bytes[offset + 1] = 45
                    bytes[offset + 2] = 60
                }
                bytes[offset + 3] = 255
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return ctx.makeImage()!
    }

    private static func makeDiagonalStripesCGImage(width: Int, height: Int) -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let band = ((x + y) / 12) % 3
                switch band {
                case 0:
                    bytes[offset] = 220
                    bytes[offset + 1] = 80
                    bytes[offset + 2] = 60
                case 1:
                    bytes[offset] = 40
                    bytes[offset + 1] = 175
                    bytes[offset + 2] = 120
                default:
                    bytes[offset] = 240
                    bytes[offset + 1] = 220
                    bytes[offset + 2] = 90
                }
                bytes[offset + 3] = 255
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return ctx.makeImage()!
    }
}
