import AppKit
import Combine
import UniformTypeIdentifiers
import PointsmanCore

/// The user's real home (browser data lives here even if the app is ever sandboxed).
let realHome = URL(fileURLWithPath: String(cString: getpwuid(getuid())!.pointee.pw_dir))
/// POINTSMAN_DATA_DIR (set via `open --env`) moves config, history and logs into one folder,
/// so a verification instance never touches the real user's data.
let dataDirOverride: URL? = ProcessInfo.processInfo.environment["POINTSMAN_DATA_DIR"].map { URL(fileURLWithPath: $0) }
let appSupportDir: URL = {
    let dir = dataDirOverride ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Pointsman")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}()

enum EventLog {
    static let url: URL = {
        let dir = dataDirOverride?.appendingPathComponent("logs")
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Pointsman")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("events.jsonl")
    }()

    /// Monotonic, system-wide nanoseconds; comparable across processes (used by the benchmark).
    static func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

    static func write(_ dict: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        append(data + Data("\n".utf8), to: url)
    }

    static func append(_ data: Data, to url: URL) {
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: url)
        }
    }
}

/// Single source of truth for settings. The JSON file stays hand-editable: external edits are picked up.
@MainActor final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()
    let url = appSupportDir.appendingPathComponent("config.json")
    @Published var config: Config {
        didSet { if config != oldValue { save() } }
    }
    private var mtime: Date = .distantPast
    private var watcher: FSEventStreamRef?

    private init() {
        config = Config(primary: .browser(bundleID: "com.apple.Safari"))
        reloadIfChanged(force: true)
    }

    /// Call before each routing decision so edits to config.json apply on the next click.
    func reloadIfChanged(force: Bool = false) {
        let m = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
        guard force || m != mtime else { return }
        mtime = m
        if let data = try? Data(contentsOf: url), let decoded = try? Config.decode(data) {
            let c = Installed.migratingFirefoxProfileNames(decoded)
            if c != config { config = c } else if c != decoded { save() }
        } else if !FileManager.default.fileExists(atPath: url.path) {
            config = Config(primary: .browser(bundleID: Installed.fallbackPrimary()))
            save()
        } else {
            EventLog.write(["event": "config-invalid", "path": url.path])
        }
    }

    /// Reloads when config.json changes on disk (hand edits, `pmconfig apply`) instead of polling it.
    /// Watches the folder, not the file: atomic saves replace the file, so a watch on the old inode would go quiet.
    /// FSEvents coalesces a burst of events (temp file, rename, attributes) into one callback `latency` after the
    /// first one. Our own saves are skipped by the mtime check in `reloadIfChanged`.
    func startWatching() {
        guard watcher == nil else { return }
        let callback: FSEventStreamCallback = { _, _, _, paths, _, _ in
            let changed = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            guard changed.contains(where: { ($0 as NSString).lastPathComponent == "config.json" }) else { return }
            MainActor.assumeIsolated { ConfigStore.shared.reloadIfChanged() }
        }
        let folder = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)
        guard let stream = FSEventStreamCreate(nil, callback, nil, [folder] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2, flags) else {
            EventLog.write(["event": "config-watch-failed", "path": folder])
            return
        }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        watcher = stream
    }

    private func save() {
        guard let data = try? config.encoded() else { return }
        try? data.write(to: url, options: .atomic)
        mtime = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? mtime
    }
}

enum Installed {
    static func defaultHTTPHandler() -> String? {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
            .flatMap { Bundle(url: $0)?.bundleIdentifier?.lowercased() }
    }

    static var isDefaultBrowser: Bool { defaultHTTPHandler() == Bundle.main.bundleIdentifier?.lowercased() }

    /// The browser that was default before us, if any; otherwise Safari.
    static func fallbackPrimary() -> String {
        let me = Bundle.main.bundleIdentifier?.lowercased()
        if let d = defaultHTTPHandler(), d != me, ProfileParser.knownBrowsers.contains(d),
           let real = browsers().first(where: { $0.lowercased() == d }) { return real }
        return browsers().first(where: { $0 == "com.apple.Safari" }) ?? browsers().first ?? "com.apple.Safari"
    }

