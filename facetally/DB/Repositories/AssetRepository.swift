import Foundation
import SQLite3

struct AssetStatusCounts {
    var pendingCache: Int = 0
    var cached: Int = 0
    var analyzing: Int = 0
    var done: Int = 0
    var failed: Int = 0

    var total: Int {
        pendingCache + cached + analyzing + done + failed
    }
}

final class AssetRepository {
    private let database: AppDatabase

    init(database: AppDatabase) {
        self.database = database
    }

    func upsertScannedAsset(_ asset: Asset) throws {
        try database.execute(
            sql: """
            INSERT INTO Asset (
                id, eventId, relativePath, fileSize, fileMTime, fileType,
                cacheKey, cacheRelativePath, status, errorMessage, takenAt, width, height
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(eventId, relativePath) DO UPDATE SET
                fileSize = excluded.fileSize,
                fileMTime = excluded.fileMTime,
                fileType = excluded.fileType,
                cacheKey = excluded.cacheKey,
                cacheRelativePath = CASE
                    WHEN Asset.cacheKey = excluded.cacheKey THEN Asset.cacheRelativePath
                    ELSE NULL
                END,
                status = CASE
                    WHEN Asset.cacheKey = excluded.cacheKey THEN Asset.status
                    ELSE 'pending_cache'
                END,
                errorMessage = NULL,
                takenAt = excluded.takenAt,
                width = excluded.width,
                height = excluded.height
            """,
            bindings: [
                .text(asset.id),
                .text(asset.eventId),
                .text(asset.relativePath),
                .int64(asset.fileSize),
                .double(asset.fileMTime.timeIntervalSince1970),
                .text(asset.fileType),
                .text(asset.cacheKey),
                asset.cacheRelativePath.map(SQLiteValue.text) ?? .null,
                .text(asset.status.rawValue),
                asset.errorMessage.map(SQLiteValue.text) ?? .null,
                asset.takenAt.map { .double($0.timeIntervalSince1970) } ?? .null,
                asset.width.map(SQLiteValue.int) ?? .null,
                asset.height.map(SQLiteValue.int) ?? .null
            ]
        )
    }

    func fetchAsset(id: String) throws -> Asset? {
        try database.fetchOne(
            sql: """
            SELECT id, eventId, relativePath, fileSize, fileMTime, fileType, cacheKey,
                   cacheRelativePath, status, errorMessage, takenAt, width, height
            FROM Asset
            WHERE id = ?
            LIMIT 1
            """,
            bindings: [.text(id)],
            map: mapAsset
        )
    }

    func fetchAssets(eventId: String, status: AssetStatus? = nil) throws -> [Asset] {
        if let status {
            return try database.fetchAll(
                sql: """
                SELECT id, eventId, relativePath, fileSize, fileMTime, fileType, cacheKey,
                       cacheRelativePath, status, errorMessage, takenAt, width, height
                FROM Asset
                WHERE eventId = ? AND status = ?
                ORDER BY fileMTime ASC
                """,
                bindings: [.text(eventId), .text(status.rawValue)],
                map: mapAsset
            )
        }

        return try database.fetchAll(
            sql: """
            SELECT id, eventId, relativePath, fileSize, fileMTime, fileType, cacheKey,
                   cacheRelativePath, status, errorMessage, takenAt, width, height
            FROM Asset
            WHERE eventId = ?
            ORDER BY fileMTime ASC
            """,
            bindings: [.text(eventId)],
            map: mapAsset
        )
    }

    func claimNextPendingCache(eventId: String) throws -> Asset? {
        try claimNext(eventId: eventId, current: .pendingCache, next: .analyzing)
    }

    func claimNextCached(eventId: String) throws -> Asset? {
        try claimNext(eventId: eventId, current: .cached, next: .analyzing)
    }

    func recoverInterruptedAnalyzingAssets(eventId: String) throws {
        try database.execute(
            sql: """
            UPDATE Asset
            SET status = 'pending_cache'
            WHERE eventId = ? AND status = 'analyzing' AND cacheRelativePath IS NULL
            """,
            bindings: [.text(eventId)]
        )

        try database.execute(
            sql: """
            UPDATE Asset
            SET status = 'cached'
            WHERE eventId = ? AND status = 'analyzing' AND cacheRelativePath IS NOT NULL
            """,
            bindings: [.text(eventId)]
        )
    }

