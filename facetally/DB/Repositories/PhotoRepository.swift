import Foundation
import SQLite3

final class PhotoRepository {
    private let database: AppDatabase

    init(database: AppDatabase) {
        self.database = database
    }

    @discardableResult
    func upsertPhoto(eventId: String, assetId: String, takenAt: Date?) throws -> Photo {
        let photoId = "photo_\(assetId)"
        try database.execute(
            sql: """
            INSERT INTO Photo (id, eventId, assetId, takenAt, analysisStatus, faceCount)
            VALUES (?, ?, ?, ?, 'pending', 0)
            ON CONFLICT(eventId, assetId) DO UPDATE SET
                takenAt = excluded.takenAt
            """,
            bindings: [
                .text(photoId),
                .text(eventId),
                .text(assetId),
                takenAt.map { .double($0.timeIntervalSince1970) } ?? .null
            ]
        )

        return try fetchPhoto(id: photoId) ?? Photo(
            id: photoId,
            eventId: eventId,
            assetId: assetId,
            takenAt: takenAt,
            analysisStatus: .pending,
            faceCount: 0
        )
    }

    func fetchPhoto(id: String) throws -> Photo? {
        try database.fetchOne(
            sql: "SELECT id, eventId, assetId, takenAt, analysisStatus, faceCount FROM Photo WHERE id = ? LIMIT 1",
            bindings: [.text(id)],
            map: mapPhoto
        )
    }

    func fetchPhoto(eventId: String, assetId: String) throws -> Photo? {
        try database.fetchOne(
            sql: """
            SELECT id, eventId, assetId, takenAt, analysisStatus, faceCount
            FROM Photo
            WHERE eventId = ? AND assetId = ?
            LIMIT 1
            """,
            bindings: [.text(eventId), .text(assetId)],
            map: mapPhoto
        )
    }

    func updateAnalysisResult(photoId: String, status: PhotoAnalysisStatus, faceCount: Int) throws {
        try database.execute(
            sql: "UPDATE Photo SET analysisStatus = ?, faceCount = ? WHERE id = ?",
            bindings: [.text(status.rawValue), .int(faceCount), .text(photoId)]
        )
    }

    func markFailed(photoId: String) throws {
        try database.execute(
            sql: "UPDATE Photo SET analysisStatus = 'failed' WHERE id = ?",
            bindings: [.text(photoId)]
        )
    }

    func fetchClusterPhotos(clusterId: String, eventId: String, limit: Int = 200) throws -> [ClusterPhotoRow] {
        try database.fetchAll(
            sql: """
            SELECT DISTINCT Photo.id, Photo.assetId, Asset.relativePath, Asset.cacheRelativePath
            FROM Face
            JOIN Photo ON Photo.id = Face.photoId
            JOIN Asset ON Asset.id = Photo.assetId
            WHERE Face.eventId = ? AND Face.clusterId = ?
            ORDER BY Asset.fileMTime DESC
            LIMIT ?
            """,
            bindings: [.text(eventId), .text(clusterId), .int(limit)]
        ) { statement in
            ClusterPhotoRow(
                photoId: AppDatabase.string(from: statement, index: 0),
                assetId: AppDatabase.string(from: statement, index: 1),
                relativePath: AppDatabase.string(from: statement, index: 2),
                cacheRelativePath: AppDatabase.optionalString(from: statement, index: 3)
            )
        }
    }

    private func mapPhoto(statement: OpaquePointer) -> Photo {
        Photo(
            id: AppDatabase.string(from: statement, index: 0),
            eventId: AppDatabase.string(from: statement, index: 1),
            assetId: AppDatabase.string(from: statement, index: 2),
            takenAt: AppDatabase.optionalDouble(from: statement, index: 3).map(Date.init(timeIntervalSince1970:)),
            analysisStatus: PhotoAnalysisStatus(rawValue: AppDatabase.string(from: statement, index: 4)) ?? .pending,
            faceCount: Int(sqlite3_column_int64(statement, 5))
        )
    }
}

struct ClusterPhotoRow: Identifiable {
    var id: String { photoId }
    let photoId: String
    let assetId: String
    let relativePath: String
    let cacheRelativePath: String?
}
