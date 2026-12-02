// Sandboxed with only user-selected.read-write: given a browser data folder by the user (here via an open
// event, like a document), can it reach Chrome's SingletonSocket *through that folder* and open a URL in a
// chosen profile? Usage: open -a GrantedSocketProbe.app <browser data folder> --args <profileDir> <url>
// Log: ~/Library/Containers/dev.pointsman.grantedsocketprobe/Data/probe.log
import AppKit

func log(_ s: String) {
    let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("probe.log"), line = "\(Date()) \(s)\n"
    if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(Data(line.utf8)) } else { try? Data(line.utf8).write(to: u) }
}

func send(socketPath: String, profile: String, url: String) -> String {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0); defer { close(fd) }
    var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &addr.sun_path) { buf in path(socketPath).withUnsafeBytes { buf.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0.prefix(buf.count))) } }
    let rc = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    guard rc == 0 else { return "connect failed: \(String(cString: strerror(errno)))" }
    let argv = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "--profile-directory=\(profile)", url]
    let msg = Array(("START\0" + NSHomeDirectory() + "\0" + argv.joined(separator: "\0")).utf8)
    _ = msg.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    shutdown(fd, SHUT_WR)
    var buf = [UInt8](repeating: 0, count: 64); let n = read(fd, &buf, 64)
    return "reply: \(n > 0 ? String(decoding: buf[0..<n], as: UTF8.self) : "none")"
}
func path(_ s: String) -> ContiguousArray<CChar> { s.utf8CString }

final class D: NSObject, NSApplicationDelegate {
    func application(_ app: NSApplication, open urls: [URL]) {
        let a = CommandLine.arguments, profile = a.count > 1 ? a[1] : "Default", url = a.count > 2 ? a[2] : "https://example.com"
        for folder in urls {
            let ok = folder.startAccessingSecurityScopedResource()
            let link = folder.appendingPathComponent("SingletonSocket").path
            let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) ?? "?"
            log("folder=\(folder.path) scoped=\(ok) symlink->\(target)")
            log("via folder symlink: " + send(socketPath: link, profile: profile, url: url + "-viasymlink"))
            log("via resolved path: " + send(socketPath: target, profile: profile, url: url + "-viaresolved"))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }
    }
}
let d = D(); NSApplication.shared.delegate = d; NSApplication.shared.setActivationPolicy(.prohibited); NSApplication.shared.run()
