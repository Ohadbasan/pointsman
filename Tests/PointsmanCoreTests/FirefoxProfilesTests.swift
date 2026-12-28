import Foundation
import SQLite3
import Testing
@testable import PointsmanCore

/// A profiles.ini as Firefox 138+ writes it: one entry stands for the profile group, one legacy profile.
private let groupIni = """
[General]
StartWithLastProfile=1
Version=2

[Profile1]
Name=old
IsRelative=0
Path=/Volumes/Data/old-profile

[Profile0]
Name=default-release
IsRelative=1
Path=Profiles/aaaa.Profile 1
StoreID=0a1b2c3d

[Install2656FF1E876E9973]
Default=Profiles/aaaa.Profile 1
"""

private let groupRows = [
    FirefoxStoreRow(name: "Original profile", path: "Profiles/bbbb.default-release", themeBg: "rgb(28,27,34)"),
    FirefoxStoreRow(name: "Work", path: "Profiles/aaaa.Profile 1", themeBg: "#0060df"),
]

@Suite struct FirefoxProfiles {
    @Test func legacyProfilesUseTheirDirectory() {
        let ini = "[General]\nStartWithLastProfile=1\n[Profile0]\nName=default-release\nPath=Profiles/x.default\n[Install1]\nDefault=x\n[Profile1]\nName=work\n"
        let p = ProfileParser.firefox(profilesIni: ini)
        #expect(p.map(\.id) == ["Profiles/x.default", "work"])  // no Path: the name, which still opens with -P
        #expect(p.map(\.displayName) == ["default-release", "work"])
    }

    @Test func profileGroupListsTheStoreProfiles() {
        let p = ProfileParser.firefox(profilesIni: groupIni, stores: ["0a1b2c3d": groupRows])
        #expect(p.map(\.id) == ["/Volumes/Data/old-profile", "Profiles/bbbb.default-release", "Profiles/aaaa.Profile 1"])
        #expect(p.map(\.displayName) == ["old", "Original profile", "Work"])
        #expect(p.map(\.colorARGB) == [nil, 0xff1c1b22, 0xff0060df])
    }

    @Test func unreadableStoreFallsBackToTheIniEntry() {
        let p = ProfileParser.firefox(profilesIni: groupIni, stores: [:])
        #expect(p.map(\.id) == ["/Volumes/Data/old-profile", "Profiles/aaaa.Profile 1"])
        #expect(p.map(\.displayName) == ["old", "default-release"])
    }

    @Test func namesResolveToDirectories() {
        let ids = ProfileParser.firefoxIDsByName(profilesIni: groupIni, stores: ["0a1b2c3d": groupRows])
        #expect(ids["Work"] == "Profiles/aaaa.Profile 1")
        #expect(ids["default-release"] == "Profiles/aaaa.Profile 1")  // the ini's name for the group's directory
        #expect(ids["Original profile"] == "Profiles/bbbb.default-release")
        #expect(ids["old"] == "/Volumes/Data/old-profile")
        let dup = ProfileParser.firefoxIDsByName(profilesIni: groupIni, stores: ["0a1b2c3d": groupRows + [FirefoxStoreRow(name: "Work", path: "Profiles/cccc")]])
        #expect(dup["Work"] == nil)
    }

    @Test func cssColors() {
        #expect(ProfileParser.cssColorARGB("#000000") == 0xff000000)
        #expect(ProfileParser.cssColorARGB("#fA0") == 0xffffaa00)
        #expect(ProfileParser.cssColorARGB("rgba(255, 255, 255, 0.8)") == 0xffffffff)
        #expect(ProfileParser.cssColorARGB("currentColor") == nil)
    }

