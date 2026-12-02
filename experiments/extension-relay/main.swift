// Sandboxed relay: WebSocket server on 127.0.0.1:47811 for the Pointsman Relay extension.
// Requests: write {"to":"<client id>","url":"..."} to <container>/Data/inbox.json. Log: <container>/Data/relay.log
import AppKit
import Network

let home = FileManager.default.homeDirectoryForCurrentUser
let logURL = home.appendingPathComponent("relay.log"), inbox = home.appendingPathComponent("inbox.json")
func log(_ s: String) {
    let line = "\(Date()) \(s)\n"
    if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(Data(line.utf8)) } else { try? Data(line.utf8).write(to: logURL) }
}
var clients: [String: NWConnection] = [:]
func send(_ c: NWConnection, _ obj: [String: String]) {
    let meta = NWProtocolWebSocket.Metadata(opcode: .text)
    let ctx = NWConnection.ContentContext(identifier: "msg", metadata: [meta])
    c.send(content: try! JSONSerialization.data(withJSONObject: obj), contentContext: ctx, isComplete: true, completion: .idempotent)
}
func receive(_ c: NWConnection) {
    c.receiveMessage { data, _, _, err in
        if let data, let m = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let id = m["hello"] as? String { clients[id] = c; log("hello \(id)") }
            if let u = m["opened"] as? String { log("opened \(u) by \(m["by"] ?? "")") }
        }
        if err == nil { receive(c) } else { log("closed \(err!)") }
    }
}
log("start sandboxed=\(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil)")
let params = NWParameters.tcp
params.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: 47811)
let listener = try! NWListener(using: params)
listener.stateUpdateHandler = { log("listener \($0)") }
listener.newConnectionHandler = { c in c.start(queue: .main); receive(c) }
listener.start(queue: .main)
Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
    guard let d = try? Data(contentsOf: inbox) else { return }
    try? FileManager.default.removeItem(at: inbox)
    guard let r = try? JSONSerialization.jsonObject(with: d) as? [String: String], let to = r["to"], let url = r["url"] else { log("bad request"); return }
    if let c = clients[to] { send(c, ["url": url]); log("sent \(url) to \(to)") } else { log("no client \(to); known: \(clients.keys.sorted())") }
}
NSApplication.shared.setActivationPolicy(.prohibited)
NSApplication.shared.run()