    /// Installed apps from the known-browser list that can open https links.
    static func browsers() -> [String] {
        NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
            .compactMap { Bundle(url: $0)?.bundleIdentifier }
            .filter { ProfileParser.knownBrowsers.contains($0.lowercased()) }
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .sorted { appName($0).localizedCaseInsensitiveCompare(appName($1)) == .orderedAscending }
    }

    static func environment() -> Environment {
        let ids = AppRoutes.routes.map(\.bundleID) + [AppRoutes.meetBundleID]
        return Environment(installedBundleIDs: Set(ids.filter { appURL($0) != nil }))
    }

    static func appURL(_ bundleID: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    static func appName(_ bundleID: String) -> String {
        appURL(bundleID).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID
    }

    static func icon(_ bundleID: String) -> NSImage {
        if let u = appURL(bundleID) { return NSWorkspace.shared.icon(forFile: u.path) }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }

    static func isChromium(_ bundleID: String) -> Bool { ProfileParser.chromiumBundleIDs[bundleID.lowercased()] != nil }

    static func supportsPrivate(_ bundleID: String) -> Bool {
        isChromium(bundleID) || ProfileParser.firefoxBundleIDs.contains(bundleID.lowercased())
    }

    /// ~/Library/Application Support of the real user, where browsers keep their profiles.
    static let browserData = realHome.appendingPathComponent("Library/Application Support")

    static func profiles(_ bundleID: String) -> [BrowserProfile] {
        if let sub = ProfileParser.chromiumBundleIDs[bundleID.lowercased()] {
            let file = browserData.appendingPathComponent("\(sub)/Local State")
            guard let data = try? ProfileAccess.read(file) else { return [] }
            return ProfileParser.chromium(localState: data)
        }
        if let ff = firefoxData(bundleID) {
            return ProfileParser.firefox(profilesIni: ff.ini, stores: ff.stores)
        }
        return []
    }

    /// profiles.ini, plus the store of each profile group it lists (picked by its StoreID).
    static func firefoxData(_ bundleID: String) -> (ini: String, stores: [String: [FirefoxStoreRow]])? {
        guard let sub = ProfileParser.firefoxProfileDirs[bundleID.lowercased()] else { return nil }
        let folder = browserData.appendingPathComponent(sub)
        guard let data = try? ProfileAccess.read(folder.appendingPathComponent("profiles.ini")) else { return nil }
        let ini = String(decoding: data, as: UTF8.self)
        var stores: [String: [FirefoxStoreRow]] = [:]
        for storeID in Set(ProfileParser.firefoxIni(ini).compactMap(\.storeID)) {
            let store = FirefoxProfileStore.url(firefoxFolder: folder, storeID: storeID)
            do {
                stores[storeID] = try ProfileAccess.withAccess(to: store) { try FirefoxProfileStore.rows(at: store) }
            } catch {
                EventLog.write(["event": "firefox-store-unreadable", "path": store.path, "error": "\(error)"])
            }
        }
        return (ini, stores)
    }

    /// Profile name -> directory, for destinations saved before Firefox profile ids were directories.
    static func firefoxIDsByName(_ bundleID: String) -> [String: String] {
        guard let ff = firefoxData(bundleID) else { return [:] }
        return ProfileParser.firefoxIDsByName(profilesIni: ff.ini, stores: ff.stores)
    }

    static func resolvingFirefoxProfileName(_ d: Destination) -> Destination {
        d.resolvingFirefoxProfileName { firefoxIDsByName($0)[$1] }
    }

    /// Rewrites Firefox profile names in a config to directories. Reads profiles only if the config has names.
    static func migratingFirefoxProfileNames(_ c: Config) -> Config {
        let ids = c.bundleIDsWithFirefoxProfileNames
        guard !ids.isEmpty else { return c }
        let tables = Dictionary(uniqueKeysWithValues: ids.map { ($0, firefoxIDsByName($0)) })
        let out = c.resolvingFirefoxProfileNames { tables[$0]?[$1] }
        if out != c { EventLog.write(["event": "config-migrated", "change": "firefox-profile-names-to-directories"]) }
        return out
    }
}

/// Everything that can appear in the picker, the menu and destination pop-ups.
struct Choice: Identifiable, Hashable {
    let destination: Destination
    let title: String
    let subtitle: String?
    let color: NSColor?
    var key: String?
    var id: String { destination.description }
    var bundleID: String? { destination.bundleID }
    static func == (a: Choice, b: Choice) -> Bool { a.id == b.id && a.key == b.key }
    func hash(into h: inout Hasher) { h.combine(id) }
    var isPrivate: Bool { if case .privateWindow = destination { return true }; return false }
    var isProfile: Bool { if case .browserProfile = destination { return true }; return false }
}

@MainActor enum Catalog {
    private static var profileCache: [String: (Date, [BrowserProfile])] = [:]

