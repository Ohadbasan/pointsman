import Foundation

/// route(url, sourceBundleID, modifiers) -> destination. No I/O, no AppKit.
///
/// Order:
/// 1. Unwrap redirect wrappers (so rules see the real destination).
/// 2. Strip tracking parameters.
/// 3. Global transform script.
/// 4. Fn held -> alternative destination (explicit user intent beats rules).
/// 5. First matching user rule (+ that rule's transform script).
/// 6. Built-in app routes (Zoom, Teams, Figma, Meet) if the app is installed and the route is enabled.
/// 7. Primary destination (+ force HTTPS for links no rule handled).
/// Short-URL expansion needs the network, so the app does it before calling route().
public enum Router {
    public static func route(_ input: LinkInput, config: Config, env: Environment = .assumeAllInstalled) -> RouteDecision {
        var url = input.url
        var trace: [String] = []

        if config.unwrapRedirects {
            let (u, applied) = RedirectUnwrapper.unwrap(url)
            url = u
            trace += applied.map { "unwrap:\($0)" }
        }
        if config.stripTracking {
            let (u, removed) = TrackingStripper.strip(url)
            url = u
            if !removed.isEmpty { trace.append("strip:" + removed.joined(separator: ",")) }
        }
        if let script = config.globalTransform, !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            switch ScriptTransform.run(script, on: url) {
            case .changed(let u): url = u; trace.append("script:global:changed")
            case .unchanged: trace.append("script:global:unchanged")
            case .failed(let e): trace.append("script:global:failed:\(e)")  // keep the URL from before the script
            }
        }

        if input.modifiers.contains(.function) {
            trace.append("modifier:fn")
            return RouteDecision(url: url, destination: config.alternative, trace: trace)
        }

        if let rule = config.rules.first(where: { $0.enabled && matches($0, url: url, source: input.sourceBundleID) }) {
            trace.append("rule:\(rule.name)")
            if let script = rule.transform, !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                switch ScriptTransform.run(script, on: url) {
                case .changed(let u): url = u; trace.append("script:rule:changed")
                case .unchanged: break
                case .failed(let e): trace.append("script:rule:failed:\(e)")
                }
            }
            return RouteDecision(url: url, destination: rule.destination, trace: trace, ruleID: rule.id)
        }

        if config.builtInAppRoutes, let (u, dest, name) = AppRoutes.match(url, env: env, disabled: Set(config.disabledAppRoutes)) {
            trace.append("builtin:\(name)")
            return RouteDecision(url: u, destination: dest, trace: trace)
        }

        if config.forceHTTPS, let u = HTTPSUpgrade.upgrade(url) {
            url = u
            trace.append("https")
        }
        trace.append("primary")
        return RouteDecision(url: url, destination: config.primary, trace: trace)
    }

    public static func matches(_ rule: Rule, url: URL, source: String?) -> Bool {
        if rule.hosts.isEmpty && rule.sourceApps.isEmpty && rule.urlRegex == nil { return false }
        if !rule.hosts.isEmpty && !rule.hosts.contains(where: { hostPatternMatches($0, url: url) }) { return false }
        if !rule.sourceApps.isEmpty {
            guard let source = source?.lowercased(), rule.sourceApps.contains(where: { $0.lowercased() == source }) else { return false }
        }
        if let pattern = rule.urlRegex, !pattern.isEmpty {
            guard url.absoluteString.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil else { return false }
        }
        return true
    }

    /// "figma.com" -> host and subdomains. "*.corp.example" -> subdomains only. "github.com/acme" -> host + path prefix.
    public static func hostPatternMatches(_ pattern: String, url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        var p = pattern.lowercased().trimmingCharacters(in: .whitespaces)
        if p.isEmpty { return false }
        if let r = p.range(of: "://") { p = String(p[r.upperBound...]) }
        let slash = p.firstIndex(of: "/")
        let hostPart = slash.map { String(p[..<$0]) } ?? p
        let pathPart = slash.map { String(p[$0...]) }

        let hostOK: Bool
        if hostPart.hasPrefix("*.") {
            hostOK = host.hasSuffix(String(hostPart.dropFirst(1)))
        } else {
            hostOK = host == hostPart || host.hasSuffix("." + hostPart)
        }
        guard hostOK else { return false }
        guard let pathPart, pathPart != "/" else { return true }
        let path = url.path.lowercased()
        return path == pathPart || path.hasPrefix(pathPart.hasSuffix("/") ? pathPart : pathPart + "/")
    }
}
