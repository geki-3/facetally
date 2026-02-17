import Foundation
import SQLite3

final class ClusterRepository {
    private let database: AppDatabase

    init(database: AppDatabase) {
        self.database = database
    }

    func fetchClusters(eventId: String) throws -> [PersonCluster] {
        try database.fetchAll(
            sql: """
            SELECT id, eventId, displayName, coverFaceId, centroidEmbeddingData, repEmbeddingsData,
                   photoCount, faceCount, lastSeenAt
            FROM PersonCluster
            WHERE eventId = ?
            ORDER BY photoCount DESC
            """,
            bindings: [.text(eventId)],
            map: mapCluster
        )
    }

    func fetchCluster(id: String) throws -> PersonCluster? {
        try database.fetchOne(
            sql: """
            SELECT id, eventId, displayName, coverFaceId, centroidEmbeddingData, repEmbeddingsData,
                   photoCount, faceCount, lastSeenAt
            FROM PersonCluster
            WHERE id = ?
            LIMIT 1
            """,
            bindings: [.text(id)],
            map: mapCluster
        )
    }

    func upsertCluster(_ cluster: PersonCluster) throws {
        try database.write { connection in
            try upsertCluster(cluster, on: connection)
        }
    }

    func upsertClusters(_ clusters: [PersonCluster]) throws {
        guard !clusters.isEmpty else {
            return
        }

        try database.transaction { connection in
            for cluster in clusters {
                try upsertCluster(cluster, on: connection)
            }
        }
    }

    func deleteCluster(id: String) throws {
        try database.execute(sql: "DELETE FROM PersonCluster WHERE id = ?", bindings: [.text(id)])
    }

    func updateDisplayName(clusterId: String, displayName: String?) throws {
        try database.execute(
            sql: "UPDATE PersonCluster SET displayName = ? WHERE id = ?",
            bindings: [displayName.map(SQLiteValue.text) ?? .null, .text(clusterId)]
        )
    }

    func countClusters(eventId: String) throws -> Int {
        try database.scalarInt(
            sql: "SELECT COUNT(*) FROM PersonCluster WHERE eventId = ?",
            bindings: [.text(eventId)]
        )
    }

    func mergeClusters(eventId: String, sourceId: String, targetId: String, repCount: Int) throws {
        guard sourceId != targetId else {
            return
        }

        guard
            var target = try fetchCluster(id: targetId),
            let source = try fetchCluster(id: sourceId)
        else {
            return
        }

        try database.transaction { connection in
            try database.execute(
                sql: "UPDATE Face SET clusterId = ? WHERE eventId = ? AND clusterId = ?",
                bindings: [.text(targetId), .text(eventId), .text(sourceId)],
                on: connection
            )

            target.faceCount += source.faceCount
            target.photoCount += source.photoCount
            target.lastSeenAt = maxDate(target.lastSeenAt, source.lastSeenAt)
            target.repEmbeddingsData = mergeRepEmbeddings(
                lhs: target.repEmbeddingsData,
                rhs: source.repEmbeddingsData,
                repCount: repCount
            )

            try upsertCluster(target, on: connection)
            try database.execute(
                sql: "DELETE FROM PersonCluster WHERE id = ?",
                bindings: [.text(sourceId)],
                on: connection
            )
        }
    }

