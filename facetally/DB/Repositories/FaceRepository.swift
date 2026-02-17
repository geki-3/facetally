import Foundation
import SQLite3

final class FaceRepository {
    private let database: AppDatabase

    init(database: AppDatabase) {
        self.database = database
    }

    func deleteFaces(photoId: String) throws {
        try database.execute(sql: "DELETE FROM Face WHERE photoId = ?", bindings: [.text(photoId)])
    }

    func insertFaces(_ faces: [Face]) throws {
        guard !faces.isEmpty else {
            return
        }

        try database.transaction { connection in
            for face in faces {
                try database.execute(
                    sql: """
                    INSERT INTO Face (
                        id, eventId, photoId, boundingBoxX, boundingBoxY, boundingBoxW, boundingBoxH,
                        faceArea, quality, embeddingData, clusterId
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    bindings: [
                        .text(face.id),
                        .text(face.eventId),
                        .text(face.photoId),
                        .double(face.boundingBoxX),
                        .double(face.boundingBoxY),
                        .double(face.boundingBoxW),
                        .double(face.boundingBoxH),
                        .double(face.faceArea),
                        .double(face.quality),
                        .data(face.embeddingData),
                        .text(face.clusterId)
                    ],
                    on: connection
                )
            }
        }
    }

    func faceCount(eventId: String) throws -> Int {
        try database.scalarInt(
            sql: "SELECT COUNT(*) FROM Face WHERE eventId = ?",
            bindings: [.text(eventId)]
        )
    }

    func fetchFaces(eventId: String, clusterId: String? = nil) throws -> [Face] {
        if let clusterId {
            return try database.fetchAll(
                sql: """
                SELECT id, eventId, photoId, boundingBoxX, boundingBoxY, boundingBoxW, boundingBoxH,
                       faceArea, quality, embeddingData, clusterId
                FROM Face
                WHERE eventId = ? AND clusterId = ?
                ORDER BY faceArea DESC
                """,
                bindings: [.text(eventId), .text(clusterId)],
                map: mapFace
            )
        }

        return try database.fetchAll(
            sql: """
            SELECT id, eventId, photoId, boundingBoxX, boundingBoxY, boundingBoxW, boundingBoxH,
                   faceArea, quality, embeddingData, clusterId
            FROM Face
            WHERE eventId = ?
            ORDER BY faceArea DESC
            """,
            bindings: [.text(eventId)],
            map: mapFace
        )
    }

    func updateCluster(faceIds: [String], clusterId: String) throws {
        guard !faceIds.isEmpty else {
            return
        }

        let placeholders = faceIds.map { _ in "?" }.joined(separator: ",")
        let bindings: [SQLiteValue] = [.text(clusterId)] + faceIds.map(SQLiteValue.text)
        try database.execute(
            sql: "UPDATE Face SET clusterId = ? WHERE id IN (\(placeholders))",
            bindings: bindings
        )
    }

    func fetchFace(id: String) throws -> Face? {
        try database.fetchOne(
            sql: """
            SELECT id, eventId, photoId, boundingBoxX, boundingBoxY, boundingBoxW, boundingBoxH,
                   faceArea, quality, embeddingData, clusterId
            FROM Face
            WHERE id = ?
            LIMIT 1
            """,
            bindings: [.text(id)],
            map: mapFace
        )
    }

    private func mapFace(statement: OpaquePointer) -> Face {
        Face(
            id: AppDatabase.string(from: statement, index: 0),
            eventId: AppDatabase.string(from: statement, index: 1),
            photoId: AppDatabase.string(from: statement, index: 2),
            boundingBoxX: sqlite3_column_double(statement, 3),
            boundingBoxY: sqlite3_column_double(statement, 4),
            boundingBoxW: sqlite3_column_double(statement, 5),
            boundingBoxH: sqlite3_column_double(statement, 6),
            faceArea: sqlite3_column_double(statement, 7),
            quality: sqlite3_column_double(statement, 8),
            embeddingData: AppDatabase.data(from: statement, index: 9),
            clusterId: AppDatabase.string(from: statement, index: 10)
        )
    }
}
