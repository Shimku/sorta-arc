import Foundation
import SQLite3

enum SQLValue {
    case null, integer(Int64), real(Double), text(String), blob(Data)

    var string: String {
        switch self {
        case .text(let s): return s
        case .blob(let d): return String(decoding: d, as: UTF8.self)
        case .integer(let i): return String(i)
        case .real(let r): return String(r)
        case .null: return ""
        }
    }

    var data: Data {
        switch self {
        case .blob(let d): return d
        case .text(let s): return Data(s.utf8)
        default: return Data()
        }
    }

    var int: Int64 {
        switch self {
        case .integer(let i): return i
        case .real(let r): return Int64(r)
        case .text(let s): return Int64(s) ?? 0
        default: return 0
        }
    }
}

/// Opens a private copy of one of Arc's databases, so the original is never
/// touched and a running or crashed Arc can't lock us out.
final class DatabaseCopy {
    private var db: OpaquePointer?
    private let dir: URL

    init(of source: URL) throws {
        let fm = FileManager.default
        dir = fm.temporaryDirectory.appendingPathComponent("sorta-arc-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let target = dir.appendingPathComponent("db")
        do {
            try fm.copyItem(at: source, to: target)
            for suffix in ["-journal", "-wal", "-shm"] where fm.fileExists(atPath: source.path + suffix) {
                try? fm.copyItem(atPath: source.path + suffix, toPath: target.path + suffix)
            }
        } catch {
            try? fm.removeItem(at: dir)
            throw ArcError.unreadable(source.lastPathComponent)
        }
        if sqlite3_open_v2(target.path, &db, SQLITE_OPEN_READWRITE, nil) != SQLITE_OK {
            sqlite3_close(db)
            db = nil
            try? fm.removeItem(at: dir)
            throw ArcError.unreadable(source.lastPathComponent)
        }
    }

    deinit {
        sqlite3_close(db)
        try? FileManager.default.removeItem(at: dir)
    }

    func hasTable(_ name: String) -> Bool {
        !rows("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = '\(name)'").isEmpty
    }

    func rows(_ sql: String) -> [[SQLValue]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        let columns = sqlite3_column_count(statement)
        var result: [[SQLValue]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            var row: [SQLValue] = []
            for i in 0..<columns {
                switch sqlite3_column_type(statement, i) {
                case SQLITE_INTEGER:
                    row.append(.integer(sqlite3_column_int64(statement, i)))
                case SQLITE_FLOAT:
                    row.append(.real(sqlite3_column_double(statement, i)))
                case SQLITE_TEXT:
                    row.append(.text(sqlite3_column_text(statement, i).map { String(cString: $0) } ?? ""))
                case SQLITE_BLOB:
                    let count = Int(sqlite3_column_bytes(statement, i))
                    if count > 0, let bytes = sqlite3_column_blob(statement, i) {
                        row.append(.blob(Data(bytes: bytes, count: count)))
                    } else {
                        row.append(.blob(Data()))
                    }
                default:
                    row.append(.null)
                }
            }
            result.append(row)
        }
        return result
    }
}

// MARK: - History

struct HistoryEntry {
    let date: Date?
    let title: String
    let url: String
    let visits: Int64
}

enum History {
    static func database(_ profile: ArcProfile) -> URL? {
        let url = profile.url.appendingPathComponent("History")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func count(_ profile: ArcProfile) -> Int {
        guard let url = database(profile), let db = try? DatabaseCopy(of: url) else { return 0 }
        return Int(db.rows("SELECT COUNT(*) FROM urls").first?.first?.int ?? 0)
    }

    static func read(_ profile: ArcProfile) -> [HistoryEntry] {
        guard let url = database(profile), let db = try? DatabaseCopy(of: url) else { return [] }
        return db.rows("SELECT url, title, visit_count, last_visit_time FROM urls ORDER BY last_visit_time DESC").map { row in
            // Chromium time: microseconds since 1 January 1601.
            let micros = row[3].int
            let date = micros > 0 ? Date(timeIntervalSince1970: Double(micros) / 1_000_000 - 11_644_473_600) : nil
            return HistoryEntry(date: date, title: row[1].string, url: row[0].string, visits: row[2].int)
        }
    }
}
