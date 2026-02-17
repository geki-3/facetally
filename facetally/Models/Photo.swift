import Foundation

enum PhotoAnalysisStatus: String, Codable {
    case pending
    case done
    case failed
}

struct Photo: Identifiable, Codable, Equatable {
    let id: String
    let eventId: String
    let assetId: String
    var takenAt: Date?
    var analysisStatus: PhotoAnalysisStatus
    var faceCount: Int
}
