import Foundation
import SQLite3

/// A small wrapper over the system SQLite. Not thread-safe: `TaskStore` (an actor) owns it.
final class SQLiteDatabase {
    enum Value: Equatable {
        case null
        case int(Int64)
        case real(Double)
        case text(String)
    }

    struct SQLiteError: LocalizedError {
        var message: String
        var errorDescription: String? { "SQLite: \(message)" }
    }

    typealias Row = [String: Value]

    private var db: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Opens (creating if needed) the database at `path`, or an in-memory one for ":memory:".
    init(path: String) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "can't open \(path)"
            sqlite3_close(db)
            throw SQLiteError(message: message)
        }
        sqlite3_busy_timeout(db, 5_000)
        try execute("PRAGMA journal_mode = WAL")
        try execute("PRAGMA foreign_keys = ON")
    }

    deinit { sqlite3_close(db) }

    var userVersion: Int {
        get { (try? query("PRAGMA user_version").first?["user_version"]).flatMap { if case .int(let v) = $0 { Int(v) } else { nil } } ?? 0 }
        set { try? execute("PRAGMA user_version = \(newValue)") }
    }

    func execute(_ sql: String, _ bindings: [Value] = []) throws {
        let stmt = try prepare(sql, bindings)
        defer { sqlite3_finalize(stmt) }
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW { rc = sqlite3_step(stmt) }
        guard rc == SQLITE_DONE else { throw error() }
    }

    func query(_ sql: String, _ bindings: [Value] = []) throws -> [Row] {
        let stmt = try prepare(sql, bindings)
        defer { sqlite3_finalize(stmt) }
        var rows: [Row] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw error() }
            var row: Row = [:]
            for i in 0..<sqlite3_column_count(stmt) {
                let name = String(cString: sqlite3_column_name(stmt, i))
                switch sqlite3_column_type(stmt, i) {
                case SQLITE_INTEGER: row[name] = .int(sqlite3_column_int64(stmt, i))
                case SQLITE_FLOAT: row[name] = .real(sqlite3_column_double(stmt, i))
                case SQLITE_TEXT: row[name] = .text(String(cString: sqlite3_column_text(stmt, i)))
                default: row[name] = .null
                }
            }
            rows.append(row)
        }
        return rows
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func prepare(_ sql: String, _ bindings: [Value]) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw error() }
        for (i, value) in bindings.enumerated() {
            let index = Int32(i + 1)
            switch value {
            case .null: sqlite3_bind_null(stmt, index)
            case .int(let v): sqlite3_bind_int64(stmt, index, v)
            case .real(let v): sqlite3_bind_double(stmt, index, v)
            case .text(let v): sqlite3_bind_text(stmt, index, v, -1, Self.transient)
            }
        }
        return stmt
    }

    private func error() -> SQLiteError {
        SQLiteError(message: db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error")
    }
}

extension SQLiteDatabase.Value {
    init(_ s: String?) { self = s.map { .text($0) } ?? .null }
    init(_ b: Bool) { self = .int(b ? 1 : 0) }
    init(_ d: Date?) { self = d.map { .real($0.timeIntervalSince1970) } ?? .null }
    init(_ i: Int?) { self = i.map { .int(Int64($0)) } ?? .null }

    var string: String? { if case .text(let s) = self { s } else { nil } }
    var bool: Bool { if case .int(let i) = self { i != 0 } else { false } }
    var int: Int? { if case .int(let i) = self { Int(i) } else { nil } }
    var date: Date? {
        switch self {
        case .real(let d): Date(timeIntervalSince1970: d)
        case .int(let i): Date(timeIntervalSince1970: TimeInterval(i))
        default: nil
        }
    }
}
