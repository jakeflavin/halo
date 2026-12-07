import Foundation

/// What a tool returns: text and images, or an error the agent can read (F-24).
public struct ToolResult: Equatable, Sendable {
    public enum Item: Equatable, Sendable {
        case text(String)
        /// Base64 JPEG or PNG.
        case image(base64: String, mimeType: String)
    }

    public var items: [Item]
    public var isError: Bool

    public init(_ items: [Item], isError: Bool = false) {
        self.items = items
        self.isError = isError
    }

    public static func text(_ text: String) -> ToolResult { ToolResult([.text(text)]) }
    public static func error(_ text: String) -> ToolResult { ToolResult([.text(text)], isError: true) }

    var json: JSON {
        let content: [JSON] = items.map {
            switch $0 {
            case .text(let text): ["type": "text", "text": .string(text)]
            case .image(let data, let mime): ["type": "image", "data": .string(data), "mimeType": .string(mime)]
            }
        }
        return ["resultType": "complete", "content": .array(content), "isError": .bool(isError)]
    }
}

/// One tool Halo offers an agent.
public struct AgentTool: Sendable {
    public var name: String
    public var description: String
    public var inputSchema: JSON
    /// Turns on the camera, mic or screen recording, so the person must Allow it first.
    public var asks: Bool

    var json: JSON {
        ["name": .string(name), "description": .string(description), "inputSchema": inputSchema]
    }
}

/// The tools (FEATURES.md F-24).
public enum AgentTools {
    static let noInput: JSON = ["type": "object", "properties": [:]]
    static let captureInput: JSON = [
        "type": "object",
        "properties": ["name": ["type": "string", "description": "File name or full path from list_captures."]],
        "required": ["name"],
    ]

    public static let all: [AgentTool] = [
        AgentTool(name: "list_captures", description: "Lists Halo's recent recordings and snapshots, newest first, with name, path, kind, date and length.", inputSchema: noInput, asks: false),
        AgentTool(name: "get_capture", description: "Gets one recording or snapshot: its path, length, transcript with times, and key pictures as images.", inputSchema: captureInput, asks: false),
        AgentTool(name: "get_latest_capture", description: "Like get_capture, for the newest recording or snapshot.", inputSchema: noInput, asks: false),
        AgentTool(name: "check_appearance", description: "Says how the person looks on camera right now: framing and light, as text. No image. Works only while the camera is on.", inputSchema: noInput, asks: false),
        AgentTool(name: "take_snapshot", description: "Takes a photo with the camera and returns it. The person is asked to Allow it first.", inputSchema: noInput, asks: true),
        AgentTool(name: "start_recording", description: "Starts recording the face (camera and mic) or the screen. The person is asked to Allow it first. Call stop_recording to finish.", inputSchema: [
            "type": "object",
            "properties": [
                "kind": ["type": "string", "enum": ["face", "screen"], "description": "face: a camera clip. screen: the whole screen."],
                "show_face": ["type": "boolean", "description": "Screen recordings only: show the face in a circle. Default true."],
                "microphone": ["type": "boolean", "description": "Record sound from the microphone. Default true."],
            ],
            "required": ["kind"],
        ], asks: true),
        AgentTool(name: "stop_recording", description: "Stops the recording that is running and returns where it was saved.", inputSchema: noInput, asks: false),
        AgentTool(name: "show_preview", description: "Opens the camera preview under the menu bar icon. The person is asked to Allow it first.", inputSchema: noInput, asks: true),
        AgentTool(name: "hide_preview", description: "Closes the camera preview.", inputSchema: noInput, asks: false),
    ]

    public static func named(_ name: String) -> AgentTool? { all.first { $0.name == name } }
}

/// One agent connection's MCP handling: lifecycle, tool listing and tool calls (JSON-RPC 2.0, one message per line).
/// Supports `initialize` (2025 versions) and `server/discover` (2026-07-28).
public struct MCPSession: Sendable {
    public static let supportedVersions = ["2026-07-28", "2025-11-25", "2025-06-18", "2025-03-26"]
    public static let instructions = "Halo is a camera app on this Mac. Reading captures and checking appearance work at once. Anything that turns on the camera, mic or screen recording shows an Allow prompt to the person, who may say no."

    /// The agent's name from its client info, shown in the Allow prompt and the activity list.
    public private(set) var agentName = "An agent"
    private let version: String

