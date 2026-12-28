import Foundation

public struct BrowserProfile: Equatable, Sendable {
    /// What the browser's command line expects. Chromium: directory name ("Profile 8").
    /// Firefox: profile directory as Firefox records it ("Profiles/abcd1234.work", relative to its data folder).
    public var id: String
    /// What the user sees.
    public var displayName: String
    /// Profile theme colour (ARGB), used for the avatar badge.
    public var colorARGB: UInt32?
    /// Account e-mail, if the profile is signed in.
    public var email: String?
    public init(id: String, displayName: String, colorARGB: UInt32? = nil, email: String? = nil) {
        self.id = id; self.displayName = displayName; self.colorARGB = colorARGB; self.email = email
    }
}

/// Parses browser profile stores. Takes file contents, not paths, so it stays testable.
public enum ProfileParser {
    /// Chromium "Local State" JSON: profile.info_cache.<dir>.name
    public static func chromium(localState: Data) -> [BrowserProfile] {
        guard let root = try? JSONSerialization.jsonObject(with: localState) as? [String: Any],
              let cache = (root["profile"] as? [String: Any])?["info_cache"] as? [String: Any] else { return [] }
        let order = ((root["profile"] as? [String: Any])?["profiles_order"] as? [String]) ?? cache.keys.sorted()
        return order.compactMap { dir in
            guard let info = cache[dir] as? [String: Any] else { return nil }
            let color = (info["profile_highlight_color"] as? NSNumber ?? info["default_avatar_fill_color"] as? NSNumber)
                .map { UInt32(truncatingIfNeeded: $0.int64Value) }
            let email = (info["user_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return BrowserProfile(id: dir, displayName: (info["name"] as? String) ?? dir, colorARGB: color, email: email)
        }
    }

    /// One `[ProfileN]` section of Firefox's profiles.ini.
    public struct FirefoxIniEntry: Equatable, Sendable {
        public var name: String
        /// As written: relative to the profiles.ini folder, or absolute when `IsRelative=0`.
        public var path: String?
        /// Set when the entry stands for a profile group (Firefox 138+ profiles); the group's
        /// profiles live in `Profile Groups/<storeID>.sqlite`.
        public var storeID: String?
    }

    public static func firefoxIni(_ profilesIni: String) -> [FirefoxIniEntry] {
        var out: [FirefoxIniEntry] = []
        var current: [String: String]?
        func flush() {
            if let c = current, let name = c["Name"] { out.append(FirefoxIniEntry(name: name, path: c["Path"], storeID: c["StoreID"])) }
            current = nil
        }
        for line in profilesIni.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") { flush(); if line.hasPrefix("[Profile") { current = [:] }; continue }
            guard current != nil, let eq = line.firstIndex(of: "=") else { continue }
            current?[String(line[..<eq])] = String(line[line.index(after: eq)...])
        }
        flush()
        return out
    }

    /// Firefox profiles: legacy profiles.ini entries plus, for each profile group, the profiles in its store
    /// (`stores` maps StoreID to the rows of that store's `Profiles` table). A group whose store is missing
    /// falls back to its profiles.ini entry. The id is the profile directory as Firefox records it.
    public static func firefox(profilesIni: String, stores: [String: [FirefoxStoreRow]] = [:]) -> [BrowserProfile] {
        var out: [BrowserProfile] = []
        func add(_ p: BrowserProfile) { if !out.contains(where: { $0.id == p.id }) { out.append(p) } }
        for e in firefoxIni(profilesIni) {
            if let sid = e.storeID, let rows = stores[sid], !rows.isEmpty {
                for r in rows { add(BrowserProfile(id: r.path, displayName: r.name, colorARGB: r.themeBg.flatMap(cssColorARGB))) }
            } else {
                add(BrowserProfile(id: e.path ?? e.name, displayName: e.name))
            }
        }
        return out
    }

    /// Profile name -> id, for configs written before ids were directories. Includes profiles.ini names,
    /// which for a profile group differ from the store's name of the same directory. Ambiguous names are left out.
    public static func firefoxIDsByName(profilesIni: String, stores: [String: [FirefoxStoreRow]] = [:]) -> [String: String] {
        var pairs = firefoxIni(profilesIni).map { ($0.name, $0.path ?? $0.name) }
        pairs += stores.values.joined().map { ($0.name, $0.path) }
        var out: [String: String] = [:]
        var ambiguous = Set<String>()
        for (name, id) in pairs {
            if let known = out[name], known != id { ambiguous.insert(name) }
            out[name] = id
        }
        return out.filter { !ambiguous.contains($0.key) }
    }

    /// `#rgb`, `#rrggbb`, `rgb(r,g,b)`, `rgba(r,g,b,a)` -> opaque ARGB. Firefox stores profile theme colours this way.
    public static func cssColorARGB(_ css: String) -> UInt32? {
        let s = css.trimmingCharacters(in: .whitespaces).lowercased()
        var rgb: [UInt32] = []
        if s.hasPrefix("#") {
            var hex = String(s.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
            return 0xff00_0000 | v
        }
        if s.hasPrefix("rgb"), let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")") {
            rgb = s[s.index(after: open)..<close].split(separator: ",").prefix(3)
                .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }.map { UInt32(max(0, min(255, $0.rounded()))) }
        }
        guard rgb.count == 3 else { return nil }
        return 0xff00_0000 | rgb[0] << 16 | rgb[1] << 8 | rgb[2]
    }

    public static let chromiumBundleIDs: [String: String] = [
        // bundle ID -> path under ~/Library/Application Support
        "com.google.chrome": "Google/Chrome",
        "com.google.chrome.beta": "Google/Chrome Beta",
        "com.google.chrome.canary": "Google/Chrome Canary",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.brave.browser": "BraveSoftware/Brave-Browser",
        "com.vivaldi.vivaldi": "Vivaldi",
        "org.chromium.chromium": "Chromium",
    ]
    public static let firefoxBundleIDs: Set<String> = [
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "app.zen-browser.zen",
    ]
    /// Apps shown in the picker. Info.plist can't separate browsers from terminals/chat apps
    /// (Chrome and iTerm declare http + HTML identically), so this is an explicit list.
    public static let knownBrowsers: Set<String> = [
        "com.apple.safari", "com.apple.safaritechnologypreview",
        "com.google.chrome", "com.google.chrome.beta", "com.google.chrome.dev", "com.google.chrome.canary",
        "com.microsoft.edgemac", "com.microsoft.edgemac.beta", "com.microsoft.edgemac.dev", "com.microsoft.edgemac.canary",
        "com.brave.browser", "com.brave.browser.beta", "com.brave.browser.nightly",
        "com.vivaldi.vivaldi", "com.vivaldi.vivaldi.snapshot", "org.chromium.chromium",
        "com.operasoftware.opera", "com.operasoftware.operagx", "company.thebrowser.browser", "company.thebrowser.dia",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "app.zen-browser.zen",
        "io.gitlab.librewolf-community", "com.kagi.kagimacos", "net.imput.helium", "ai.perplexity.comet", "com.bookry.wavebox",
    ]
    /// bundle ID -> directory under ~/Library/Application Support holding profiles.ini
    public static let firefoxProfileDirs: [String: String] = [
        "org.mozilla.firefox": "Firefox",
        "org.mozilla.firefoxdeveloperedition": "Firefox",
        "org.mozilla.nightly": "Firefox",
        "app.zen-browser.zen": "zen",
    ]
}

/// Command-line arguments that open a URL in a profile / private window. Pure.
public enum LaunchArguments {
    /// `appSupport` is ~/Library/Application Support; relative Firefox profile directories resolve against it.
    public static func forDestination(_ d: Destination, url: URL, appSupport: URL) -> [String]? {
        switch d {
        case .browserProfile(let id, let profile):
            return selectProfile(bundleID: id, profile: profile, appSupport: appSupport).map { $0 + (isFirefox(id) ? ["-new-tab"] : []) + [url.absoluteString] }
        case .privateWindow(let id):
            if ProfileParser.chromiumBundleIDs[id.lowercased()] != nil { return ["--incognito", url.absoluteString] }
            if ProfileParser.firefoxBundleIDs.contains(id.lowercased()) { return ["-private-window", url.absoluteString] }
            return nil
        default:
            return nil
        }
    }

