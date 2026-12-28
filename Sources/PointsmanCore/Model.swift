import Foundation

/// Where a link ends up.
public enum Destination: Codable, Hashable, Sendable, CustomStringConvertible {
    case browser(bundleID: String)
    /// `profile` is the browser's on-disk profile identifier (Chromium: directory name like "Profile 8";
    /// Firefox: profile directory like "Profiles/abcd1234.work", relative to its data folder. A plain Firefox
    /// profile name, as older configs hold, still works for profiles listed in profiles.ini).
    case browserProfile(bundleID: String, profile: String)
    case privateWindow(bundleID: String)
    /// A non-browser app (Zoom, Teams, Figma, a web-wrapper app...).
    case app(bundleID: String)
    /// Run a Shortcuts shortcut with the link as input.
    case shortcut(name: String)
    /// Copy the link to the clipboard instead of opening it.
    case copy
    case prompt

    public var bundleID: String? {
        switch self {
        case .browser(let id), .browserProfile(let id, _), .privateWindow(let id), .app(let id): return id
        case .shortcut, .copy, .prompt: return nil
        }
    }

    public var description: String {
        switch self {
        case .browser(let id): return "browser(\(id))"
        case .browserProfile(let id, let p): return "profile(\(id), \(p))"
        case .privateWindow(let id): return "private(\(id))"
        case .app(let id): return "app(\(id))"
        case .shortcut(let n): return "shortcut(\(n))"
        case .copy: return "copy"
        case .prompt: return "prompt"
        }
    }

    // Plain, diffable JSON: {"type":"browser","bundleID":"com.google.Chrome"}
    private enum CodingKeys: String, CodingKey { case type, bundleID, profile, name }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "browser": self = .browser(bundleID: try c.decode(String.self, forKey: .bundleID))
        case "profile": self = .browserProfile(bundleID: try c.decode(String.self, forKey: .bundleID),
                                               profile: try c.decode(String.self, forKey: .profile))
        case "private": self = .privateWindow(bundleID: try c.decode(String.self, forKey: .bundleID))
        case "app": self = .app(bundleID: try c.decode(String.self, forKey: .bundleID))
        case "shortcut": self = .shortcut(name: try c.decode(String.self, forKey: .name))
        case "copy": self = .copy
        case "prompt": self = .prompt
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown destination type \(type)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .browser(let id): try c.encode("browser", forKey: .type); try c.encode(id, forKey: .bundleID)
        case .browserProfile(let id, let p):
            try c.encode("profile", forKey: .type); try c.encode(id, forKey: .bundleID); try c.encode(p, forKey: .profile)
        case .privateWindow(let id): try c.encode("private", forKey: .type); try c.encode(id, forKey: .bundleID)
        case .app(let id): try c.encode("app", forKey: .type); try c.encode(id, forKey: .bundleID)
        case .shortcut(let n): try c.encode("shortcut", forKey: .type); try c.encode(n, forKey: .name)
        case .copy: try c.encode("copy", forKey: .type)
        case .prompt: try c.encode("prompt", forKey: .type)
        }
    }
}

public enum Modifier: String, Codable, Sendable, Hashable {
    case function, option, shift, command, control
}

