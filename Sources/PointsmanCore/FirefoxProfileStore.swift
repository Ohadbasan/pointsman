import Foundation
import SQLite3

/// One row of the `Profiles` table in a Firefox profile group store.
public struct FirefoxStoreRow: Equatable, Sendable {
    public var name: String
    /// Profile directory, relative to the Firefox data folder (or absolute).
    public var path: String
    /// CSS colour of the profile's theme, e.g. "rgb(28,27,34)" or "#000000".
    public var themeBg: String?
    public init(name: String, path: String, themeBg: String? = nil) { self.name = name; self.path = path; self.themeBg = themeBg }
}

/// Reads Firefox 138+ profile group stores: `<Firefox folder>/Profile Groups/<StoreID>.sqlite`.
/// profiles.ini lists only one entry per group (with its `StoreID`); the group's profiles are only here.
public enum FirefoxProfileStore {
    public struct ReadError: Error, CustomStringConvertible {
        /// SQLite result code.
        public var code: Int32
        public var description: String
    }

    /// The store a profiles.ini `StoreID` points to. Pick stores this way, never by listing the folder:
    /// stale stores from earlier groups stay behind.
    public static func url(firefoxFolder: URL, storeID: String) -> URL {
        firefoxFolder.appendingPathComponent("Profile Groups").appendingPathComponent("\(storeID).sqlite")
    }

    /// Never writes. Firefox keeps the store open in WAL mode; a read-only connection still sees its
    /// uncheckpointed changes. SQLite can't open a WAL database read-only without its -wal and -shm files,
    /// so a store without a -wal file (nothing uncheckpointed) is read as immutable instead.
    public static func rows(at url: URL) throws -> [FirefoxStoreRow] {
        let uri = url.absoluteString  // file:///…, percent-encoded
        do {
            return try rows(uri: uri + "?mode=ro")
        } catch let e as ReadError where e.code == SQLITE_CANTOPEN && FileManager.default.fileExists(atPath: url.path)
                                        && !FileManager.default.fileExists(atPath: url.path + "-wal") {
            return try rows(uri: uri + "?immutable=1")
        }
    }

    private static func rows(uri: String) throws -> [FirefoxStoreRow] {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        func fail(_ what: String, _ rc: Int32) -> ReadError {
            let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? String(cString: sqlite3_errstr(rc))
            return ReadError(code: rc & 0xff, description: "\(what) \(uri): \(msg)")
        }
        var rc = sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        guard rc == SQLITE_OK else { throw fail("open", rc) }
        sqlite3_busy_timeout(db, 200)

        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        // themeBg is newer than the table; fall back if this Firefox doesn't have it.
        var hasTheme = true
        rc = sqlite3_prepare_v2(db, "SELECT name, path, themeBg FROM Profiles ORDER BY id", -1, &stmt, nil)
        if rc == SQLITE_ERROR {
            hasTheme = false
            rc = sqlite3_prepare_v2(db, "SELECT name, path FROM Profiles ORDER BY id", -1, &stmt, nil)
        }
        guard rc == SQLITE_OK else { throw fail("query", rc) }

        var out: [FirefoxStoreRow] = []
        while true {
            rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { return out }
            guard rc == SQLITE_ROW else { throw fail("read", rc) }
            guard let name = text(stmt, 0), let path = text(stmt, 1) else { continue }
            out.append(FirefoxStoreRow(name: name, path: path, themeBg: hasTheme ? text(stmt, 2) : nil))
        }
    }

    private static func text(_ stmt: OpaquePointer?, _ col: Int32) -> String? {
        sqlite3_column_text(stmt, col).map { String(cString: $0) }
    }
}