    func markCached(assetId: String, cacheRelativePath: String) throws {
        try database.execute(
            sql: """
            UPDATE Asset
            SET cacheRelativePath = ?, status = 'cached', errorMessage = NULL
            WHERE id = ?
            """,
            bindings: [.text(cacheRelativePath), .text(assetId)]
        )
    }

    func markDone(assetId: String) throws {
        try database.execute(
            sql: "UPDATE Asset SET status = 'done', errorMessage = NULL WHERE id = ?",
            bindings: [.text(assetId)]
        )
    }

    func markFailed(assetId: String, reason: String) throws {
        try database.execute(
            sql: "UPDATE Asset SET status = 'failed', errorMessage = ? WHERE id = ?",
            bindings: [.text(reason), .text(assetId)]
        )
    }

    func fetchFailed(eventId: String, limit: Int = 200) throws -> [Asset] {
        try database.fetchAll(
            sql: """
            SELECT id, eventId, relativePath, fileSize, fileMTime, fileType, cacheKey,
                   cacheRelativePath, status, errorMessage, takenAt, width, height
            FROM Asset
            WHERE eventId = ? AND status = 'failed'
            ORDER BY fileMTime DESC
            LIMIT ?
            """,
            bindings: [.text(eventId), .int(limit)],
            map: mapAsset
        )
    }

    func statusCounts(eventId: String) throws -> AssetStatusCounts {
        let pairs: [(String, Int)] = try database.fetchAll(
            sql: "SELECT status, COUNT(*) FROM Asset WHERE eventId = ? GROUP BY status",
            bindings: [.text(eventId)]
        ) { statement in
            (AppDatabase.string(from: statement, index: 0), Int(sqlite3_column_int64(statement, 1)))
        }

        var counts = AssetStatusCounts()
        for (statusRaw, count) in pairs {
            if let status = AssetStatus(rawValue: statusRaw) {
                switch status {
                case .pendingCache:
                    counts.pendingCache = count
                case .cached:
                    counts.cached = count
                case .analyzing:
                    counts.analyzing = count
                case .done:
                    counts.done = count
                case .failed:
                    counts.failed = count
                }
            }
        }
        return counts
    }

    private func claimNext(eventId: String, current: AssetStatus, next: AssetStatus) throws -> Asset? {
        try database.transaction { connection in
            guard let asset = try database.fetchOne(
                sql: """
                SELECT id, eventId, relativePath, fileSize, fileMTime, fileType, cacheKey,
                       cacheRelativePath, status, errorMessage, takenAt, width, height
                FROM Asset
                WHERE eventId = ? AND status = ?
                ORDER BY fileMTime ASC
                LIMIT 1
                """,
                bindings: [.text(eventId), .text(current.rawValue)],
                on: connection,
                map: mapAsset
            ) else {
                return nil
            }

            try database.execute(
                sql: "UPDATE Asset SET status = ? WHERE id = ? AND status = ?",
                bindings: [.text(next.rawValue), .text(asset.id), .text(current.rawValue)],
                on: connection
            )

            var updated = asset
            updated.status = next
            return updated
        }
    }

    private func mapAsset(statement: OpaquePointer) -> Asset {
        Asset(
            id: AppDatabase.string(from: statement, index: 0),
            eventId: AppDatabase.string(from: statement, index: 1),
            relativePath: AppDatabase.string(from: statement, index: 2),
            fileSize: sqlite3_column_int64(statement, 3),
            fileMTime: Date(timeIntervalSince1970: sqlite3_column_double(statement, 4)),
            fileType: AppDatabase.string(from: statement, index: 5),
            cacheKey: AppDatabase.string(from: statement, index: 6),
            cacheRelativePath: AppDatabase.optionalString(from: statement, index: 7),
            status: AssetStatus(rawValue: AppDatabase.string(from: statement, index: 8)) ?? .pendingCache,
            errorMessage: AppDatabase.optionalString(from: statement, index: 9),
            takenAt: AppDatabase.optionalDouble(from: statement, index: 10).map(Date.init(timeIntervalSince1970:)),
            width: AppDatabase.optionalInt(from: statement, index: 11),
            height: AppDatabase.optionalInt(from: statement, index: 12)
        )
    }
}
