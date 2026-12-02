// Sandbox launch experiment: can a sandboxed app open a URL in a specific Chrome profile?
// Usage: open -n SandboxProbe.app --args <method> <url> <profileDir>
// Results go to ~/Library/Containers/dev.pointsman.sandboxprobe/Data/probe.log
import AppKit

let chrome = URL(fileURLWithPath: "/Applications/Google Chrome.app")
let a = CommandLine.arguments
let method = a.count > 1 ? a[1] : "", url = URL(string: a.count > 2 ? a[2] : "https://example.com")!, profile = a.count > 3 ? a[3] : "Default"
let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("probe.log")
func log(_ s: String) {
    let line = "\(Date()) \(method) \(s)\n"
    if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(Data(line.utf8)) } else { try? Data(line.utf8).write(to: logURL) }
}
log("sandboxed=\(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil) url=\(url) profile=\(profile)")
let args = ["--profile-directory=\(profile)", url.absoluteString]
let done = DispatchSemaphore(value: 0)
func finish(_ e: Error?) { log(e.map { "error: \($0)" } ?? "ok"); done.signal() }

switch method {
case "ws-openapp":          // A: NSWorkspace.openApplication + arguments
    let c = NSWorkspace.OpenConfiguration(); c.arguments = args
    NSWorkspace.shared.openApplication(at: chrome, configuration: c) { _, e in finish(e) }
case "ws-openapp-new":      // A2: same, new instance
    let c = NSWorkspace.OpenConfiguration(); c.arguments = args; c.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: chrome, configuration: c) { _, e in finish(e) }
case "ws-openurls":         // B: NSWorkspace.open(urls, withApplicationAt:) + arguments
    let c = NSWorkspace.OpenConfiguration(); c.arguments = ["--profile-directory=\(profile)"]
    NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: c) { _, e in finish(e) }
case "process-open":        // C: /usr/bin/open -na (what Pointsman does unsandboxed)
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-na", chrome.path, "--args"] + args
    do { try p.run(); p.waitUntilExit(); log("exit \(p.terminationStatus)"); done.signal() } catch { finish(error) }
case "process-exec":        // D: exec Chrome's binary directly (hands off to the running instance)
    let p = Process(); p.executableURL = chrome.appendingPathComponent("Contents/MacOS/Google Chrome"); p.arguments = args
    let err = Pipe(); p.standardError = err
    do { try p.run(); p.waitUntilExit()
        log("exit \(p.terminationStatus) stderr=\(String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.prefix(300) ?? "")"); done.signal()
    } catch { finish(error) }
default: finish(NSError(domain: "probe", code: 1, userInfo: [NSLocalizedDescriptionKey: "unknown method"]))
}
DispatchQueue.global().async { done.wait(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) } }
RunLoop.main.run()
