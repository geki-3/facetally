import Foundation
import SQLite3

final class EventRepository {
    private let database: AppDatabase

    init(database: AppDatabase) {
        self.database = database
    }

    func fetchEvents() throws -> [Event] {
        try database.fetchAll(
            sql: "SELECT id, name, createdAt, folderBookmark, folderDisplayPath FROM Event ORDER BY createdAt DESC"
        ) { statement in
            Event(
                id: AppDatabase.string(from: statement, index: 0),
                name: AppDatabase.string(from: statement, index: 1),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
                folderBookmark: AppDatabase.data(from: statement, index: 3),
                folderDisplayPath: AppDatabase.string(from: statement, index: 4)
            )
        }
    }

    func fetchEvent(id: String) throws -> Event? {
        try database.fetchOne(
            sql: "SELECT id, name, createdAt, folderBookmark, folderDisplayPath FROM Event WHERE id = ? LIMIT 1",
            bindings: [.text(id)]
        ) { statement in
            Event(
                id: AppDatabase.string(from: statement, index: 0),
                name: AppDatabase.string(from: statement, index: 1),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
                folderBookmark: AppDatabase.data(from: statement, index: 3),
                folderDisplayPath: AppDatabase.string(from: statement, index: 4)
            )
        }
    }

    @discardableResult
    func createEvent(name: String, folderBookmark: Data, folderDisplayPath: String) throws -> Event {
        let event = Event(
            id: UUID().uuidString,
            name: name,
            createdAt: Date(),
            folderBookmark: folderBookmark,
            folderDisplayPath: folderDisplayPath
        )

        try database.execute(
            sql: """
            INSERT INTO Event (id, name, createdAt, folderBookmark, folderDisplayPath)
            VALUES (?, ?, ?, ?, ?)
            """,
            bindings: [
                .text(event.id),
                .text(event.name),
                .double(event.createdAt.timeIntervalSince1970),
                .data(event.folderBookmark),
                .text(event.folderDisplayPath)
            ]
        )

        return event
    }

    func updateEventName(id: String, name: String) throws {
        try database.execute(
            sql: "UPDATE Event SET name = ? WHERE id = ?",
            bindings: [.text(name), .text(id)]
        )
    }

    func updateFolderBookmark(eventId: String, bookmark: Data) throws {
        try database.execute(
            sql: "UPDATE Event SET folderBookmark = ? WHERE id = ?",
            bindings: [.data(bookmark), .text(eventId)]
        )
    }

    func deleteEvent(id: String) throws {
        try database.execute(sql: "DELETE FROM Event WHERE id = ?", bindings: [.text(id)])
    }
}
