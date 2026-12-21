import AppKit
import Foundation
import PointsmanCore

// Experiment CLI. Usage:
//   pmprobe send <app path> <url>          open url with app via NSWorkspace; prints our pid
//   pmprobe handler <url>                  which app macOS would use for this URL
//   pmprobe bench <router.app> <sink.app> [n] [--cold]
//   pmprobe route <url> [sourceBundleID] [fn]   route with the live config (dry run)
//   pmprobe route-config <config.json> <url> [sourceBundleID] [fn]   same, against a given config file
//   pmprobe profiles                       installed browsers and profile ids (for config.json)

func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
let logDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Pointsman")
let sinkLog = logDir.appendingPathComponent("sink.jsonl")

func openWith(_ app: URL, _ url: URL) {
    let sem = DispatchSemaphore(value: 0)
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = false
    NSWorkspace.shared.open([url], withApplicationAt: app, configuration: cfg) { _, err in
        if let err { FileHandle.standardError.write(Data("open error: \(err)\n".utf8)) }
        sem.signal()
    }
    sem.wait()
}

func waitForToken(_ token: String, timeout: TimeInterval = 10) -> UInt64? {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if let text = try? String(contentsOf: sinkLog, encoding: .utf8),
           let line = text.split(separator: "\n").last(where: { $0.contains("\"token\":\"\(token)\"") }),
           let r = line.range(of: #""t":(\d+)"#, options: .regularExpression) {
            return UInt64(line[r].dropFirst(4))
        }
        usleep(2_000)
    }
    return nil
}

func terminate(bundleID: String) {
    for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) { app.forceTerminate() }
    let deadline = Date().addingTimeInterval(5)
    while !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty && Date() < deadline { usleep(20_000) }
}

func stats(_ name: String, _ ms: [Double]) {
    guard !ms.isEmpty else { print("\(name): no samples"); return }
    let s = ms.sorted()
    func pct(_ p: Double) -> Double { s[min(s.count - 1, Int(Double(s.count - 1) * p))] }
    print(String(format: "%@  n=%d  median=%.1fms  p90=%.1fms  min=%.1fms  max=%.1fms", name, s.count, pct(0.5), pct(0.9), s.first!, s.last!))
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "send":
    let app = URL(fileURLWithPath: args[1]), url = URL(string: args[2])!
    print("pmprobe pid=\(getpid()) t_sent=\(now())")
    openWith(app, url)

case "windows":
    // pmprobe windows <pid>: on-screen windows of a process as "<window id> <x>,<y> <w>x<h> <title>",
    // for `screencapture -l <id>` (borderless panels like the picker are invisible to accessibility tools).
    let pid = Int32(args[1])!
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    for w in list where (w[kCGWindowOwnerPID as String] as? Int32) == pid {
        let b = w[kCGWindowBounds as String] as? [String: Double] ?? [:]
        print("\(w[kCGWindowNumber as String] ?? 0) \(Int(b["X"] ?? 0)),\(Int(b["Y"] ?? 0)) \(Int(b["Width"] ?? 0))x\(Int(b["Height"] ?? 0)) \(w[kCGWindowName as String] as? String ?? "")")
    }

case "route-config":
    // pmprobe route-config <config.json> <url> [sourceBundleID] [fn]: dry-run routing against a given config.
    let config = try Config.decode(Data(contentsOf: URL(fileURLWithPath: args[1])))
    let d = Router.route(LinkInput(url: URL(string: args[2])!, sourceBundleID: args.count > 3 && args[3] != "fn" ? args[3] : nil,
                                   modifiers: args.contains("fn") ? [.function] : []), config: config)
    print("\(d.destination)  \(d.url.absoluteString)  \(d.trace)")

case "make-default":
    // macOS shows its own confirmation dialog; the user decides.
    let app = URL(fileURLWithPath: args[1])
    let sem = DispatchSemaphore(value: 0)
    Task {
        for scheme in ["http", "https"] {
            do { try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: scheme); print("\(scheme): set") }
            catch { print("\(scheme): \(error.localizedDescription)") }
        }
        sem.signal()
    }
    sem.wait()

case "handler":
    let u = URL(string: args[1])!
    let app = NSWorkspace.shared.urlForApplication(toOpen: u)
    print("\(args[1]) -> \(app.flatMap { Bundle(url: $0)?.bundleIdentifier } ?? "NONE") \(app?.path ?? "")")