/// A user rule. All non-empty matcher groups must match (AND); within a group any entry may match (OR).
public struct Rule: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var enabled: Bool
    /// "figma.com" matches figma.com and any subdomain. "*.corp.example" matches subdomains only.
    /// An entry may include a path prefix: "github.com/acme".
    public var hosts: [String]
    /// Bundle IDs of the app the link was clicked in.
    public var sourceApps: [String]
    /// Optional regular expression matched against the full URL.
    public var urlRegex: String?
    public var destination: Destination
    /// Optional JavaScript run after this rule matched: `function transform(url) { return url }`.
    public var transform: String?

    public init(id: String = UUID().uuidString, name: String, enabled: Bool = true, hosts: [String] = [],
                sourceApps: [String] = [], urlRegex: String? = nil, destination: Destination, transform: String? = nil) {
        self.id = id; self.name = name; self.enabled = enabled; self.hosts = hosts
        self.sourceApps = sourceApps; self.urlRegex = urlRegex; self.destination = destination; self.transform = transform
    }

    private enum CodingKeys: String, CodingKey { case id, name, enabled, hosts, sourceApps, urlRegex, destination, transform }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decode(String.self, forKey: .name)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        hosts = try c.decodeIfPresent([String].self, forKey: .hosts) ?? []
        sourceApps = try c.decodeIfPresent([String].self, forKey: .sourceApps) ?? []
        urlRegex = try c.decodeIfPresent(String.self, forKey: .urlRegex)
        destination = try c.decode(Destination.self, forKey: .destination)
        transform = try c.decodeIfPresent(String.self, forKey: .transform)
    }
}

/// One entry of the picker / menu bar browser list.
public struct ShownBrowser: Codable, Equatable, Sendable, Identifiable {
    public var destination: Destination
    public var enabled: Bool
    /// Single-letter shortcut in the picker. Digits 1–9 are always assigned by position.
    public var key: String?
    public var id: String { destination.description }
    public init(destination: Destination, enabled: Bool = true, key: String? = nil) {
        self.destination = destination; self.enabled = enabled; self.key = key
    }
}

/// A global keyboard shortcut, e.g. {"key":"o","modifiers":["control","option","command"]}.
public struct Hotkey: Codable, Equatable, Sendable {
    public var key: String
    public var modifiers: [Modifier]
    public init(key: String, modifiers: [Modifier]) { self.key = key; self.modifiers = modifiers }
}

public struct Config: Codable, Equatable, Sendable {
    /// Where links go when nothing else applies. `.prompt` shows the picker for every link.
    public var primary: Destination
    /// Used when Fn is held while clicking.
    public var alternative: Destination
    public var unwrapRedirects: Bool
    public var stripTracking: Bool
    /// Resolve known URL shorteners (t.co, bit.ly, ...) over the network before matching rules. Off by default.
    public var expandShortURLs: Bool
    /// Built-in routing of Zoom / Teams / Figma / Meet links when the target app is installed.
    public var builtInAppRoutes: Bool
    /// Names of built-in routes the user turned off ("zoom", "teams", "figma", "meet").
    public var disabledAppRoutes: [String]
    /// Open http:// links that no rule handles with https://, except local addresses.
    public var forceHTTPS: Bool
    /// When an email address is copied as "mailto:x@y", rewrite the clipboard to "x@y".
    public var stripMailtoOnCopy: Bool
    /// JavaScript run on every link before rules match: `function transform(url) { return url }`.
    public var globalTransform: String?
    /// Picker and menu order. Empty means "all installed browsers and profiles, in default order".
    public var shownBrowsers: [ShownBrowser]
    public var keepHistory: Bool
    /// Global shortcuts that open the URL on the clipboard.
    public var openClipboardInPrimary: Hotkey?
    public var openClipboardInAlternative: Hotkey?
    public var rules: [Rule]

    public init(primary: Destination, alternative: Destination = .prompt, unwrapRedirects: Bool = true,
                stripTracking: Bool = true, expandShortURLs: Bool = false, builtInAppRoutes: Bool = true,
                disabledAppRoutes: [String] = [], forceHTTPS: Bool = false, stripMailtoOnCopy: Bool = false,
                globalTransform: String? = nil, shownBrowsers: [ShownBrowser] = [], keepHistory: Bool = true,
                openClipboardInPrimary: Hotkey? = nil, openClipboardInAlternative: Hotkey? = nil, rules: [Rule] = []) {
        self.primary = primary; self.alternative = alternative; self.unwrapRedirects = unwrapRedirects
        self.stripTracking = stripTracking; self.expandShortURLs = expandShortURLs; self.builtInAppRoutes = builtInAppRoutes
        self.disabledAppRoutes = disabledAppRoutes; self.forceHTTPS = forceHTTPS; self.stripMailtoOnCopy = stripMailtoOnCopy
        self.globalTransform = globalTransform; self.shownBrowsers = shownBrowsers; self.keepHistory = keepHistory
        self.openClipboardInPrimary = openClipboardInPrimary; self.openClipboardInAlternative = openClipboardInAlternative
        self.rules = rules
    }

