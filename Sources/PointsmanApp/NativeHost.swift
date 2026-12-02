import AppKit
import PointsmanCore

/// Runs when a browser starts the Pointsman binary as its native messaging host. Reads one request at a time
/// from stdin, forwards it to the running app as a `pointsman:open` control URL, and answers `{"ok": ...}`.
enum NativeHost {
    static func isHostInvocation(_ args: [String]) -> Bool {
        args.dropFirst().contains { $0.hasPrefix("chrome-extension://") }
    }

    static func run() -> Never {
        let input = FileHandle.standardInput, output = FileHandle.standardOutput
        let app = Bundle.main.bundleURL
        // The browser starts the host, so the parent process is the browser the link came from.
        let browser = NSRunningApplication(processIdentifier: getppid())?.bundleIdentifier
        while true {
            let header = input.readData(ofLength: 4)
            guard header.count == 4 else { exit(0) }  // browser closed the pipe
            let n = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            let body = input.readData(ofLength: Int(n))
            var ok = false
            if let req = NativeMessaging.parse(body) {
                let done = DispatchSemaphore(value: 0)
                let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true  // the picker needs keyboard focus while the browser is in front
                NSWorkspace.shared.open([NativeMessaging.controlURL(for: req, source: browser)], withApplicationAt: app, configuration: cfg) { _, e in
                    ok = e == nil; done.signal()
                }
                _ = done.wait(timeout: .now() + 5)
                FileHandle.standardError.write(Data("pointsman host: \(app.path) source=\(browser ?? "-") ok=\(ok)\n".utf8))
            }
            output.write(NativeMessaging.frame(Data(#"{"ok":\#(ok)}"#.utf8)))
        }
    }

    /// Writes the host manifest into every installed Chromium browser's data folder, so the extension works
    /// in all of its profiles. Uses the profile-folder grant when macOS protects the folder.
    static func installManifests() {
        guard let exe = Bundle.main.executablePath else { return }
        let manifest = NativeMessaging.hostManifest(executable: exe)
        let base = realHome.appendingPathComponent("Library/Application Support")
        var dirs = Set(ProfileParser.chromiumBundleIDs.values)
        dirs.insert("Google/Chrome for Testing")
        for sub in dirs.sorted() {
            let browser = base.appendingPathComponent(sub)
            guard FileManager.default.fileExists(atPath: browser.path) else { continue }
            let file = browser.appendingPathComponent("NativeMessagingHosts/\(NativeMessaging.hostName).json")
            if (try? Data(contentsOf: file)) == manifest { continue }
            do {
                try ProfileAccess.write(manifest, to: file)
                EventLog.write(["event": "native-host-installed", "path": file.path])
            } catch {
                EventLog.write(["event": "native-host-install-failed", "path": file.path, "error": "\(error)"])
            }
        }
    }
}
