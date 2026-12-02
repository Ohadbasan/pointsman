// Can a sandboxed app open a URL in a chosen Chrome profile by sending a command line to the running
// Chrome's SingletonSocket (what a second `chrome` process does)? Usage:
//   open -n SocketProbe-<variant>.app --args <socket path> <profileDir> <url>
// Log: ~/Library/Containers/dev.pointsman.socketprobe.<variant>/Data/probe.log
import Foundation

let a = CommandLine.arguments
let home = FileManager.default.homeDirectoryForCurrentUser
func log(_ s: String) {
    let u = home.appendingPathComponent("probe.log"), line = "\(Date()) \(s)\n"
    if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(Data(line.utf8)) } else { try? Data(line.utf8).write(to: u) }
}
guard a.count > 3 else { log("usage"); exit(2) }
let path = a[1], profile = a[2], url = a[3]
log("sandboxed=\(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil) socket=\(path)")
let fd = socket(AF_UNIX, SOCK_STREAM, 0)
var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
withUnsafeMutableBytes(of: &addr.sun_path) { buf in path.utf8CString.withUnsafeBytes { buf.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0.prefix(buf.count))) } }
let rc = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
guard rc == 0 else { log("connect failed: \(String(cString: strerror(errno)))"); exit(1) }
let argv = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "--profile-directory=\(profile)", url]
let msg = Array(("START\0" + NSHomeDirectory() + "\0" + argv.joined(separator: "\0")).utf8)
_ = msg.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
shutdown(fd, SHUT_WR)
var buf = [UInt8](repeating: 0, count: 64); let n = read(fd, &buf, 64)
log("reply: \(n > 0 ? String(decoding: buf[0..<n], as: UTF8.self) : "none (\(n))")")
