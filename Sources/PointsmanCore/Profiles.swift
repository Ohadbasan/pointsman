import Foundation

public struct BrowserProfile: Equatable, Sendable {
    /// What the browser's command line expects (Chromium directory name, Firefox profile name).
    public var id: String
    /// What the user sees.
    public var displayName: String
    /// Chromium's profile theme colour (ARGB), used for the avatar badge.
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

    /// Legacy Firefox profiles.ini: [ProfileN] Name=...
    public static func firefox(profilesIni: String) -> [BrowserProfile] {
        var out: [BrowserProfile] = []
        var inProfile = false
        for line in profilesIni.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") { inProfile = line.hasPrefix("[Profile"); continue }
            if inProfile, line.hasPrefix("Name=") {
                let name = String(line.dropFirst(5))
                out.append(BrowserProfile(id: name, displayName: name))
            }
        }
        return out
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
    public static func forDestination(_ d: Destination, url: URL) -> [String]? {
        switch d {
        case .browserProfile(let id, let profile):
            if ProfileParser.chromiumBundleIDs[id.lowercased()] != nil { return ["--profile-directory=\(profile)", url.absoluteString] }
            if ProfileParser.firefoxBundleIDs.contains(id.lowercased()) { return ["-P", profile, "-new-tab", url.absoluteString] }
            return nil
        case .privateWindow(let id):
            if ProfileParser.chromiumBundleIDs[id.lowercased()] != nil { return ["--incognito", url.absoluteString] }
            if ProfileParser.firefoxBundleIDs.contains(id.lowercased()) { return ["-private-window", url.absoluteString] }
            return nil
        default:
            return nil
        }
    }
}
