import Foundation

// halo-mcp: the small program an agent starts for Halo's MCP server (F-24). It connects to Halo's socket and passes
// lines both ways. If Halo isn't running it opens Halo in the background and tries again for a few seconds. If it
// still can't connect, it answers every request with a plain error so the agent can tell the person what to do.

let socketPath = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Halo/agent.sock").path
let unavailable = "Halo isn't running, or agents are off in Halo Settings › Agents."

func connectSocket() -> Int32? {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(socketPath.utf8CString)
    guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { close(fd); return nil }
    withUnsafeMutableBytes(of: &address.sun_path) { raw in
        bytes.withUnsafeBytes { raw.copyMemory(from: $0) }
    }
    let ok = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
        }
    }
    if ok { return fd }
    close(fd)
    return nil
}

func openHalo() {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    task.arguments = ["-g", "-b", "com.jakeflavin.halo"]
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    try? task.run()
    task.waitUntilExit()
}

func writeAll(_ fd: Int32, _ data: Data) -> Bool {
    data.withUnsafeBytes { buffer in
        var offset = 0
        while offset < buffer.count {
            let n = write(fd, buffer.baseAddress! + offset, buffer.count - offset)
            if n <= 0 { return false }
            offset += n
        }
        return true
    }
}

var fd = connectSocket()
if fd == nil {
    openHalo()
    let deadline = Date().addingTimeInterval(5)
    while fd == nil, Date() < deadline {
        usleep(200_000)
        fd = connectSocket()
    }
}

guard let fd else {
    // Answer each request with an error; notifications get no reply.
    while let line = readLine(strippingNewline: true) {
        guard let data = line.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = message["id"], !(id is NSNull) else { continue }
        let reply: [String: Any] = ["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": unavailable]]
        if let out = try? JSONSerialization.data(withJSONObject: reply) {
            FileHandle.standardOutput.write(out + Data([0x0A]))
        }
    }
    exit(0)
}

// Halo → agent on its own thread; agent → Halo here. Either side closing ends the program.
let reader = Thread {
    var buffer = [UInt8](repeating: 0, count: 65_536)
    while true {
        let n = read(fd, &buffer, buffer.count)
        if n <= 0 { exit(0) }
        if !writeAll(STDOUT_FILENO, Data(buffer[0..<n])) { exit(0) }
    }
}
reader.start()

var input = [UInt8](repeating: 0, count: 65_536)
while true {
    let n = read(STDIN_FILENO, &input, input.count)
    if n <= 0 { break }
    if !writeAll(fd, Data(input[0..<n])) { break }
}
shutdown(fd, SHUT_WR)
// Give Halo a moment to answer the last request before leaving.
usleep(500_000)
exit(0)