    /// The arguments that pick a profile, without a URL (also used to just launch the browser in it).
    /// A Firefox profile id that is a directory opens with `--profile` (works for Firefox 138+ profiles, which `-P`
    /// can't name; a running instance gets the URL via remoting). A plain name, from configs written
    /// before ids were directories, still opens with `-P`.
    public static func selectProfile(bundleID: String, profile: String, appSupport: URL) -> [String]? {
        if ProfileParser.chromiumBundleIDs[bundleID.lowercased()] != nil { return ["--profile-directory=\(profile)"] }
        guard isFirefox(bundleID) else { return nil }
        guard isFirefoxProfileDirectory(profile) else { return ["-P", profile] }
        if profile.hasPrefix("/") { return ["--profile", profile] }
        let folder = ProfileParser.firefoxProfileDirs[bundleID.lowercased()] ?? "Firefox"
        return ["--profile", appSupport.appendingPathComponent(folder).appendingPathComponent(profile).path]
    }

    /// Directory ids always contain a slash ("Profiles/abcd1234.work", or absolute); profile names in old configs don't.
    public static func isFirefoxProfileDirectory(_ profile: String) -> Bool { profile.contains("/") }

    private static func isFirefox(_ bundleID: String) -> Bool { ProfileParser.firefoxBundleIDs.contains(bundleID.lowercased()) }
}

extension Destination {
    /// A Firefox-family profile destination that still holds a profile name instead of its directory.
    public var firefoxProfileName: (bundleID: String, name: String)? {
        guard case .browserProfile(let id, let p) = self, ProfileParser.firefoxBundleIDs.contains(id.lowercased()),
              !LaunchArguments.isFirefoxProfileDirectory(p) else { return nil }
        return (id, p)
    }

