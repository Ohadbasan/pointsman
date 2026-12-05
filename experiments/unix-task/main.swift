// Usage: open -n Probe.app --args <method> <app path> <url> <profileDir>
import AppKit
let a = CommandLine.arguments
let method = a[1], app = URL(fileURLWithPath: a[2]), url = URL(string: a[3])!, profile = a[4]
let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("probe.log")
func log(_ s: String) {
    let line = "\(Date()) \(method) \(s)\n"
    if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(Data(line.utf8)) } else { try? Data(line.utf8).write(to: logURL) }
}
log("sandboxed=\(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil)")
let done = DispatchSemaphore(value: 0)
func finish(_ e: Error?) { log(e.map { "error: \($0)" } ?? "ok"); done.signal() }
let c = NSWorkspace.OpenConfiguration()
switch method {
case "openapp-new": c.arguments = ["--profile-directory=\(profile)", url.absoluteString]; c.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: app, configuration: c) { _, e in finish(e) }
case "openurls-new": c.arguments = ["--profile-directory=\(profile)"]; c.createsNewApplicationInstance = true
    NSWorkspace.shared.open([url], withApplicationAt: app, configuration: c) { _, e in finish(e) }
case "openurls": c.arguments = ["--profile-directory=\(profile)"]
    NSWorkspace.shared.open([url], withApplicationAt: app, configuration: c) { _, e in finish(e) }
case "openapp": c.arguments = ["--profile-directory=\(profile)", url.absoluteString]
    NSWorkspace.shared.openApplication(at: app, configuration: c) { _, e in finish(e) }
case "ws-legacy":
    do { _ = try NSWorkspace.shared.launchApplication(at: app, options: [.newInstance], configuration: [.arguments: ["--profile-directory=\(profile)", url.absoluteString]]); finish(nil) } catch { finish(error) }
case "ls-openurlspec":
    let spec = [url as CFURL] as CFArray
    var ls = LSLaunchURLSpec(appURL: Unmanaged.passUnretained(app as CFURL), itemURLs: Unmanaged.passUnretained(spec), passThruParams: nil, launchFlags: [.newInstance], asyncRefCon: nil)
    log("status \(LSOpenFromURLSpec(&ls, nil))"); finish(nil)
case "unixtask":
    do {
        let dir = try FileManager.default.url(for: .applicationScriptsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        log("scripts dir \(dir.path)")
        let t = try NSUserUnixTask(url: dir.appendingPathComponent("open.sh"))
        t.execute(withArguments: ["-na", app.path, "--args", "--profile-directory=\(profile)", url.absoluteString]) { e in finish(e) }
    } catch { finish(error) }
case "write-scripts":
    do {
        let dir = try FileManager.default.url(for: .applicationScriptsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: dir.appendingPathComponent("probe-write.sh")); finish(nil)
    } catch { finish(error) }
default: finish(NSError(domain: "probe", code: 1))
}
DispatchQueue.global().async { done.wait(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) } }
RunLoop.main.run()
