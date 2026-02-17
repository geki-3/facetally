import Foundation
import SQLite3

enum DatabaseError: Error, LocalizedError {
    case open(String)
    case prepare(String)
    case bind(String)
    case step(String)
    case migration(String)

    var errorDescription: String? {
        switch self {
        case .open(let message):
            return "DB open error: \(message)"
        case .prepare(let message):
            return "DB prepare error: \(message)"
        case .bind(let message):
            return "DB bind error: \(message)"
        case .step(let message):
            return "DB step error: \(message)"
        case .migration(let message):
            return "DB migration error: \(message)"
        }
    }
}

enum SQLiteValue {
    case text(String)
    case int64(Int64)
    case int(Int)
    case double(Double)
    case data(Data)
    case null
}

private let sqliteTransientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class AppDatabase {
    private let queue = DispatchQueue(label: "facetally.db.queue")
    private let db: OpaquePointer

    let databaseURL: URL

    init(fileManager: FileManager = .default) throws {
        let appSupport = try Self.applicationSupportDirectory(fileManager: fileManager)
        try fileManager.createDirectory(at: appSupport, withIntermediateDirectories: true)

        databaseURL = appSupport.appendingPathComponent("facetally.sqlite")

        var connection: OpaquePointer?
        if sqlite3_open_v2(databaseURL.path, &connection, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            throw DatabaseError.open(String(cString: sqlite3_errmsg(connection)))
        }
        guard let connection else {
            throw DatabaseError.open("Connection is nil")
        }
        db = connection

        try execute(sql: "PRAGMA foreign_keys = ON")
        try execute(sql: "PRAGMA journal_mode = WAL")
        try runMigrations()
    }

    deinit {
        sqlite3_close(db)
    }

    func read<T>(_ block: (OpaquePointer) throws -> T) throws -> T {
        try queue.sync {
            try block(db)
        }
    }

    func write<T>(_ block: (OpaquePointer) throws -> T) throws -> T {
        try queue.sync {
            try block(db)
        }
    }

    func transaction<T>(_ block: (OpaquePointer) throws -> T) throws -> T {
        try write { connection in
            try execute(sql: "BEGIN IMMEDIATE", on: connection)
            do {
                let result = try block(connection)
                try execute(sql: "COMMIT", on: connection)
                return result
            } catch {
                _ = try? execute(sql: "ROLLBACK", on: connection)
                throw error
            }
        }
    }

    func execute(sql: String, bindings: [SQLiteValue] = []) throws {
        try write { connection in
            try execute(sql: sql, bindings: bindings, on: connection)
        }
    }

    func execute(sql: String, bindings: [SQLiteValue] = [], on connection: OpaquePointer) throws {
        let statement = try prepare(sql: sql, on: connection)
        defer { sqlite3_finalize(statement) }
        try bind(bindings, to: statement)
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_ROW {
                // PRAGMA (e.g. journal_mode) may yield rows even for side-effect SQL.
                continue
            }
            if code == SQLITE_DONE {
                return
            }
            throw DatabaseError.step(String(cString: sqlite3_errmsg(connection)))
        }
    }

    func fetchAll<T>(
        sql: String,
        bindings: [SQLiteValue] = [],
        map: (OpaquePointer) throws -> T
    ) throws -> [T] {
        try read { connection in
            try fetchAll(sql: sql, bindings: bindings, on: connection, map: map)
        }
    }

    func fetchAll<T>(
        sql: String,
        bindings: [SQLiteValue] = [],
        on connection: OpaquePointer,
        map: (OpaquePointer) throws -> T
    ) throws -> [T] {
        let statement = try prepare(sql: sql, on: connection)
        defer { sqlite3_finalize(statement) }
        try bind(bindings, to: statement)

        var rows: [T] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_ROW {
                rows.append(try map(statement))
            } else if code == SQLITE_DONE {
                break
            } else {
                throw DatabaseError.step(String(cString: sqlite3_errmsg(connection)))
            }
        }
        return rows
    }

    func fetchOne<T>(
        sql: String,
        bindings: [SQLiteValue] = [],
        map: (OpaquePointer) throws -> T
    ) throws -> T? {
        try read { connection in
            try fetchOne(sql: sql, bindings: bindings, on: connection, map: map)
        }
    }

    func fetchOne<T>(
        sql: String,
        bindings: [SQLiteValue] = [],
        on connection: OpaquePointer,
        map: (OpaquePointer) throws -> T
    ) throws -> T? {
        let statement = try prepare(sql: sql, on: connection)
        defer { sqlite3_finalize(statement) }
        try bind(bindings, to: statement)

        let code = sqlite3_step(statement)
        if code == SQLITE_ROW {
            return try map(statement)
        }
        if code == SQLITE_DONE {
            return nil
        }
        throw DatabaseError.step(String(cString: sqlite3_errmsg(connection)))
    }

    func scalarInt(sql: String, bindings: [SQLiteValue] = []) throws -> Int {
        let value = try fetchOne(sql: sql, bindings: bindings) { statement -> Int in
            Int(sqlite3_column_int64(statement, 0))
        }
        return value ?? 0
    }

    private func runMigrations() throws {
        for migration in Migrations.all {
            do {
                try execute(sql: migration)
            } catch {
                throw DatabaseError.migration("\(error)")
            }
        }
    }

    private func prepare(sql: String, on connection: OpaquePointer) throws -> OpaquePointer {
        var statement: OpaquePointer?
        let code = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
        guard code == SQLITE_OK, let statement else {
            throw DatabaseError.prepare(String(cString: sqlite3_errmsg(connection)))
        }
        return statement
    }

    private func bind(_ bindings: [SQLiteValue], to statement: OpaquePointer) throws {
        for (index, value) in bindings.enumerated() {
            let parameterIndex = Int32(index + 1)
            let code: Int32
            switch value {
            case .text(let text):
                code = sqlite3_bind_text(statement, parameterIndex, (text as NSString).utf8String, -1, sqliteTransientDestructor)
            case .int64(let integer):
                code = sqlite3_bind_int64(statement, parameterIndex, integer)
            case .int(let integer):
                code = sqlite3_bind_int64(statement, parameterIndex, Int64(integer))
            case .double(let double):
                code = sqlite3_bind_double(statement, parameterIndex, double)
            case .data(let data):
                code = data.withUnsafeBytes { rawBuffer in
                    sqlite3_bind_blob(statement, parameterIndex, rawBuffer.baseAddress, Int32(data.count), sqliteTransientDestructor)
                }
            case .null:
                code = sqlite3_bind_null(statement, parameterIndex)
            }
            guard code == SQLITE_OK else {
                throw DatabaseError.bind(String(cString: sqlite3_errmsg(sqlite3_db_handle(statement))))
            }
        }
    }

    static func string(from statement: OpaquePointer, index: Int32) -> String {
        guard let cString = sqlite3_column_text(statement, index) else {
            return ""
        }
        return String(cString: cString)
    }

    static func data(from statement: OpaquePointer, index: Int32) -> Data {
        let length = Int(sqlite3_column_bytes(statement, index))
        guard length > 0, let blob = sqlite3_column_blob(statement, index) else {
            return Data()
        }
        return Data(bytes: blob, count: length)
    }

    static func optionalString(from statement: OpaquePointer, index: Int32) -> String? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return string(from: statement, index: index)
    }

    static func optionalDouble(from statement: OpaquePointer, index: Int32) -> Double? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return sqlite3_column_double(statement, index)
    }

    static func optionalInt(from statement: OpaquePointer, index: Int32) -> Int? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return Int(sqlite3_column_int64(statement, index))
    }

    static func optionalData(from statement: OpaquePointer, index: Int32) -> Data? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else {
            return nil
        }
        return data(from: statement, index: index)
    }

    static func applicationSupportDirectory(fileManager: FileManager = .default) throws -> URL {
        guard let url = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw DatabaseError.open("Failed to resolve Application Support directory")
        }
        return url.appendingPathComponent("facetally", isDirectory: true)
    }
}