    public init(appVersion: String) {
        version = appVersion
    }

    public enum Action: Sendable {
        /// Send this line back.
        case reply(JSON)
        /// A notification: nothing to send.
        case none
        /// Run the tool, then send `reply(id:result:)`.
        case callTool(id: JSON, name: String, arguments: JSON, agent: String)
    }

    public mutating func handle(_ message: JSON) -> Action {
        guard case .object = message, let method = message["method"]?.string else {
            if message["id"] != nil, message["method"] == nil { return .none } // a response to us; we send no requests
            return .reply(Self.error(id: message["id"] ?? .null, code: -32600, message: "Invalid request"))
        }
        let id = message["id"]
        let params = message["params"] ?? [:]
        if let name = params["clientInfo"]?["name"]?.string ?? params["_meta"]?["io.modelcontextprotocol/clientInfo"]?["name"]?.string,
           !name.isEmpty {
            agentName = name
        }
        guard let id else { return .none } // notifications: initialized, cancelled
        if let requested = params["_meta"]?["io.modelcontextprotocol/protocolVersion"]?.string,
           !Self.supportedVersions.contains(requested) {
            return .reply(.object([
                "jsonrpc": "2.0", "id": id,
                "error": ["code": -32022, "message": "Unsupported protocol version",
                          "data": ["supported": .array(Self.supportedVersions.map { .string($0) }), "requested": .string(requested)]],
            ]))
        }

        switch method {
        case "initialize":
            let asked = params["protocolVersion"]?.string ?? "2025-06-18"
            let chosen = Self.supportedVersions.contains(asked) ? asked : "2025-11-25"
            return .reply(Self.result(id: id, [
                "protocolVersion": .string(chosen),
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "halo", "version": .string(version)],
                "instructions": .string(Self.instructions),
            ]))
        case "server/discover":
            return .reply(Self.result(id: id, [
                "resultType": "complete",
                "supportedVersions": .array(Self.supportedVersions.map { .string($0) }),
                "capabilities": ["tools": [:]],
                "_meta": ["io.modelcontextprotocol/serverInfo": ["name": "halo", "version": .string(version)]],
                "instructions": .string(Self.instructions),
            ]))
        case "ping":
            return .reply(Self.result(id: id, [:]))
        case "tools/list":
            return .reply(Self.result(id: id, ["resultType": "complete", "tools": .array(AgentTools.all.map(\.json))]))
        case "tools/call":
            guard let name = params["name"]?.string, AgentTools.named(name) != nil else {
                return .reply(Self.error(id: id, code: -32602, message: "Unknown tool"))
            }
            return .callTool(id: id, name: name, arguments: params["arguments"] ?? [:], agent: agentName)
        default:
            return .reply(Self.error(id: id, code: -32601, message: "Method not found"))
        }
    }

    public static func reply(id: JSON, result: ToolResult) -> JSON {
        Self.result(id: id, result.json)
    }

    static func result(id: JSON, _ result: JSON) -> JSON {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func error(id: JSON, code: Int, message: String) -> JSON {
        ["jsonrpc": "2.0", "id": id, "error": ["code": .int(code), "message": .string(message)]]
    }
}

/// One line in Settings › Agents (F-24), kept for `Tuning.agentActivityDays`.
public struct AgentActivity: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var date: Date
    public var agent: String
    public var action: String
    public var outcome: String

    public init(date: Date, agent: String, action: String, outcome: String) {
        self.date = date
        self.agent = agent
        self.action = action
        self.outcome = outcome
    }

    /// Drops entries older than the keep period.
    public static func pruned(_ entries: [AgentActivity], now: Date) -> [AgentActivity] {
        let cutoff = now.addingTimeInterval(-Double(Tuning.agentActivityDays) * 86_400)
        return entries.filter { $0.date >= cutoff }
    }
}

/// "Allow for 10 minutes" for recordings, per agent (F-24).
public struct AgentGrants: Sendable {
    private var until: [String: Date] = [:]

    public init() {}

    public mutating func allowRecording(for agent: String, from now: Date) {
        until[agent] = now.addingTimeInterval(Tuning.agentRecordingGrant)
    }

    public func recordingAllowed(for agent: String, at now: Date) -> Bool {
        (until[agent] ?? .distantPast) > now
    }
}
