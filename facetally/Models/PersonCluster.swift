import Foundation

struct EmbeddingSample: Codable, Equatable {
    var embeddingData: Data
    var quality: Double
}

struct PersonCluster: Identifiable, Codable, Equatable {
    let id: String
    let eventId: String
    var displayName: String?
    var coverFaceId: String?
    var centroidEmbeddingData: Data
    var repEmbeddingsData: Data
    var photoCount: Int
    var faceCount: Int
    var lastSeenAt: Date?

    var safeDisplayName: String {
        if let displayName, !displayName.isEmpty {
            return displayName
        }
        return "Person \(id.prefix(6))"
    }
}