    static func cachedProfiles(_ id: String) -> [BrowserProfile] {
        if let (t, p) = profileCache[id], Date().timeIntervalSince(t) < 30 { return p }
        let p = Installed.profiles(id)
        profileCache[id] = (Date(), p)
        return p
    }

    static func invalidate() { profileCache = [:] }

    /// Every destination this Mac offers: each browser, each of its profiles, its private window.
    static func available() -> [Choice] {
        var out: [Choice] = []
        for id in Installed.browsers() {
            let name = Installed.appName(id)
            let profiles = cachedProfiles(id)
            if profiles.count > 1 {
                for p in profiles {
                    out.append(Choice(destination: .browserProfile(bundleID: id, profile: p.id), title: p.displayName,
                                      subtitle: name, color: p.colorARGB.map(nsColor)))
                }
            } else {
                out.append(Choice(destination: .browser(bundleID: id), title: name, subtitle: nil, color: nil))
            }
            if Installed.supportsPrivate(id) {
                out.append(Choice(destination: .privateWindow(bundleID: id), title: "Private", subtitle: name,
                                  color: NSColor(white: 0.2, alpha: 1)))
            }
        }
        return out
    }

    /// Default order: the primary browser's entries first, then the rest alphabetically.
    static func defaultOrdered(config: Config) -> [Choice] {
        let primary = (config.primary.bundleID ?? Installed.fallbackPrimary()).lowercased()
        let all = available()
        return all.filter { $0.bundleID?.lowercased() == primary } + all.filter { $0.bundleID?.lowercased() != primary }
    }

    /// What the picker and the menu show, in order, honoring Settings › Browsers.
    static func shown(config: Config) -> [Choice] {
        let all = defaultOrdered(config: config)
        if config.shownBrowsers.isEmpty {
            return all.filter { !$0.isPrivate }
        }
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return config.shownBrowsers.filter(\.enabled).compactMap { s in
            guard var c = byID[s.destination.description] else { return nil }
            c.key = s.key
            return c
        }
    }

    /// The editable list for Settings › Browsers: saved order first, then anything newly installed.
    static func editableList(config: Config) -> [ShownBrowser] {
        let all = defaultOrdered(config: config)
        if config.shownBrowsers.isEmpty {
            return all.map { ShownBrowser(destination: $0.destination, enabled: !$0.isPrivate) }
        }
        var list = config.shownBrowsers.filter { s in all.contains { $0.id == s.id } }
        for c in all where !list.contains(where: { $0.id == c.id }) {
            list.append(ShownBrowser(destination: c.destination, enabled: false))
        }
        return list
    }

    static func choice(for d: Destination) -> Choice {
        if let c = available().first(where: { $0.destination == d }) { return c }
        switch d {
        case .prompt: return Choice(destination: d, title: "Ask Every Time", subtitle: nil, color: nil)
        case .copy: return Choice(destination: d, title: "Copy Link", subtitle: nil, color: nil)
        case .shortcut(let n): return Choice(destination: d, title: n, subtitle: "Shortcut", color: nil)
        case .app(let id): return Choice(destination: d, title: Installed.appName(id), subtitle: "App", color: nil)
        case .browserProfile(let id, let p): return Choice(destination: d, title: p, subtitle: Installed.appName(id), color: nil)
        case .browser(let id): return Choice(destination: d, title: Installed.appName(id), subtitle: nil, color: nil)
        case .privateWindow(let id): return Choice(destination: d, title: "Private", subtitle: Installed.appName(id), color: nil)
        }
    }

