import Foundation

/// Chrome native messaging: the Pointsman browser extension hands links to the app through a small host
/// (the Pointsman binary started by the browser with `chrome-extension://<id>/` as its argument).
/// Wire format: 4-byte native-endian length, then UTF-8 JSON.
public enum NativeMessaging {
    public static let hostName = "dev.pointsman.pointsman"
    /// Extension IDs allowed to talk to the host. The first is the unpacked build (fixed by the `key` in its manifest).
    public static let extensionIDs = ["nncnohppboicjgeakomkjakncbjbhimo"]

    public struct Request: Equatable {
        public var urls: [URL]
        public var prompt: Bool
    }

    /// `{"url": "...", "prompt": true}` or `{"urls": [...], ...}`. Only http(s) URLs are accepted.
    public static func parse(_ json: Data) -> Request? {
        guard let obj = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }
        let raw = (obj["urls"] as? [String]) ?? [obj["url"] as? String].compactMap { $0 }
        let urls = raw.compactMap(URL.init(string:)).filter { ["http", "https"].contains($0.scheme?.lowercased()) }
        guard !urls.isEmpty else { return nil }
        return Request(urls: urls, prompt: obj["prompt"] as? Bool ?? true)
    }

    /// The control URL the app already understands (see ControlCommand).
    public static func controlURL(for r: Request, source: String? = nil) -> URL {
        var c = URLComponents()
        c.scheme = "pointsman"; c.path = "open"
        c.queryItems = r.urls.map { URLQueryItem(name: "url", value: $0.absoluteString) } + (r.prompt ? [URLQueryItem(name: "prompt", value: nil)] : [])
            + (source.map { [URLQueryItem(name: "source", value: $0)] } ?? [])
        return c.url!
    }

    public static func frame(_ json: Data) -> Data {
        var n = UInt32(json.count)
        return Data(bytes: &n, count: 4) + json
    }

    /// Host manifest for one browser's `NativeMessagingHosts` folder.
    public static func hostManifest(executable: String) -> Data {
        let m: [String: Any] = [
            "name": hostName,
            "description": "Pointsman link router",
            "path": executable,
            "type": "stdio",
            "allowed_origins": extensionIDs.map { "chrome-extension://\($0)/" },
        ]
        return try! JSONSerialization.data(withJSONObject: m, options: [.prettyPrinted, .sortedKeys])
    }
}
