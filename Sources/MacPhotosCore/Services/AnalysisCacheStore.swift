import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public actor AnalysisCacheStore: AnalysisCaching {
    private static let queryChunkSize = 500

    public let databaseURL: URL
    private nonisolated(unsafe) var db: OpaquePointer?
    private var didAttemptOpen = false
    private var cachedAllFeaturePrints: [String: Data]?
    private var cachedAllFaceCrops: [String: [FaceCropRecord]]?

    public init() {
        let newURL = Self.defaultDatabaseURL()
        Self.migrateLegacyDatabaseIfNeeded(to: newURL)
        self.databaseURL = newURL
    }

    public init(databaseURL: URL) {
        self.databaseURL = databaseURL
    }

    deinit {
        if let db {
            sqlite3_close_v2(db)
        }
    }

    public static func defaultDatabaseURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("MacPhotosClean", isDirectory: true)
            .appendingPathComponent("analysis-cache.sqlite", isDirectory: false)
    }

    private static func migrateLegacyDatabaseIfNeeded(to newURL: URL) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: newURL.path) else { return }

        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        let legacyURL = appSupport
            .appendingPathComponent("NuoiEmCleaner", isDirectory: true)
            .appendingPathComponent("analysis-cache.sqlite", isDirectory: false)

        guard fm.fileExists(atPath: legacyURL.path) else { return }
        try? fm.createDirectory(at: newURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: legacyURL, to: newURL)

        for suffix in ["-wal", "-shm"] {
            let legacySidecar = URL(fileURLWithPath: legacyURL.path + suffix)
            let newSidecar = URL(fileURLWithPath: newURL.path + suffix)
            if fm.fileExists(atPath: legacySidecar.path), !fm.fileExists(atPath: newSidecar.path) {
                try? fm.copyItem(at: legacySidecar, to: newSidecar)
            }
        }
    }

    // MARK: - Connection & Schema Migration (v4)

    private func ensureOpen() -> OpaquePointer? {
        if let db { return db }
        guard !didAttemptOpen else { return nil }
        didAttemptOpen = true

        let parentDir = databaseURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let openResult = sqlite3_open_v2(databaseURL.path, &handle, flags, nil)
        guard openResult == SQLITE_OK, let openedDB = handle else {
            if let handle { sqlite3_close_v2(handle) }
            return nil
        }

        self.db = openedDB
        executeSQL("PRAGMA busy_timeout = 5000;", on: openedDB)
        executeSQL("PRAGMA journal_mode = WAL;", on: openedDB)
        executeSQL("PRAGMA synchronous = NORMAL;", on: openedDB)

        let createTableSQL = """
        CREATE TABLE IF NOT EXISTS photo_analysis_cache (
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
            categories_json BLOB,
            face_crops_json BLOB,
            ocr_text TEXT,
            raw_labels_json BLOB,
            updated_at REAL NOT NULL
        );
        """
        executeSQL(createTableSQL, on: openedDB)

        // Safe v3 -> v4 -> v8 column migrations (duplicate column error is benignly ignored)
        executeSQL("ALTER TABLE photo_analysis_cache ADD COLUMN categories_json BLOB;", on: openedDB)
        executeSQL("ALTER TABLE photo_analysis_cache ADD COLUMN face_crops_json BLOB;", on: openedDB)
        executeSQL("ALTER TABLE photo_analysis_cache ADD COLUMN ocr_text TEXT;", on: openedDB)
        executeSQL("ALTER TABLE photo_analysis_cache ADD COLUMN raw_labels_json BLOB;", on: openedDB)

        let createPersonNamesSQL = """
        CREATE TABLE IF NOT EXISTS person_names (
            cluster_id TEXT PRIMARY KEY,
            custom_name TEXT NOT NULL
        );
        """
        executeSQL(createPersonNamesSQL, on: openedDB)

        let createSavedPeopleSQL = """
        CREATE TABLE IF NOT EXISTS saved_people (
            group_id TEXT PRIMARY KEY,
            payload_json BLOB NOT NULL,
            updated_at REAL NOT NULL
        );
        """
        executeSQL(createSavedPeopleSQL, on: openedDB)

        return openedDB
    }

    @discardableResult
    private func executeSQL(_ sql: String, on db: OpaquePointer) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    // MARK: - AnalysisCaching

    public func loadEntries(for assetIDs: [String]) async -> [String: CachedPhotoAnalysis] {
        guard !assetIDs.isEmpty, let db = ensureOpen() else { return [:] }

        let uniqueIDs = Array(Set(assetIDs))
        var results: [String: CachedPhotoAnalysis] = [:]
        results.reserveCapacity(uniqueIDs.count)

        let decoder = JSONDecoder()

        for chunkStart in stride(from: 0, to: uniqueIDs.count, by: Self.queryChunkSize) {
            let chunkEnd = min(chunkStart + Self.queryChunkSize, uniqueIDs.count)
            let chunk = Array(uniqueIDs[chunkStart..<chunkEnd])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ",")
            let sql = """
            SELECT asset_id, cache_version, modification_timestamp, stage1_done, stage2_done,
                   feature_print, aesthetic_score, is_utility, laplacian_variance, mean_luma,
                   luma_std_dev, quality_score, face_quality_score, has_faces, score_breakdown_json,
                   categories_json, face_crops_json, ocr_text, raw_labels_json
            FROM photo_analysis_cache
            WHERE asset_id IN (\(placeholders));
            """

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                continue
            }
            defer { sqlite3_finalize(stmt) }

            for (offset, assetID) in chunk.enumerated() {
                sqlite3_bind_text(stmt, Int32(offset + 1), assetID, -1, sqliteTransient)
            }

            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let idCString = sqlite3_column_text(stmt, 0) else { continue }
                let assetID = String(cString: idCString)
                let cacheVersion = Int(sqlite3_column_int(stmt, 1))
                let modificationTimestamp: Double? = sqlite3_column_type(stmt, 2) == SQLITE_NULL
                    ? nil
                    : sqlite3_column_double(stmt, 2)
                let stage1Done = sqlite3_column_int(stmt, 3) != 0
                let stage2Done = sqlite3_column_int(stmt, 4) != 0

                let featurePrintData = Self.readBlob(stmt, column: 5)
                let aestheticScore: Double? = sqlite3_column_type(stmt, 6) == SQLITE_NULL
                    ? nil
                    : sqlite3_column_double(stmt, 6)
                let isUtility = sqlite3_column_int(stmt, 7) != 0
                let laplacianVariance = sqlite3_column_double(stmt, 8)
                let meanLuma = sqlite3_column_double(stmt, 9)
                let lumaStdDev = sqlite3_column_double(stmt, 10)
                let qualityScore = sqlite3_column_double(stmt, 11)
                let faceQualityScore: Double? = sqlite3_column_type(stmt, 12) == SQLITE_NULL
                    ? nil
                    : sqlite3_column_double(stmt, 12)
                let hasFaces = sqlite3_column_int(stmt, 13) != 0

                let breakdown: PhotoScoreBreakdown? = Self.readBlob(stmt, column: 14)
                    .flatMap { try? decoder.decode(PhotoScoreBreakdown.self, from: $0) }
                let categories: [PhotoCategory] = Self.readBlob(stmt, column: 15)
                    .flatMap { try? decoder.decode([PhotoCategory].self, from: $0) } ?? []
                let faceCrops: [FaceCropRecord] = Self.readBlob(stmt, column: 16)
                    .flatMap { try? decoder.decode([FaceCropRecord].self, from: $0) } ?? []
                let ocrText: String? = sqlite3_column_type(stmt, 17) == SQLITE_NULL
                    ? nil
                    : sqlite3_column_text(stmt, 17).map { String(cString: $0) }
                let rawLabels: [String] = Self.readBlob(stmt, column: 18)
                    .flatMap { try? decoder.decode([String].self, from: $0) } ?? []

                results[assetID] = CachedPhotoAnalysis(
                    assetID: assetID,
                    cacheVersion: cacheVersion,
                    modificationTimestamp: modificationTimestamp,
                    stage1Done: stage1Done,
                    stage2Done: stage2Done,
                    featurePrintData: featurePrintData,
                    aestheticScore: aestheticScore,
                    isUtility: isUtility,
                    laplacianVariance: laplacianVariance,
                    meanLuma: meanLuma,
                    lumaStdDev: lumaStdDev,
                    qualityScore: qualityScore,
                    faceQualityScore: faceQualityScore,
                    hasFaces: hasFaces,
                    scoreBreakdown: breakdown,
                    categories: categories,
                    faceCrops: faceCrops,
                    ocrText: ocrText,
                    rawLabels: rawLabels
                )
            }
        }

        return results
    }

    public func upsertEntries(_ entries: [CachedPhotoAnalysis]) async {
        guard !entries.isEmpty, let db = ensureOpen() else { return }

        let sql = """
        INSERT INTO photo_analysis_cache (
            asset_id, cache_version, modification_timestamp, stage1_done, stage2_done,
            feature_print, aesthetic_score, is_utility, laplacian_variance, mean_luma,
            luma_std_dev, quality_score, face_quality_score, has_faces, score_breakdown_json,
            categories_json, face_crops_json, ocr_text, raw_labels_json, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(asset_id) DO UPDATE SET
            cache_version = excluded.cache_version,
            modification_timestamp = excluded.modification_timestamp,
            stage1_done = excluded.stage1_done,
            stage2_done = excluded.stage2_done,
            feature_print = CASE
                WHEN excluded.modification_timestamp IS NOT photo_analysis_cache.modification_timestamp
                    OR excluded.cache_version != photo_analysis_cache.cache_version
                    OR excluded.stage2_done = 0
                THEN excluded.feature_print
                ELSE COALESCE(excluded.feature_print, photo_analysis_cache.feature_print)
            END,
            aesthetic_score = excluded.aesthetic_score,
            is_utility = excluded.is_utility,
            laplacian_variance = excluded.laplacian_variance,
            mean_luma = excluded.mean_luma,
            luma_std_dev = excluded.luma_std_dev,
            quality_score = excluded.quality_score,
            face_quality_score = excluded.face_quality_score,
            has_faces = excluded.has_faces,
            score_breakdown_json = excluded.score_breakdown_json,
            categories_json = CASE
                WHEN excluded.modification_timestamp IS NOT photo_analysis_cache.modification_timestamp
                    OR excluded.cache_version != photo_analysis_cache.cache_version
                    OR excluded.stage2_done = 0
                THEN excluded.categories_json
                ELSE COALESCE(excluded.categories_json, photo_analysis_cache.categories_json)
            END,
            face_crops_json = CASE
                WHEN excluded.modification_timestamp IS NOT photo_analysis_cache.modification_timestamp
                    OR excluded.cache_version != photo_analysis_cache.cache_version
                    OR excluded.stage2_done = 0
                THEN excluded.face_crops_json
                ELSE COALESCE(excluded.face_crops_json, photo_analysis_cache.face_crops_json)
            END,
            ocr_text = CASE
                WHEN excluded.modification_timestamp IS NOT photo_analysis_cache.modification_timestamp
                    OR excluded.cache_version != photo_analysis_cache.cache_version
                    OR excluded.stage2_done = 0
                THEN excluded.ocr_text
                ELSE COALESCE(excluded.ocr_text, photo_analysis_cache.ocr_text)
            END,
            raw_labels_json = CASE
                WHEN excluded.modification_timestamp IS NOT photo_analysis_cache.modification_timestamp
                    OR excluded.cache_version != photo_analysis_cache.cache_version
                    OR excluded.stage2_done = 0
                THEN excluded.raw_labels_json
                ELSE COALESCE(excluded.raw_labels_json, photo_analysis_cache.raw_labels_json)
            END,
            updated_at = excluded.updated_at;
        """

        guard executeSQL("BEGIN IMMEDIATE;", on: db) else { return }
        var committed = false
        defer {
            if !committed {
                executeSQL("ROLLBACK;", on: db)
            }
        }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return
        }
        defer { sqlite3_finalize(stmt) }

        let encoder = JSONEncoder()
        let now = Date().timeIntervalSince1970

        for entry in entries {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)

            sqlite3_bind_text(stmt, 1, entry.assetID, -1, sqliteTransient)
            sqlite3_bind_int(stmt, 2, Int32(entry.cacheVersion))

            if let modTS = entry.modificationTimestamp {
                sqlite3_bind_double(stmt, 3, modTS)
            } else {
                sqlite3_bind_null(stmt, 3)
            }

            sqlite3_bind_int(stmt, 4, entry.stage1Done ? 1 : 0)
            sqlite3_bind_int(stmt, 5, entry.stage2Done ? 1 : 0)

            Self.bindOptionalBlob(stmt, index: 6, data: entry.featurePrintData)

            if let aesthetic = entry.aestheticScore {
                sqlite3_bind_double(stmt, 7, aesthetic)
            } else {
                sqlite3_bind_null(stmt, 7)
            }

            sqlite3_bind_int(stmt, 8, entry.isUtility ? 1 : 0)
            sqlite3_bind_double(stmt, 9, entry.laplacianVariance)
            sqlite3_bind_double(stmt, 10, entry.meanLuma)
            sqlite3_bind_double(stmt, 11, entry.lumaStdDev)
            sqlite3_bind_double(stmt, 12, entry.qualityScore)

            if let faceQ = entry.faceQualityScore {
                sqlite3_bind_double(stmt, 13, faceQ)
            } else {
                sqlite3_bind_null(stmt, 13)
            }

            sqlite3_bind_int(stmt, 14, entry.hasFaces ? 1 : 0)

            let breakdownData = entry.scoreBreakdown.flatMap { try? encoder.encode($0) }
            Self.bindOptionalBlob(stmt, index: 15, data: breakdownData)

            let categoriesData = entry.categories.isEmpty ? nil : (try? encoder.encode(entry.categories))
            Self.bindOptionalBlob(stmt, index: 16, data: categoriesData)

            let faceCropsData = entry.faceCrops.isEmpty ? nil : (try? encoder.encode(entry.faceCrops))
            Self.bindOptionalBlob(stmt, index: 17, data: faceCropsData)

            if let ocr = entry.ocrText, !ocr.isEmpty {
                sqlite3_bind_text(stmt, 18, ocr, -1, sqliteTransient)
            } else {
                sqlite3_bind_null(stmt, 18)
            }

            let rawLabelsData = entry.rawLabels.isEmpty ? nil : (try? encoder.encode(entry.rawLabels))
            Self.bindOptionalBlob(stmt, index: 19, data: rawLabelsData)

            sqlite3_bind_double(stmt, 20, now)

            if sqlite3_step(stmt) != SQLITE_DONE {
                return
            }
        }

        if executeSQL("COMMIT;", on: db) {
            committed = true
            invalidateInMemoryCaches()
        }
    }

    public func deleteEntries(for assetIDs: [String]) async {
        guard !assetIDs.isEmpty, let db = ensureOpen() else { return }

        let uniqueIDs = Array(Set(assetIDs))
        guard executeSQL("BEGIN IMMEDIATE;", on: db) else { return }
        var committed = false
        defer {
            if !committed {
                executeSQL("ROLLBACK;", on: db)
            }
        }

        for chunkStart in stride(from: 0, to: uniqueIDs.count, by: Self.queryChunkSize) {
            let chunkEnd = min(chunkStart + Self.queryChunkSize, uniqueIDs.count)
            let chunk = Array(uniqueIDs[chunkStart..<chunkEnd])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ",")
            let sql = "DELETE FROM photo_analysis_cache WHERE asset_id IN (\(placeholders));"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                return
            }
            defer { sqlite3_finalize(stmt) }

            for (offset, assetID) in chunk.enumerated() {
                sqlite3_bind_text(stmt, Int32(offset + 1), assetID, -1, sqliteTransient)
            }

            if sqlite3_step(stmt) != SQLITE_DONE {
                return
            }
        }

        if executeSQL("COMMIT;", on: db) {
            committed = true
            invalidateInMemoryCaches()
        }
    }

    public func pruneStaleEntries(validAssetIDs: Set<String>?, currentVersion: Int) async {
        guard let db = ensureOpen() else { return }
        var didModify = false

        var versionStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "DELETE FROM photo_analysis_cache WHERE cache_version < ?;", -1, &versionStmt, nil) == SQLITE_OK,
           let versionStmt {
            sqlite3_bind_int(versionStmt, 1, Int32(currentVersion))
            if sqlite3_step(versionStmt) == SQLITE_DONE, sqlite3_changes(db) > 0 {
                didModify = true
            }
            sqlite3_finalize(versionStmt)
        }

        if let validAssetIDs {
            var existingIDs = Set<String>()
            var selectStmt: OpaquePointer?
            if sqlite3_prepare_v2(
                db,
                "SELECT asset_id FROM photo_analysis_cache WHERE asset_id NOT LIKE 'file://%';",
                -1,
                &selectStmt,
                nil
            ) == SQLITE_OK, let selectStmt {
                while sqlite3_step(selectStmt) == SQLITE_ROW {
                    if let cStr = sqlite3_column_text(selectStmt, 0) {
                        existingIDs.insert(String(cString: cStr))
                    }
                }
                sqlite3_finalize(selectStmt)
            }

            let orphans = existingIDs.subtracting(validAssetIDs)
            if !orphans.isEmpty {
                await deleteEntries(for: Array(orphans))
                didModify = true
            }
        }

        if didModify {
            invalidateInMemoryCaches()
        }
    }

    public func clearAll() async {
        invalidateInMemoryCaches()
        guard let db = ensureOpen() else { return }
        executeSQL("DELETE FROM photo_analysis_cache;", on: db)
        executeSQL("PRAGMA wal_checkpoint(TRUNCATE);", on: db)
        executeSQL("VACUUM;", on: db)
    }

    private func invalidateInMemoryCaches() {
        cachedAllFeaturePrints = nil
        cachedAllFaceCrops = nil
    }

    public func stats() async -> CacheStats {
        guard let db = ensureOpen() else {
            return CacheStats(entryCount: 0, databaseSizeBytes: 0)
        }

        var count = 0
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM photo_analysis_cache;", -1, &stmt, nil) == SQLITE_OK,
           let stmt {
            defer { sqlite3_finalize(stmt) }
            if sqlite3_step(stmt) == SQLITE_ROW {
                count = Int(sqlite3_column_int64(stmt, 0))
            }
        }

        let totalBytes = Self.fileSizeBytes(atPath: databaseURL.path)
            + Self.fileSizeBytes(atPath: databaseURL.path + "-wal")
            + Self.fileSizeBytes(atPath: databaseURL.path + "-shm")

        return CacheStats(entryCount: count, databaseSizeBytes: totalBytes)
    }

    public func loadAllFeaturePrints() async -> [String: Data] {
        if let cached = cachedAllFeaturePrints {
            return cached
        }
        guard let db = ensureOpen() else { return [:] }

        let sql = "SELECT asset_id, feature_print FROM photo_analysis_cache WHERE feature_print IS NOT NULL;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return [:]
        }
        defer { sqlite3_finalize(stmt) }

        var result: [String: Data] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idCString = sqlite3_column_text(stmt, 0),
                  let data = Self.readBlob(stmt, column: 1) else {
                continue
            }
            result[String(cString: idCString)] = data
        }
        cachedAllFeaturePrints = result
        return result
    }

    public func loadAllFaceCrops() async -> [String: [FaceCropRecord]] {
        if let cached = cachedAllFaceCrops {
            return cached
        }
        guard let db = ensureOpen() else { return [:] }

        let sql = "SELECT asset_id, face_crops_json FROM photo_analysis_cache WHERE face_crops_json IS NOT NULL;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return [:]
        }
        defer { sqlite3_finalize(stmt) }

        let decoder = JSONDecoder()
        var result: [String: [FaceCropRecord]] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idCString = sqlite3_column_text(stmt, 0),
                  let data = Self.readBlob(stmt, column: 1),
                  let crops = try? decoder.decode([FaceCropRecord].self, from: data),
                  !crops.isEmpty else {
                continue
            }
            result[String(cString: idCString)] = crops
        }
        cachedAllFaceCrops = result
        return result
    }

    public func loadSavedPeople() async -> [SavedPersonGroup] {
        guard let db = ensureOpen() else { return [] }

        let sql = "SELECT payload_json FROM saved_people ORDER BY updated_at DESC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        let decoder = JSONDecoder()
        var groups: [SavedPersonGroup] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let data = Self.readBlob(stmt, column: 0),
                  let group = try? decoder.decode(SavedPersonGroup.self, from: data) else {
                continue
            }
            groups.append(group)
        }
        return groups
    }

    public func savePersonGroup(_ group: SavedPersonGroup) async {
        guard let db = ensureOpen() else { return }
        guard let payloadData = try? JSONEncoder().encode(group) else { return }

        let sql = """
        INSERT INTO saved_people (group_id, payload_json, updated_at)
        VALUES (?, ?, ?)
        ON CONFLICT(group_id) DO UPDATE SET
            payload_json = excluded.payload_json,
            updated_at = excluded.updated_at;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, group.id, -1, sqliteTransient)
        Self.bindOptionalBlob(stmt, index: 2, data: payloadData)
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        _ = sqlite3_step(stmt)
    }

    public func deletePersonGroup(id: String) async {
        guard let db = ensureOpen() else { return }
        let sql = "DELETE FROM saved_people WHERE group_id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, id, -1, sqliteTransient)
        _ = sqlite3_step(stmt)
    }

    public func loadPersonNames() async -> [String: String] {
        guard let db = ensureOpen() else { return [:] }

        let sql = "SELECT cluster_id, custom_name FROM person_names;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return [:]
        }
        defer { sqlite3_finalize(stmt) }

        var names: [String: String] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idCStr = sqlite3_column_text(stmt, 0),
                  let nameCStr = sqlite3_column_text(stmt, 1) else {
                continue
            }
            names[String(cString: idCStr)] = String(cString: nameCStr)
        }
        return names
    }

    public func savePersonName(clusterID: String, name: String) async {
        guard let db = ensureOpen() else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            let sql = "DELETE FROM person_names WHERE cluster_id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, clusterID, -1, sqliteTransient)
            _ = sqlite3_step(stmt)
            return
        }

        let sql = """
        INSERT INTO person_names (cluster_id, custom_name)
        VALUES (?, ?)
        ON CONFLICT(cluster_id) DO UPDATE SET custom_name = excluded.custom_name;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, clusterID, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 2, trimmed, -1, sqliteTransient)
        _ = sqlite3_step(stmt)
    }

    // MARK: - Helpers

    private static func readBlob(_ stmt: OpaquePointer, column: Int32) -> Data? {
        guard sqlite3_column_type(stmt, column) == SQLITE_BLOB,
              let bytes = sqlite3_column_blob(stmt, column) else {
            return nil
        }
        let count = Int(sqlite3_column_bytes(stmt, column))
        return count > 0 ? Data(bytes: bytes, count: count) : nil
    }

    private static func bindOptionalBlob(_ stmt: OpaquePointer, index: Int32, data: Data?) {
        if let data, !data.isEmpty {
            data.withUnsafeBytes { rawBuffer in
                _ = sqlite3_bind_blob(stmt, index, rawBuffer.baseAddress, Int32(data.count), sqliteTransient)
            }
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private static func fileSizeBytes(atPath path: String) -> Int64 {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let number = attrs[.size] as? NSNumber else {
            return 0
        }
        return number.int64Value
    }
}