    /// "Chrome — work", "Firefox Private", "Ask Every Time"...
    static func label(for d: Destination) -> String {
        let c = choice(for: d)
        if let s = c.subtitle, c.isProfile || c.isPrivate { return "\(s) — \(c.title)" }
        if let s = c.subtitle { return "\(c.title) (\(s))" }
        return c.title
    }

    static func icon(for d: Destination) -> NSImage {
        switch d {
        case .prompt: return NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)!
        case .copy: return NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)!
        case .shortcut: return NSImage(systemSymbolName: "square.2.layers.3d", accessibilityDescription: nil)!
        default: return Installed.icon(d.bundleID ?? "")
        }
    }

    static func nsColor(_ argb: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((argb >> 16) & 0xff) / 255, green: CGFloat((argb >> 8) & 0xff) / 255,
                blue: CGFloat(argb & 0xff) / 255, alpha: 1)
    }
}

/// Each browser's data folder (e.g. ~/Library/Application Support/Google/Chrome) carries a
/// `com.apple.macl` protection: only apps the user picked *that folder* for in an open panel may
/// read inside it. Picking a parent folder does not count. So we ask once per browser folder,
/// opening the panel inside it, and keep a bookmark to each. (docs/EXPERIMENTS.md §7)
enum ProfileAccess {
    static let key = "profileFolderBookmarks"  // [folder path: bookmark]

    static func read(_ file: URL) throws -> Data {
        try withAccess(to: file) { try Data(contentsOf: file) }
    }

    /// Runs `body`; if that fails, runs it again inside the grant for the browser folder holding `file`.
    static func withAccess<T>(to file: URL, _ body: () throws -> T) throws -> T {
        do { return try body() } catch {
            guard let folder = bookmarks().first(where: { file.path.hasPrefix($0.path + "/") }) else { throw error }
            let ok = folder.startAccessingSecurityScopedResource()
            defer { if ok { folder.stopAccessingSecurityScopedResource() } }
            return try body()
        }
    }

    /// Writes a file inside a browser folder, creating its parent, falling back to the folder grant.
    static func write(_ data: Data, to file: URL) throws {
        let dir = file.deletingLastPathComponent()
        func attempt() throws {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        }
        do { try attempt() } catch {
            guard let folder = bookmarks().first(where: { file.path.hasPrefix($0.path + "/") }) else { throw error }
            let ok = folder.startAccessingSecurityScopedResource()
            defer { if ok { folder.stopAccessingSecurityScopedResource() } }
            try attempt()
        }
    }

    /// Browser data folders that exist on this Mac and hold profiles.
    static func folders() -> [(name: String, url: URL)] {
        let base = realHome.appendingPathComponent("Library/Application Support")
        var seen = Set<String>()
        var out: [(String, URL)] = []
        for id in Installed.browsers() {
            let sub = ProfileParser.chromiumBundleIDs[id.lowercased()] ?? ProfileParser.firefoxProfileDirs[id.lowercased()]
            guard let sub, !seen.contains(sub) else { continue }
            let url = base.appendingPathComponent(sub)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            seen.insert(sub)
            out.append((Installed.appName(id), url))
        }
        return out
    }

