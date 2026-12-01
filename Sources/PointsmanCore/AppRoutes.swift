import Foundation

/// Built-in routes that need no user rule: meeting and design links that belong in a desktop app.
/// Each returns the URL to hand the app (often a custom scheme) and the app's bundle ID.
public enum AppRoutes {
    public struct Route: Sendable {
        public let name: String
        public let bundleID: String
        /// Whether the URL translation was confirmed against the real app on a real machine.
        public let verified: Bool
        let transform: @Sendable (URLComponents, String) -> URL?
    }

    static func hostIs(_ host: String, _ suffix: String) -> Bool { host == suffix || host.hasSuffix("." + suffix) }

    public static let routes: [Route] = [
        // https://us02web.zoom.us/j/123456789?pwd=abc -> zoommtg://zoom.us/join?action=join&confno=123456789&pwd=abc
        Route(name: "zoom", bundleID: "us.zoom.xos", verified: false) { c, host in
            guard hostIs(host, "zoom.us") || hostIs(host, "zoomgov.com") else { return nil }
            let parts = c.path.split(separator: "/")
            guard parts.count >= 2, ["j", "s", "w"].contains(parts[0]), parts[1].allSatisfy(\.isNumber) else { return nil }
            var out = URLComponents()
            out.scheme = "zoommtg"
            out.host = hostIs(host, "zoomgov.com") ? "zoomgov.com" : "zoom.us"
            out.path = "/join"
            var q = [URLQueryItem(name: "action", value: "join"), URLQueryItem(name: "confno", value: String(parts[1]))]
            if let pwd = c.queryItems?.first(where: { $0.name == "pwd" })?.value { q.append(URLQueryItem(name: "pwd", value: pwd)) }
            out.queryItems = q
            return out.url
        },
        // https://teams.microsoft.com/l/meetup-join/... -> msteams:/l/meetup-join/...
        Route(name: "teams", bundleID: "com.microsoft.teams2", verified: false) { c, host in
            guard host == "teams.microsoft.com", c.percentEncodedPath.hasPrefix("/l/") else { return nil }
            return URL(string: "msteams:" + c.percentEncodedPath + (c.percentEncodedQuery.map { "?" + $0 } ?? ""))
        },
        // Figma desktop handles its own https links when opened with the app.
        Route(name: "figma", bundleID: "com.figma.Desktop", verified: false) { c, host in
            guard hostIs(host, "figma.com") else { return nil }
            let first = c.path.split(separator: "/").first.map(String.init) ?? ""
            guard ["file", "design", "proto", "board", "slides", "deck"].contains(first) else { return nil }
            return c.url
        },
    ]

    /// Google Meet only works in Chromium browsers' web app; route to Chrome when it's installed.
    public static let meetBundleID = "com.google.Chrome"

    public static let names = ["zoom", "teams", "figma", "meet"]

    public static func match(_ url: URL, env: Environment, disabled: Set<String> = []) -> (URL, Destination, String)? {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false), let host = c.host?.lowercased() else { return nil }
        for r in routes where env.isInstalled(r.bundleID) && !disabled.contains(r.name) {
            if let out = r.transform(c, host) { return (out, .app(bundleID: r.bundleID), r.name) }
        }
        if host == "meet.google.com", env.isInstalled(meetBundleID), !disabled.contains("meet") {
            return (url, .browser(bundleID: meetBundleID), "meet")
        }
        return nil
    }
}