    func rebuildCounts(eventId: String, subjectPriorityEnabled: Bool, topN: Int) throws {
        let faceRows: [FaceStatRow] = try database.fetchAll(
            sql: "SELECT id, photoId, clusterId, faceArea FROM Face WHERE eventId = ?",
            bindings: [.text(eventId)]
        ) { statement in
            FaceStatRow(
                faceId: AppDatabase.string(from: statement, index: 0),
                photoId: AppDatabase.string(from: statement, index: 1),
                clusterId: AppDatabase.string(from: statement, index: 2),
                area: sqlite3_column_double(statement, 3)
            )
        }

        let clusterIds: [String] = try database.fetchAll(
            sql: "SELECT id FROM PersonCluster WHERE eventId = ?",
            bindings: [.text(eventId)]
        ) { statement in
            AppDatabase.string(from: statement, index: 0)
        }

        var faceCounts: [String: Int] = [:]
        var photoFaces: [String: [FaceStatRow]] = [:]
        var largestFaceForCluster: [String: (faceId: String, area: Double)] = [:]

        for row in faceRows {
            faceCounts[row.clusterId, default: 0] += 1
            photoFaces[row.photoId, default: []].append(row)
            if let current = largestFaceForCluster[row.clusterId] {
                if row.area > current.area {
                    largestFaceForCluster[row.clusterId] = (row.faceId, row.area)
                }
            } else {
                largestFaceForCluster[row.clusterId] = (row.faceId, row.area)
            }
        }

        var photoCounts: [String: Int] = [:]
        for (_, faces) in photoFaces {
            let sorted = faces.sorted { $0.area > $1.area }
            let countedFaces = subjectPriorityEnabled ? Array(sorted.prefix(max(1, topN))) : sorted
            let uniqueClusters = Set(countedFaces.map(\.clusterId))
            for clusterId in uniqueClusters {
                photoCounts[clusterId, default: 0] += 1
            }
        }

        try database.transaction { connection in
            for clusterId in clusterIds {
                try database.execute(
                    sql: """
                    UPDATE PersonCluster
                    SET photoCount = ?, faceCount = ?, coverFaceId = ?
                    WHERE id = ?
                    """,
                    bindings: [
                        .int(photoCounts[clusterId, default: 0]),
                        .int(faceCounts[clusterId, default: 0]),
                        largestFaceForCluster[clusterId].map { .text($0.faceId) } ?? .null,
                        .text(clusterId)
                    ],
                    on: connection
                )
            }
        }
    }

    private func upsertCluster(_ cluster: PersonCluster, on connection: OpaquePointer) throws {
        try database.execute(
            sql: """
            INSERT INTO PersonCluster (
                id, eventId, displayName, coverFaceId, centroidEmbeddingData, repEmbeddingsData,
                photoCount, faceCount, lastSeenAt
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                displayName = excluded.displayName,
                coverFaceId = excluded.coverFaceId,
                centroidEmbeddingData = excluded.centroidEmbeddingData,
                repEmbeddingsData = excluded.repEmbeddingsData,
                photoCount = excluded.photoCount,
                faceCount = excluded.faceCount,
                lastSeenAt = excluded.lastSeenAt
            """,
            bindings: [
                .text(cluster.id),
                .text(cluster.eventId),
                cluster.displayName.map(SQLiteValue.text) ?? .null,
                cluster.coverFaceId.map(SQLiteValue.text) ?? .null,
                .data(cluster.centroidEmbeddingData),
                .data(cluster.repEmbeddingsData),
                .int(cluster.photoCount),
                .int(cluster.faceCount),
                cluster.lastSeenAt.map { .double($0.timeIntervalSince1970) } ?? .null
            ],
            on: connection
        )
    }

    private func mapCluster(statement: OpaquePointer) -> PersonCluster {
        PersonCluster(
            id: AppDatabase.string(from: statement, index: 0),
            eventId: AppDatabase.string(from: statement, index: 1),
            displayName: AppDatabase.optionalString(from: statement, index: 2),
            coverFaceId: AppDatabase.optionalString(from: statement, index: 3),
            centroidEmbeddingData: AppDatabase.data(from: statement, index: 4),
            repEmbeddingsData: AppDatabase.data(from: statement, index: 5),
            photoCount: Int(sqlite3_column_int64(statement, 6)),
            faceCount: Int(sqlite3_column_int64(statement, 7)),
            lastSeenAt: AppDatabase.optionalDouble(from: statement, index: 8).map(Date.init(timeIntervalSince1970:))
        )
    }

    private func mergeRepEmbeddings(lhs: Data, rhs: Data, repCount: Int) -> Data {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        let leftSamples = (try? decoder.decode([EmbeddingSample].self, from: lhs)) ?? []
        let rightSamples = (try? decoder.decode([EmbeddingSample].self, from: rhs)) ?? []
        let merged = (leftSamples + rightSamples)
            .sorted { $0.quality > $1.quality }
            .prefix(repCount)
        return (try? encoder.encode(Array(merged))) ?? lhs
    }

    private func maxDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case (.some(let l), .some(let r)):
            return max(l, r)
        case (.some(let l), .none):
            return l
        case (.none, .some(let r)):
            return r
        case (.none, .none):
            return nil
        }
    }
}

private struct FaceStatRow {
    let faceId: String
    let photoId: String
    let clusterId: String
    let area: Double
}