    /// Replaces a Firefox profile name with its directory when `resolve(bundleID, name)` knows it.
    public func resolvingFirefoxProfileName(_ resolve: (String, String) -> String?) -> Destination {
        guard let (id, name) = firefoxProfileName, let dir = resolve(id, name) else { return self }
        return .browserProfile(bundleID: id, profile: dir)
    }
}

extension Config {
    /// Browsers that this config still names Firefox profiles of (rules, primary, alternative, picker list).
    public var bundleIDsWithFirefoxProfileNames: Set<String> {
        let all = [primary, alternative] + shownBrowsers.map(\.destination) + rules.map(\.destination)
        return Set(all.compactMap { $0.firefoxProfileName?.bundleID })
    }

    /// Migrates Firefox profile names to profile directories everywhere a destination appears.
    /// Names `resolve` doesn't know stay as they are (they still open with `-P`).
    public func resolvingFirefoxProfileNames(_ resolve: (String, String) -> String?) -> Config {
        var c = self
        c.primary = primary.resolvingFirefoxProfileName(resolve)
        c.alternative = alternative.resolvingFirefoxProfileName(resolve)
        for i in c.rules.indices { c.rules[i].destination = c.rules[i].destination.resolvingFirefoxProfileName(resolve) }
        var seen = Set<String>()
        c.shownBrowsers = shownBrowsers.compactMap { s in
            var s = s
            s.destination = s.destination.resolvingFirefoxProfileName(resolve)
            return seen.insert(s.id).inserted ? s : nil
        }
        return c
    }
}
