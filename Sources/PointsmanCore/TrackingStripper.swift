import Foundation

/// Removes tracking query parameters.
///
/// The list is hand-maintained on purpose: the ClearURLs dataset is LGPL-3.0, so bundling it
/// would add LGPL-3.0 terms to this MIT project.
public enum TrackingStripper {
    /// Removed on every host.
    static let global: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id", "utm_name",
        "utm_brand", "utm_social", "utm_social-type", "utm_reader", "utm_place", "utm_pubreferrer", "utm_swu",
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid", "ttclid",
        "igshid", "igsh", "mc_cid", "mc_eid", "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "hsctatracking",
        "mkt_tok", "oly_anon_id", "oly_enc_id", "vero_id", "vero_conv", "li_fat_id", "s_cid", "_openstat",
        "rb_clickid", "wickedid", "ref_src", "ref_url", "spm",
    ]

    /// Removed only on matching hosts (host suffix -> params).
    static let perHost: [(String, Set<String>)] = [
        ("youtube.com", ["si", "feature", "pp"]),
        ("youtu.be", ["si", "feature"]),
        ("open.spotify.com", ["si", "context"]),
        ("twitter.com", ["s", "t"]),
        ("x.com", ["s", "t"]),
        ("linkedin.com", ["trk", "trackingId", "lipi", "midToken", "midSig", "trkEmail", "eid"]),
        ("amazon.com", ["ref", "ref_", "pf_rd_r", "pf_rd_p", "pd_rd_r", "pd_rd_w", "pd_rd_wg", "psc", "content-id"]),
        ("instagram.com", ["igshid", "igsh", "img_index"]),
        ("reddit.com", ["share_id", "ref", "ref_source"]),
    ]

    static func hostMatches(_ host: String, _ suffix: String) -> Bool {
        host == suffix || host.hasSuffix("." + suffix)
    }

    /// Returns the cleaned URL and the names of removed parameters.
    public static func strip(_ url: URL) -> (URL, [String]) {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = c.percentEncodedQueryItems, !items.isEmpty else { return (url, []) }
        let host = c.host?.lowercased() ?? ""
        var blocked = global
        for (suffix, params) in perHost where hostMatches(host, suffix) {
            blocked.formUnion(params.map { $0.lowercased() })
        }
        var removed: [String] = []
        let kept = items.filter { item in
            let name = (item.name.removingPercentEncoding ?? item.name).lowercased()
            if blocked.contains(name) { removed.append(item.name); return false }
            return true
        }
        guard !removed.isEmpty else { return (url, []) }
        c.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return (c.url ?? url, removed)
    }
}
