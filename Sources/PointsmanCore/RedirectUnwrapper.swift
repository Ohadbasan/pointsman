import Foundation

/// Resolves redirect wrappers whose destination is encoded in the URL itself (no network).
public enum RedirectUnwrapper {
    struct Wrapper {
        let name: String
        let host: (String) -> Bool
        let path: (String) -> Bool
        let extract: (URLComponents) -> String?
    }

    static func param(_ names: String...) -> (URLComponents) -> String? {
        { c in
            for n in names {
                if let v = c.queryItems?.first(where: { $0.name == n })?.value, !v.isEmpty { return v }
            }
            return nil
        }
    }

    static func suffix(_ s: String) -> (String) -> Bool { { $0 == s || $0.hasSuffix("." + s) } }
    static let anyPath: (String) -> Bool = { _ in true }

    static let wrappers: [Wrapper] = [
        Wrapper(name: "safelinks", host: suffix("safelinks.protection.outlook.com"), path: anyPath, extract: param("url")),
        Wrapper(name: "teams-safelinks", host: { $0 == "statics.teams.cdn.office.net" },
                path: { $0.hasPrefix("/evergreen-assets/safelinks/") }, extract: param("url")),
        Wrapper(name: "google", host: { h in
            h.range(of: #"^(www\.)?google\.[a-z]{2,3}(\.[a-z]{2})?$"#, options: .regularExpression) != nil
        }, path: { $0 == "/url" }, extract: param("q", "url")),
        Wrapper(name: "slack", host: { $0 == "slack-redir.net" }, path: { $0 == "/link" }, extract: param("url")),
        Wrapper(name: "facebook", host: { ["l.facebook.com", "lm.facebook.com", "l.messenger.com"].contains($0) },
                path: { $0 == "/l.php" }, extract: param("u")),
        Wrapper(name: "instagram", host: { $0 == "l.instagram.com" }, path: anyPath, extract: param("u")),
        Wrapper(name: "youtube", host: suffix("youtube.com"), path: { $0 == "/redirect" }, extract: param("q")),
        Wrapper(name: "proofpoint-v2", host: { $0 == "urldefense.proofpoint.com" }, path: { $0.hasPrefix("/v2/url") }, extract: { c in
            // v2 encodes "%" as "-" and "/" as "_".
            guard let u = c.queryItems?.first(where: { $0.name == "u" })?.value else { return nil }
            return u.replacingOccurrences(of: "-", with: "%").replacingOccurrences(of: "_", with: "/").removingPercentEncoding
        }),
        Wrapper(name: "proofpoint-v3", host: { $0 == "urldefense.com" }, path: { $0.hasPrefix("/v3/__") }, extract: { c in
            // https://urldefense.com/v3/__<url>__;<base64 of replaced chars>!!...
            // Only the simple case (no "*" substitutions) is decodable without the replacement table.
            let p = c.percentEncodedPath
            guard let start = p.range(of: "/v3/__"), let end = p.range(of: "__;", range: start.upperBound..<p.endIndex)
                    ?? p.range(of: "__", options: .backwards, range: start.upperBound..<p.endIndex) else { return nil }
            let inner = String(p[start.upperBound..<end.lowerBound])
            guard !inner.contains("*") else { return nil }
            return inner + (c.percentEncodedQuery.map { "?" + $0 } ?? "")
        }),
    ]

    /// Hosts whose destination is only known after a network request. Not unwrapped offline.
    public static let networkShorteners: Set<String> = [
        "t.co", "bit.ly", "lnkd.in", "tinyurl.com", "goo.gl", "aka.ms", "ow.ly", "buff.ly", "rebrand.ly", "shorturl.at",
    ]

    /// Unwraps repeatedly (wrappers can nest, e.g. SafeLinks around Google). Returns the names applied.
    public static func unwrap(_ url: URL, maxDepth: Int = 5) -> (URL, [String]) {
        var current = url
        var applied: [String] = []
        for _ in 0..<maxDepth {
            guard let c = URLComponents(url: current, resolvingAgainstBaseURL: false),
                  let host = c.host?.lowercased() else { break }
            let path = c.path
            guard let w = wrappers.first(where: { $0.host(host) && $0.path(path) }),
                  let raw = w.extract(c),
                  let next = URL(string: raw) ?? URL(string: raw.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? ""),
                  let scheme = next.scheme?.lowercased(), scheme == "http" || scheme == "https" else { break }
            current = next
            applied.append(w.name)
        }
        return (current, applied)
    }
}
