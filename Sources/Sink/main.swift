import AppKit

/// Benchmark receiver: logs the arrival time of every URL it is asked to open. Never shows UI.
final class SinkDelegate: NSObject, NSApplicationDelegate {
    let log: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Pointsman")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("sink.jsonl")
    }()

    func applicationWillFinishLaunching(_ n: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handle(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc func handle(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        let t = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue ?? ""
        let token = URLComponents(string: s)?.queryItems?.first(where: { $0.name == "pmtoken" })?.value ?? ""
        let line = "{\"t\":\(t),\"token\":\"\(token)\",\"url\":\"\(s.replacingOccurrences(of: "\"", with: "\\\""))\"}\n"
        if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: log) }
    }
}

let app = NSApplication.shared
let d = SinkDelegate()
app.delegate = d
app.setActivationPolicy(.prohibited)
app.run()
