import Foundation

struct Event: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var createdAt: Date
    var folderBookmark: Data
    var folderDisplayPath: String
}