case "profiles":
    // pmprobe profiles: installed browsers and their profiles, tab-separated, for writing config.json by hand:
    //   <bundle id>\t<profile id or "-">\t<display name>\t<email>
    // The profile id is what a {"type":"profile"} destination's "profile" field takes.
    let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
    for known in ProfileParser.knownBrowsers.sorted() {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: known),
              let id = Bundle(url: appURL)?.bundleIdentifier else { continue }
        let name = FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: "")
        print("\(id)\t-\t\(name)\t")
        var profiles: [BrowserProfile] = []
        var source: URL?
        if let dir = ProfileParser.chromiumBundleIDs[known] {
            source = support.appendingPathComponent(dir).appendingPathComponent("Local State")
            if let d = try? Data(contentsOf: source!) { profiles = ProfileParser.chromium(localState: d) }
        } else if let dir = ProfileParser.firefoxProfileDirs[known] {
            let folder = support.appendingPathComponent(dir)
            source = folder.appendingPathComponent("profiles.ini")
            if let s = try? String(contentsOf: source!, encoding: .utf8) {
                var stores: [String: [FirefoxStoreRow]] = [:]
                for sid in Set(ProfileParser.firefoxIni(s).compactMap(\.storeID)) {
                    let store = FirefoxProfileStore.url(firefoxFolder: folder, storeID: sid)
                    do { stores[sid] = try FirefoxProfileStore.rows(at: store) } catch {
                        FileHandle.standardError.write(Data("pmprobe: \(error)\n".utf8))
                    }
                }
                profiles = ProfileParser.firefox(profilesIni: s, stores: stores)
            }
        }
        if let source, profiles.isEmpty, FileManager.default.fileExists(atPath: source.path) {
            FileHandle.standardError.write(Data("pmprobe: can't read \(source.path) (no access from this terminal?)\n".utf8))
        }
        for p in profiles { print("\(id)\t\(p.id)\t\(p.displayName)\t\(p.email ?? "")") }
    }

case "route":
    let cfgURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Pointsman/config.json")  // same path the app uses
    let config = try Config.decode(Data(contentsOf: cfgURL))
    let d = Router.route(LinkInput(url: URL(string: args[1])!, sourceBundleID: args.count > 2 ? args[2] : nil,
                                   modifiers: args.contains("fn") ? [.function] : []), config: config)
    print("\(d.destination)  \(d.url.absoluteString)  \(d.trace)")

case "bench":
    let router = URL(fileURLWithPath: args[1]), sink = URL(fileURLWithPath: args[2])
    let n = args.count > 3 ? Int(args[3]) ?? 20 : 20
    let cold = args.contains("--cold")
    let routerID = Bundle(url: router)!.bundleIdentifier!
    // Warm the sink so we measure the router hop, not the sink's own launch.
    let warm = UUID().uuidString
    openWith(sink, URL(string: "https://lr-bench.invalid/?pmtoken=\(warm)")!)
    _ = waitForToken(warm)

    var direct: [Double] = [], via: [Double] = []
    for i in 0..<n {
        let t1 = UUID().uuidString
        let s1 = now(); openWith(sink, URL(string: "https://lr-bench.invalid/?pmtoken=\(t1)")!)
        if let r = waitForToken(t1) { direct.append(Double(r - s1) / 1e6) }

        if cold { terminate(bundleID: routerID) } else if i == 0 {
            let w = UUID().uuidString
            let inner = "https://lr-bench.invalid/?pmtoken=\(w)".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
            openWith(router, URL(string: "pointsman:open?url=\(inner)&app=dev.pointsman.Sink")!); _ = waitForToken(w)
        }
        let t2 = UUID().uuidString
        // Through the router's control URL with a forced destination, so no bench rule is needed in the user's config.
        let inner = "https://lr-bench.invalid/?pmtoken=\(t2)".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let s2 = now(); openWith(router, URL(string: "pointsman:open?url=\(inner)&app=dev.pointsman.Sink")!)
        if let r = waitForToken(t2) { via.append(Double(r - s2) / 1e6) }
        usleep(100_000)
    }
    stats("direct -> sink         ", direct)
    stats(cold ? "via router (cold)      " : "via router (resident)  ", via)
    if !direct.isEmpty && !via.isEmpty {
        let md = direct.sorted()[direct.count / 2], mv = via.sorted()[via.count / 2]
        print(String(format: "added by router (median): %.1fms", mv - md))
    }

default:
    print("usage: pmprobe send|handler|route|bench ...")
}
