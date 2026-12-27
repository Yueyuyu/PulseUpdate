import CryptoKit
import Foundation
import SQLite3

package func digest(_ string: String) -> String {
    SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
}

package struct Home: Sendable {
    package var root: URL
    package init(_ folder: URL? = nil) {
        root =
            folder
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PulseUpdate")
    }
    package func prepare() throws {
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    package func file(_ name: String) -> URL { root.appendingPathComponent(name) }
    package func lock(_ name: String, wait: Bool = false) throws -> Lease {
        try prepare()
        return try Lease(file(name + ".lock"), wait: wait)
    }
    package func settings() throws -> Settings {
        let file = file("settings.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return Settings() }
        return try Settings.decode(Data(contentsOf: file))
    }
    @discardableResult package func edit(_ change: (inout Settings) -> Void) throws -> Settings {
        let lease = try lock("config", wait: true)
        defer { lease.unlock() }
        var value = try settings()
        change(&value)
        let data = try JSONEncoder().encode(value)
        _ = try Settings.decode(data)
        try data.write(to: file("settings.json"), options: .atomic)
        return value
    }
    package func customRecipes() -> [String: Recipe] {
        let path = file("recipes.json")
        guard let data = try? Data(contentsOf: path), data.count <= 500_000,
            let decoded = try? JSONDecoder().decode([String: Recipe].self, from: data)
        else { return [:] }
        return decoded
    }
    package func saveCustomRecipe(_ bundle: String, _ recipe: Recipe?) throws {
        let lease = try lock("config", wait: true)
        defer { lease.unlock() }
        var current = customRecipes()
        if let recipe {
            current[bundle] = recipe
        } else {
            current.removeValue(forKey: bundle)
        }
        try Rules.valid(current)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try enc.encode(current)
        guard data.count <= 500_000 else { throw Problem("Rules too large") }
        try data.write(to: file("recipes.json"), options: .atomic)
    }
    package func export() throws -> Data {
        var s = try settings()
        s.webhook = false
        s.ai = false
        s.notifications = false
        s.automatic = false
        s.shortcut = false
        s.proxyHost = ""
        s.proxy = "system"
        s.rulesURL = ""
        s.ruleKey = ""
        s.sync = false
        let prefix = FileManager.default.homeDirectoryForCurrentUser.path + "/"
        s.policies = Dictionary(
            s.policies.map { key, value in
                let path = key.hasPrefix(prefix) ? "~/" + key.dropFirst(prefix.count) : key
                return (String(path), value)
            }, uniquingKeysWith: { first, _ in first })
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(s)
    }
    package func restore(_ data: Data) throws {
        var s = try Settings.decode(data)
        s.webhook = false
        s.ai = false
        s.notifications = false
        s.automatic = false
        s.shortcut = false
        s.proxyHost = ""
        s.proxy = "system"
        s.rulesURL = ""
        s.ruleKey = ""
        s.sync = false
        s.policies = Dictionary(
            s.policies.map { key, value in
                let path =
                    key.hasPrefix("~/")
                    ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                        String(key.dropFirst(2))
                    ).path : key
                var p = value
                p.early = false
                return (path, p)
            }, uniquingKeysWith: { a, _ in a })
        s.watches = s.watches.filter { Catalog.validWatch($0) }
        let lease = try lock("config", wait: true)
        defer { lease.unlock() }
        let url = file("settings.json")
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.copyItem(at: url, to: file("settings-backup-" + UUID().uuidString + ".json"))
        }
        try JSONEncoder().encode(s).write(to: url, options: .atomic)
    }
}
package final class Lease {
    private var fd: Int32
    init(_ url: URL, wait: Bool) throws {
        fd = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0, flock(fd, LOCK_EX | (wait ? 0 : LOCK_NB)) == 0 else {
            if fd >= 0 {
                close(fd)
                fd = -1
            }
            throw Problem("Busy or inaccessible")
        }
    }
    package func unlock() {
        if fd >= 0 {
            close(fd)
            fd = -1
        }
    }
    deinit { unlock() }
}

// One connection per operation. SQLite serializes writers across CLI and GUI.
package final class Store {
    private var db: OpaquePointer?
    package init(_ home: Home) throws {
        try home.prepare()
        guard sqlite3_open(home.file("radar.sqlite").path, &db) == SQLITE_OK else {
            throw Problem("Cannot open database")
        }
        sqlite3_busy_timeout(db, 5000)
        try run(
            "PRAGMA journal_mode=WAL; CREATE TABLE IF NOT EXISTS records(k TEXT PRIMARY KEY,v BLOB); CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY,v BLOB)"
        )
    }
    deinit { sqlite3_close(db) }
    private func run(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Problem("Storage error") }
    }
    private func query(_ sql: String, _ key: String = "", _ data: Data? = nil) throws -> [Data] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw Problem("Invalid query") }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        if !key.isEmpty { sqlite3_bind_text(stmt, 1, key, -1, transient) }
        if let data {
            _ = data.withUnsafeBytes { sqlite3_bind_blob(stmt, 2, $0.baseAddress, Int32($0.count), transient) }
        }
        var out = [Data]()
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW:
                if let p = sqlite3_column_blob(stmt, 0) {
                    out.append(Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, 0))))
                }
            case SQLITE_DONE: return out
            default: throw Problem("Cannot persist data")
            }
        }
    }
    package func transaction<T>(_ body: () throws -> T) throws -> T {
        try run("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try run("COMMIT")
            return result
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }
    package func get<T: Decodable>(_ key: String, _ type: T.Type) throws -> T? {
        try query("SELECT v FROM records WHERE k=?1", key).first.map { try JSONDecoder().decode(type, from: $0) }
    }
    package func put<T: Encodable>(_ key: String, _ value: T) throws {
        _ = try query("INSERT OR REPLACE INTO records VALUES(?1,?2)", key, JSONEncoder().encode(value))
    }
    package func event(_ app: App, _ kind: String, _ text: String) throws {
        let e = Event(app: app.id, name: app.name, kind: kind, message: text)
        _ = try query("INSERT INTO events(v) VALUES(?2)", "", JSONEncoder().encode(e))
        try run("DELETE FROM events WHERE id <= (SELECT MAX(id)-5000 FROM events)")
    }
    package func history() throws -> [Event] {
        try query("SELECT v FROM events ORDER BY id DESC LIMIT 500").map {
            try JSONDecoder().decode(Event.self, from: $0)
        }
    }
    package func clearCache() throws { try run("DELETE FROM records WHERE k LIKE 'http:%'") }
    package func observe(_ a: App) throws {
        let key = "seen:" + a.id
        if let old = try get(key, App.self) {
            if old.bundle != a.bundle || old.team != a.team { try event(a, "identity", a.bundle) }
            if old.version != a.version || old.build != a.build {
                try event(a, "observed", "\(old.version) (\(old.build)) → \(a.version) (\(a.build))")
            }
            if old.component != a.component { try event(a, "component", "\(old.component) → \(a.component)") }
        } else {
            try event(a, "first", a.version)
        }
        try put(key, a)
    }
}
