import Foundation
import HaloKit
import os

/// The app's end of the local MCP server (F-24). `halo-mcp`, which the agent starts, connects to a Unix socket
/// in Halo's Application Support folder. The socket file is the owner's only (0600) and every connection's user
/// is checked against ours, so no other user, and no other machine, can reach it. No network port.
nonisolated final class AgentServer: @unchecked Sendable {
    static let shared = AgentServer()
    static let log = Logger(subsystem: "com.jakeflavin.halo", category: "agents")

    static var socketURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Halo", isDirectory: true)
            .appendingPathComponent("agent.sock")
    }

    private let queue = DispatchQueue(label: "com.jakeflavin.halo.agents")
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var clients: [Int32: Client] = [:]

    /// Turned on and off by Settings › Agents.
    func setRunning(_ running: Bool) {
        queue.async { [self] in running ? start() : stop() }
    }

    private func start() {
        guard listenFD < 0 else { return }
        let url = Self.socketURL
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(url.path)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(url.path.utf8CString)
        guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { close(fd); return }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            path.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(url.path, 0o600) == 0, listen(fd, 4) == 0 else {
            Self.log.error("socket setup failed: \(errno)")
            close(fd)
            return
        }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptClient() }
        source.resume()
        acceptSource = source
        Self.log.info("listening")
    }

    private func stop() {
        acceptSource?.cancel()
        acceptSource = nil
        if listenFD >= 0 { close(listenFD) }
        listenFD = -1
        for client in clients.values { client.close() }
        clients = [:]
        unlink(Self.socketURL.path)
    }

    private func acceptClient() {
        let fd = accept(listenFD, nil, nil)
        guard fd >= 0 else { return }
        // Same user only.
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            close(fd)
            return
        }
        let client = Client(fd: fd, queue: queue) { [weak self] fd in self?.clients[fd] = nil }
        clients[fd] = client
        client.start()
    }

    /// One agent connection: reads lines, answers each through its MCP session.
    final class Client: @unchecked Sendable {
        let fd: Int32
        private let queue: DispatchQueue
        private var source: DispatchSourceRead?
        private var buffer = Data()
        private var session = MCPSession(appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
        private let onClose: (Int32) -> Void
        private var closed = false

        init(fd: Int32, queue: DispatchQueue, onClose: @escaping (Int32) -> Void) {
            self.fd = fd
            self.queue = queue
            self.onClose = onClose
        }

        func start() {
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.readAvailable() }
            source.resume()
            self.source = source
        }

        private func readAvailable() {
            var chunk = [UInt8](repeating: 0, count: 65_536)
            let count = read(fd, &chunk, chunk.count)
            guard count > 0 else { close(); return }
            buffer.append(contentsOf: chunk[0..<count])
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex...newline)
                handle(line)
            }
        }

        private func handle(_ line: String) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            guard let message = JSON.parse(line) else {
                send(["jsonrpc": "2.0", "id": .null, "error": ["code": -32700, "message": "Parse error"]])
                return
            }
            switch session.handle(message) {
            case .none: break
            case .reply(let json): send(json)
            case .callTool(let id, let name, let arguments, let agent):
                Task { @MainActor [weak self] in
                    let result = await AgentBridge.run(name, arguments: arguments, agent: agent)
                    guard let connection = self else { return }
                    connection.queue.async { connection.send(MCPSession.reply(id: id, result: result)) }
                }
            }
        }

        private func send(_ json: JSON) {
            guard !closed else { return }
            var data = Data(json.line().utf8)
            data.append(0x0A)
            data.withUnsafeBytes { raw in
                var offset = 0
                while offset < raw.count {
                    let written = write(fd, raw.baseAddress! + offset, raw.count - offset)
                    if written > 0 { offset += written } else if errno == EAGAIN { usleep(1000) } else { break }
                }
            }
        }

        func close() {
            guard !closed else { return }
            closed = true
            source?.cancel()
            Darwin.close(fd)
            onClose(fd)
        }
    }
}
