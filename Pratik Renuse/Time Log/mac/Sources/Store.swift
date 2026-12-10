import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// One tracked stretch of time: one app, or one page of one website.
struct Session {
    var uid: String
    var appId: String
    var appName: String
    var browser: String?
    var domain: String?
    var url: String?
    var title: String?
    var start: Date
    var end: Date
    /// Seconds inside this stretch with no keyboard or mouse input for over a minute (reading, watching, away).
    var idle: Double

    var seconds: Double { max(0, end.timeIntervalSince(start)) }
}

/// Everything lives in one SQLite file on this Mac. Nothing is ever uploaded.
final class Store {
    static let shared = Store()
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "timelog.store")

    private init() {
        let fm = FileManager.default
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TimeLog", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        let path = dir.appendingPathComponent("timelog.sqlite").path
        if sqlite3_open(path, &db) != SQLITE_OK { db = nil }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        exec("PRAGMA journal_mode = WAL")
        exec("PRAGMA secure_delete = ON")
        exec("""
        CREATE TABLE IF NOT EXISTS sessions (
          uid TEXT PRIMARY KEY, app_id TEXT, app_name TEXT, browser TEXT, domain TEXT, url TEXT, title TEXT,
          start REAL NOT NULL, end REAL NOT NULL, idle REAL NOT NULL DEFAULT 0)
        """)
        exec("CREATE INDEX IF NOT EXISTS sessions_start ON sessions(start)")
        exec("CREATE INDEX IF NOT EXISTS sessions_end ON sessions(end)")
        exec("CREATE TABLE IF NOT EXISTS events (at REAL NOT NULL, kind TEXT NOT NULL, target TEXT, value REAL)")
        exec("CREATE INDEX IF NOT EXISTS events_at ON events(at)")
    }

    private func exec(_ sql: String) {
        queue.sync { _ = sqlite3_exec(db, sql, nil, nil, nil) }
    }

    private func bind(_ st: OpaquePointer?, _ i: Int32, _ s: String?) {
        if let s { sqlite3_bind_text(st, i, s, -1, SQLITE_TRANSIENT) } else { sqlite3_bind_null(st, i) }
    }

    private func text(_ st: OpaquePointer?, _ i: Int32) -> String? {
        guard let c = sqlite3_column_text(st, i) else { return nil }
        return String(cString: c)
    }

    func save(_ s: Session) {
        queue.sync {
            var st: OpaquePointer?
            let sql = """
            INSERT INTO sessions (uid, app_id, app_name, browser, domain, url, title, start, end, idle)
            VALUES (?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(uid) DO UPDATE SET end=excluded.end, title=excluded.title, url=excluded.url, idle=excluded.idle
            """
            guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return }
            bind(st, 1, s.uid)
            bind(st, 2, s.appId)
            bind(st, 3, s.appName)
            bind(st, 4, s.browser)
            bind(st, 5, s.domain)
            bind(st, 6, s.url)
            bind(st, 7, s.title)
            sqlite3_bind_double(st, 8, s.start.timeIntervalSince1970)
            sqlite3_bind_double(st, 9, s.end.timeIntervalSince1970)
            sqlite3_bind_double(st, 10, s.idle)
            sqlite3_step(st)
            sqlite3_finalize(st)
        }
    }

    func addEvent(_ kind: String, _ target: String?, _ value: Double? = nil) {
        queue.sync {
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, "INSERT INTO events (at, kind, target, value) VALUES (?,?,?,?)", -1, &st, nil) == SQLITE_OK else { return }
            sqlite3_bind_double(st, 1, Date().timeIntervalSince1970)
            bind(st, 2, kind)
            bind(st, 3, target)
            if let value { sqlite3_bind_double(st, 4, value) } else { sqlite3_bind_null(st, 4) }
            sqlite3_step(st)
            sqlite3_finalize(st)
        }
    }

    /// Sessions that overlap the range [from, to).
    func sessions(from: Double, to: Double) -> [Session] {
        queue.sync { () -> [Session] in
            var out: [Session] = []
            var st: OpaquePointer?
            let sql = "SELECT uid, app_id, app_name, browser, domain, url, title, start, end, idle FROM sessions WHERE end > ? AND start < ? ORDER BY start"
            guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return out }
            sqlite3_bind_double(st, 1, from)
            sqlite3_bind_double(st, 2, to)
            while sqlite3_step(st) == SQLITE_ROW {
                out.append(Session(
                    uid: text(st, 0) ?? "", appId: text(st, 1) ?? "", appName: text(st, 2) ?? "",
                    browser: text(st, 3), domain: text(st, 4), url: text(st, 5), title: text(st, 6),
                    start: Date(timeIntervalSince1970: sqlite3_column_double(st, 7)),
                    end: Date(timeIntervalSince1970: sqlite3_column_double(st, 8)),
                    idle: sqlite3_column_double(st, 9)))
            }
            sqlite3_finalize(st)
            return out
        }
    }

    struct Event { let at: Double; let kind: String; let target: String?; let value: Double? }

    func events(from: Double, to: Double) -> [Event] {
        queue.sync { () -> [Event] in
            var out: [Event] = []
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT at, kind, target, value FROM events WHERE at >= ? AND at < ? ORDER BY at", -1, &st, nil) == SQLITE_OK else { return out }
            sqlite3_bind_double(st, 1, from)
            sqlite3_bind_double(st, 2, to)
            while sqlite3_step(st) == SQLITE_ROW {
                let v: Double? = sqlite3_column_type(st, 3) == SQLITE_NULL ? nil : sqlite3_column_double(st, 3)
                out.append(Event(at: sqlite3_column_double(st, 0), kind: text(st, 1) ?? "", target: text(st, 2), value: v))
            }
            sqlite3_finalize(st)
            return out
        }
    }

    func count(_ kind: String, since: Date) -> Int {
        queue.sync { () -> Int in
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM events WHERE kind = ? AND at >= ?", -1, &st, nil) == SQLITE_OK else { return 0 }
            sqlite3_bind_text(st, 1, kind, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(st, 2, since.timeIntervalSince1970)
            var n = 0
            if sqlite3_step(st) == SQLITE_ROW { n = Int(sqlite3_column_int(st, 0)) }
            sqlite3_finalize(st)
            return n
        }
    }

    /// Keeps one year of history.
    func prune(before: Date) {
        queue.sync {
            var st: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM sessions WHERE end < ?", -1, &st, nil) == SQLITE_OK {
                sqlite3_bind_double(st, 1, before.timeIntervalSince1970)
                sqlite3_step(st)
            }
            sqlite3_finalize(st)
            if sqlite3_prepare_v2(db, "DELETE FROM events WHERE at < ?", -1, &st, nil) == SQLITE_OK {
                sqlite3_bind_double(st, 1, before.timeIntervalSince1970)
                sqlite3_step(st)
            }
            sqlite3_finalize(st)
        }
    }

    /// The data the dashboard asks for, as a JSON object string.
    func json(from: Double, to: Double, current: Session?) -> String {
        var list = sessions(from: from, to: to)
        if let c = current, c.end.timeIntervalSince1970 > from, c.start.timeIntervalSince1970 < to {
            list.removeAll { $0.uid == c.uid }
            list.append(c)
        }
        func v(_ s: String?) -> Any { s ?? NSNull() }
        let rows: [[Any]] = list.map { s in
            [s.start.timeIntervalSince1970, s.end.timeIntervalSince1970, s.idle, s.appId, s.appName, v(s.browser), v(s.domain), v(s.url), v(s.title)]
        }
        let ev: [[Any]] = events(from: from, to: to).map { e in
            [e.at, e.kind, v(e.target), e.value.map { $0 as Any } ?? NSNull()]
        }
        let obj: [String: Any] = ["from": from, "to": to, "now": Date().timeIntervalSince1970, "sessions": rows, "events": ev]
        guard let data = try? JSONSerialization.data(withJSONObject: obj), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }
}