    @Test func launchArguments() {
        let u = URL(string: "https://a.com")!, home = URL(fileURLWithPath: "/Users/me/Library/Application Support")
        func args(_ bundleID: String, _ profile: String) -> [String]? {
            LaunchArguments.forDestination(.browserProfile(bundleID: bundleID, profile: profile), url: u, appSupport: home)
        }
        #expect(args("org.mozilla.firefox", "Profiles/aaaa.Profile 1")
                == ["--profile", "/Users/me/Library/Application Support/Firefox/Profiles/aaaa.Profile 1", "-new-tab", "https://a.com"])
        #expect(args("app.zen-browser.zen", "Profiles/z.Default")
                == ["--profile", "/Users/me/Library/Application Support/zen/Profiles/z.Default", "-new-tab", "https://a.com"])
        #expect(args("org.mozilla.firefox", "/Volumes/Data/old-profile") == ["--profile", "/Volumes/Data/old-profile", "-new-tab", "https://a.com"])
        #expect(args("org.mozilla.firefox", "work") == ["-P", "work", "-new-tab", "https://a.com"])
    }

    @Test func configMigratesProfileNamesToDirectories() {
        let ff = "org.mozilla.firefox"
        var c = Config(primary: .browserProfile(bundleID: ff, profile: "Work"), alternative: .browserProfile(bundleID: ff, profile: "gone"))
        c.rules = [Rule(name: "r", hosts: ["a.com"], destination: .browserProfile(bundleID: ff, profile: "default-release")),
                   Rule(name: "chrome", hosts: ["b.com"], destination: .browserProfile(bundleID: "com.google.Chrome", profile: "Work"))]
        c.shownBrowsers = [ShownBrowser(destination: .browserProfile(bundleID: ff, profile: "Work")),
                           ShownBrowser(destination: .browserProfile(bundleID: ff, profile: "Profiles/aaaa.Profile 1"))]
        #expect(c.bundleIDsWithFirefoxProfileNames == [ff])

        let names = ProfileParser.firefoxIDsByName(profilesIni: groupIni, stores: ["0a1b2c3d": groupRows])
        let m = c.resolvingFirefoxProfileNames { $0 == ff ? names[$1] : nil }
        #expect(m.primary == .browserProfile(bundleID: ff, profile: "Profiles/aaaa.Profile 1"))
        #expect(m.alternative == .browserProfile(bundleID: ff, profile: "gone"))  // unknown: left for -P
        #expect(m.rules.map(\.destination) == [.browserProfile(bundleID: ff, profile: "Profiles/aaaa.Profile 1"),
                                               .browserProfile(bundleID: "com.google.Chrome", profile: "Work")])
        #expect(m.shownBrowsers.map(\.destination) == [.browserProfile(bundleID: ff, profile: "Profiles/aaaa.Profile 1")])
        #expect(m.bundleIDsWithFirefoxProfileNames == [ff])  // "gone" remains
    }
}

@Suite struct FirefoxStore {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pm-store-\(UUID().uuidString)")

    /// A store with Firefox's schema, in WAL mode like Firefox keeps it.
    func makeStore(_ rows: [(String, String)], keepOpen: Bool = false) throws -> (URL, OpaquePointer?) {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = FirefoxProfileStore.url(firefoxFolder: dir, storeID: "0a1b2c3d")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        var sql = """
        PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;
        CREATE TABLE Profiles (id INTEGER NOT NULL, path TEXT NOT NULL UNIQUE, name TEXT NOT NULL, avatar TEXT NOT NULL,
          themeId TEXT NOT NULL, themeFg TEXT NOT NULL, themeBg TEXT NOT NULL, PRIMARY KEY(id));
        """
        for (i, r) in rows.enumerated() {
            sql += "INSERT INTO Profiles VALUES (\(i + 1), '\(r.1)', '\(r.0)', 'book', 'default-theme@mozilla.org', '#fff', '#000000');"
        }
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        if !keepOpen { sqlite3_close(db); db = nil }
        return (url, db)
    }

    @Test func readsAStoreFirefoxHasOpen() throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let (url, db) = try makeStore([("Work", "Profiles/a.work"), ("Home", "Profiles/b.home")], keepOpen: true)
        defer { sqlite3_close(db) }
        #expect(FileManager.default.fileExists(atPath: url.path + "-wal"))  // rows are only in the WAL so far
        let rows = try FirefoxProfileStore.rows(at: url)
        #expect(rows == [FirefoxStoreRow(name: "Work", path: "Profiles/a.work", themeBg: "#000000"),
                         FirefoxStoreRow(name: "Home", path: "Profiles/b.home", themeBg: "#000000")])
    }

    @Test func readsAClosedStoreWithoutWAL() throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let (url, _) = try makeStore([("Work", "Profiles/a.work")])
        // Closed and checkpointed; macOS's SQLite leaves empty -wal/-shm files behind, a copied or restored store has none.
        for ext in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + ext) }
        #expect(try FirefoxProfileStore.rows(at: url).map(\.name) == ["Work"])
        #expect(!FileManager.default.fileExists(atPath: url.path + "-wal"))  // reading never creates files
    }

    @Test func missingStoreThrows() {
        #expect(throws: FirefoxProfileStore.ReadError.self) { try FirefoxProfileStore.rows(at: dir.appendingPathComponent("nope.sqlite")) }
    }
}
