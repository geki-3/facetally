import CoreGraphics
import Foundation

struct Face: Identifiable, Codable, Equatable {
    let id: String
    let eventId: String
    let photoId: String
    var boundingBoxX: Double
    var boundingBoxY: Double
    var boundingBoxW: Double
    var boundingBoxH: Double
    var faceArea: Double
    var quality: Double
    var embeddingData: Data
    var clusterId: String

    var boundingBox: CGRect {
        CGRect(x: boundingBoxX, y: boundingBoxY, width: boundingBoxW, height: boundingBoxH)
    }
}

struct FaceCandidate {
    let boundingBox: CGRect
    let area: Double
    let embeddingData: Data
    let quality: Double
}
