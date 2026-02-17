import Foundation

enum AssetStatus: String, Codable {
    case pendingCache = "pending_cache"
    case cached
    case analyzing
    case done
    case failed
}

struct Asset: Identifiable, Codable, Equatable {
    let id: String
    let eventId: String
    let relativePath: String
    let fileSize: Int64
    let fileMTime: Date
    let fileType: String
    let cacheKey: String
    var cacheRelativePath: String?
    var status: AssetStatus
    var errorMessage: String?
    var takenAt: Date?
    var width: Int?
    var height: Int?
}