    /// Folders whose profile file we cannot read yet.
    static func missing() -> [(name: String, url: URL)] {
        folders().filter { f in
            let probe = ["Local State", "profiles.ini"].map { f.url.appendingPathComponent($0) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
            guard let probe else { return false }
            return (try? read(probe)) == nil
        }
    }

    static func bookmarks() -> [URL] {
        let dict = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        return dict.values.compactMap { data in
            var stale = false
            return try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
        }
    }

    @MainActor static func requestGrant() {
        var dict = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        for (name, folder) in missing() {
            let panel = NSOpenPanel()
            panel.message = "To show your \(name) profiles, click Grant Access. Pointsman only reads profile names."
            panel.prompt = "Grant Access"
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            // Open *inside* the browser folder: with nothing selected, Grant Access returns this folder.
            panel.directoryURL = folder
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let url = panel.url else { continue }
            do {
                dict[url.path] = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
                EventLog.write(["event": "profile-access-granted", "path": url.path])
            } catch {
                EventLog.write(["event": "profile-access-bookmark-failed", "path": url.path, "error": "\(error)"])
            }
        }
        UserDefaults.standard.set(dict, forKey: key)
        Catalog.invalidate()
        // Profile names in the config can be migrated to directories now that the profiles are readable.
        ConfigStore.shared.reloadIfChanged(force: true)
    }
}

struct OpenOptions {
    var background = false
    var newWindow = false
}

/// Opens a URL in a destination.
final class Launcher {
    func open(_ urls: [URL], in destination: Destination, options: OpenOptions = OpenOptions(), done: @escaping (String?) -> Void) {
        guard let first = urls.first else { done("no URL"); return }
        switch destination {
        case .prompt:
            done("prompt is not a launch target")
        case .copy:
            DispatchQueue.main.async {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(urls.map(\.absoluteString).joined(separator: "\n"), forType: .string)
                done(nil)
            }
        case .shortcut(let name):
            // `shortcuts run` reads input from a file; hand it the link(s) as text.
            let input = FileManager.default.temporaryDirectory.appendingPathComponent("pointsman-\(UUID().uuidString).txt")
            try? urls.map(\.absoluteString).joined(separator: "\n").write(to: input, atomically: true, encoding: .utf8)
            run("/usr/bin/shortcuts", ["run", name, "--input-path", input.path]) { err in
                try? FileManager.default.removeItem(at: input); done(err)
            }
        case .browser(let id), .app(let id), .browserProfile(let id, _), .privateWindow(let id):
            guard let appURL = Installed.appURL(id) else { done("app not installed: \(id)"); return }
            let target = Installed.resolvingFirefoxProfileName(destination)
            var args: [String]?
            switch target {
            case .browserProfile, .privateWindow:
                args = LaunchArguments.forDestination(target, url: first, appSupport: Installed.browserData).map { Array($0.dropLast()) }
            default: break
            }
            if options.newWindow, Installed.isChromium(id) { args = (args ?? []) + ["--new-window"] }
            if var args {
                // `open -na App --args ...`: a new instance hands its args to the running browser and exits.
                // Measured: 28 ms vs 103 ms for NSWorkspace.openApplication with arguments (docs/EXPERIMENTS.md §3).
                args += urls.map(\.absoluteString)
                run("/usr/bin/open", (options.background ? ["-g"] : []) + ["-na", appURL.path, "--args"] + args, done: done)
                return
            }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = !options.background
            NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: cfg) { _, err in done(err?.localizedDescription) }
        }
    }

    /// Launch a browser (Option-click in the menu) without opening a link.
    func launch(_ destination: Destination) {
        guard let id = destination.bundleID, let appURL = Installed.appURL(id) else { return }
        switch Installed.resolvingFirefoxProfileName(destination) {
        case .browserProfile(_, let p):
            guard let args = LaunchArguments.selectProfile(bundleID: id, profile: p, appSupport: Installed.browserData) else { return }
            run("/usr/bin/open", ["-na", appURL.path, "--args"] + args) { _ in }
        case .privateWindow:
            run("/usr/bin/open", ["-na", appURL.path, "--args"] + (Installed.isChromium(id) ? ["--incognito"] : ["-private-window"])) { _ in }
        default:
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
        }
    }

    private func run(_ exe: String, _ args: [String], done: @escaping (String?) -> Void) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let err = Pipe()
        p.standardError = err
        p.terminationHandler = { proc in
            let msg = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            done(proc.terminationStatus == 0 ? nil : "\(exe) exited \(proc.terminationStatus): \(msg)")
        }
        do { try p.run() } catch { done(error.localizedDescription) }
    }
}

/// Short-URL expansion (opt-in): one HEAD request, 1.5 s budget, only for known shortener hosts.
enum ShortURLExpander {
    static func expand(_ url: URL, completion: @escaping @Sendable (URL) -> Void) {
        guard let host = url.host?.lowercased(), RedirectUnwrapper.networkShorteners.contains(host) else { completion(url); return }
        var req = URLRequest(url: url, timeoutInterval: 1.5)
        req.httpMethod = "HEAD"
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        session.dataTask(with: req) { _, resp, _ in
            let loc = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location").flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
            completion(loc ?? url)
        }.resume()
    }

    final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse,
                        newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
}
