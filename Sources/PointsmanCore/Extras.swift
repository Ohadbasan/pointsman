import Foundation
import JavaScriptCore

/// Runs a user script `function transform(url) { return url }` on a URL.
/// Returns nil on any failure (bad script, exception, non-URL result) so callers keep the old URL.
public enum ScriptTransform {
    public enum Outcome: Equatable { case changed(URL), unchanged, failed(String) }

    public static func run(_ script: String, on url: URL) -> Outcome {
        guard let ctx = JSContext() else { return .failed("no JS context") }
        var error: String?
        ctx.exceptionHandler = { _, ex in error = ex?.toString() }
        ctx.evaluateScript(script)
        if let error { return .failed(error) }
        guard let fn = ctx.objectForKeyedSubscript("transform"), !fn.isUndefined else {
            return .failed("script must define function transform(url)")
        }
        let result = fn.call(withArguments: [url.absoluteString])
        if let error { return .failed(error) }
        guard let s = result?.toString(), result?.isString == true, let out = URL(string: s), out.scheme != nil else {
            return .failed("transform must return a URL string")
        }
        return out == url ? .unchanged : .changed(out)
    }
}

/// "Force opened links to be HTTPS", except local addresses.
public enum HTTPSUpgrade {
    public static func isLocal(_ host: String) -> Bool {
        let h = host.lowercased()
        if h == "localhost" || h.hasSuffix(".localhost") || h.hasSuffix(".local") || h.hasSuffix(".test")
            || h.hasSuffix(".internal") || h.hasSuffix(".lan") || h.hasSuffix(".home.arpa") { return true }
        if !h.contains(".") { return true }  // single-label intranet name
        let parts = h.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            switch (parts[0], parts[1]) {
            case (10, _), (127, _), (192, 168), (169, 254): return true
            case (172, 16...31): return true
            default: return false
            }
        }
        return h.hasPrefix("[") || h.contains(":")  // IPv6 literal: treat as local, never rewrite
    }

    public static func upgrade(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "http", let host = url.host, !isLocal(host),
              var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        c.scheme = "https"
        if c.port == 80 { c.port = nil }
        return c.url
    }
}

/// Clipboard helper: "mailto:a@b.com" -> "a@b.com" (only for a bare address, not mailto links with ?subject=...).
public enum MailtoStrip {
    public static func strip(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.lowercased().hasPrefix("mailto:") else { return nil }
        let rest = String(t.dropFirst(7))
        guard rest.range(of: #"^[^@\s?&/]+@[^@\s?&/]+\.[^@\s?&/]+$"#, options: .regularExpression) != nil else { return nil }
        return rest.removingPercentEncoding ?? rest
    }
}

/// `pointsman:open?url=<encoded>&url=...&prompt&app=<bundle id>&profile=<name>`
/// `app=privateBrowser:<bundle id>` opens a private window.
public struct ControlCommand: Equatable {
    public enum Kind: Equatable { case open, grantProfiles, settings, unknown(String) }
    public var kind: Kind
    public var urls: [URL]
    public var forcePrompt: Bool
    public var forced: Destination?
    public var background: Bool
    /// `pointsman:settings?tab=rules` opens Settings on that tab.
    public var tab: String? = nil
    /// Bundle ID of the app the link came from, when the sender knows better than the Apple Event (the browser extension host).
    public var source: String? = nil

    public static func parse(_ url: URL) -> ControlCommand? {
        guard url.scheme?.lowercased() == "pointsman",
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        // Accept both pointsman:open?... and pointsman://open?...
        let verb = (c.host ?? c.path).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let items = c.queryItems ?? []
        let kind: Kind
        switch verb {
        case "open": kind = .open
        case "grant-profiles": kind = .grantProfiles
        case "settings": kind = .settings
        default: kind = .unknown(verb)
        }
        let urls = items.filter { $0.name == "url" }.compactMap { $0.value.flatMap(URL.init(string:)) }
        let app = items.first { $0.name == "app" }?.value
        let profile = items.first { $0.name == "profile" }?.value
        var forced: Destination?
        if let app {
            if app.hasPrefix("privateBrowser:") {
                forced = .privateWindow(bundleID: String(app.dropFirst("privateBrowser:".count)))
            } else if let profile {
                forced = .browserProfile(bundleID: app, profile: profile)
            } else {
                forced = .browser(bundleID: app)
            }
        }
        return ControlCommand(kind: kind, urls: urls, forcePrompt: items.contains { $0.name == "prompt" },
                              forced: forced, background: items.contains { $0.name == "background" },
                              tab: items.first { $0.name == "tab" }?.value,
                              source: items.first { $0.name == "source" }?.value)
    }
}

/// "Command-click a browser in the picker to always open this website there."
public enum RuleFactory {
    /// Registrable-ish domain: drops a leading "www." only (a public-suffix list would be needed for more).
    public static func domain(of url: URL) -> String? {
        guard var h = url.host?.lowercased() else { return nil }
        if h.hasPrefix("www.") { h = String(h.dropFirst(4)) }
        return h
    }

    public static func alwaysOpen(_ url: URL, in destination: Destination, config: Config) -> Config {
        guard let d = domain(of: url) else { return config }
        var c = config
        if let i = c.rules.firstIndex(where: { $0.hosts == [d] && $0.sourceApps.isEmpty && $0.urlRegex == nil }) {
            c.rules[i].destination = destination
            c.rules[i].enabled = true
        } else {
            c.rules.insert(Rule(name: d, hosts: [d], destination: destination), at: 0)
        }
        return c
    }
}