    private enum CodingKeys: String, CodingKey {
        case primary, alternative, unwrapRedirects, stripTracking, expandShortURLs, builtInAppRoutes, disabledAppRoutes,
             forceHTTPS, stripMailtoOnCopy, globalTransform, shownBrowsers, keepHistory,
             openClipboardInPrimary, openClipboardInAlternative, rules
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        primary = try c.decode(Destination.self, forKey: .primary)
        alternative = try c.decodeIfPresent(Destination.self, forKey: .alternative) ?? .prompt
        unwrapRedirects = try c.decodeIfPresent(Bool.self, forKey: .unwrapRedirects) ?? true
        stripTracking = try c.decodeIfPresent(Bool.self, forKey: .stripTracking) ?? true
        expandShortURLs = try c.decodeIfPresent(Bool.self, forKey: .expandShortURLs) ?? false
        builtInAppRoutes = try c.decodeIfPresent(Bool.self, forKey: .builtInAppRoutes) ?? true
        disabledAppRoutes = try c.decodeIfPresent([String].self, forKey: .disabledAppRoutes) ?? []
        forceHTTPS = try c.decodeIfPresent(Bool.self, forKey: .forceHTTPS) ?? false
        stripMailtoOnCopy = try c.decodeIfPresent(Bool.self, forKey: .stripMailtoOnCopy) ?? false
        globalTransform = try c.decodeIfPresent(String.self, forKey: .globalTransform)
        shownBrowsers = try c.decodeIfPresent([ShownBrowser].self, forKey: .shownBrowsers) ?? []
        keepHistory = try c.decodeIfPresent(Bool.self, forKey: .keepHistory) ?? true
        openClipboardInPrimary = try c.decodeIfPresent(Hotkey.self, forKey: .openClipboardInPrimary)
        openClipboardInAlternative = try c.decodeIfPresent(Hotkey.self, forKey: .openClipboardInAlternative)
        rules = try c.decodeIfPresent([Rule].self, forKey: .rules) ?? []
    }

    public static func decode(_ data: Data) throws -> Config {
        try JSONDecoder().decode(Config.self, from: data)
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }
}

/// Everything the router knows about a click.
public struct LinkInput: Sendable {
    public var url: URL
    public var sourceBundleID: String?
    public var modifiers: Set<Modifier>
    public init(url: URL, sourceBundleID: String? = nil, modifiers: Set<Modifier> = []) {
        self.url = url; self.sourceBundleID = sourceBundleID; self.modifiers = modifiers
    }
}

/// Facts about the machine the router needs but must not look up itself (keeps it pure).
public struct Environment: Sendable {
    /// Lowercased bundle IDs. `nil` means "assume every app is installed" (used by tests).
    public var installedBundleIDs: Set<String>?
    public init(installedBundleIDs: Set<String>?) { self.installedBundleIDs = installedBundleIDs?.reduce(into: []) { $0.insert($1.lowercased()) } }
    public static let assumeAllInstalled = Environment(installedBundleIDs: nil)
    public func isInstalled(_ id: String) -> Bool {
        installedBundleIDs?.contains(id.lowercased()) ?? true
    }
}

public struct RouteDecision: Equatable, Sendable {
    public var url: URL
    public var destination: Destination
    /// Human-readable trace of why, e.g. ["unwrap:safelinks", "strip:utm_source", "rule:Work Slack"].
    public var trace: [String]
    /// The rule that matched, if any (used for "Command-click to create rule" de-duplication and history).
    public var ruleID: String?
}
