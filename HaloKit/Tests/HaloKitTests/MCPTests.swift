import Foundation
import Testing
@testable import HaloKit

struct MCPTests {
    private func reply(_ action: MCPSession.Action) -> JSON? {
        if case .reply(let json) = action { return json }
        return nil
    }

    @Test func initializeNegotiatesAndNamesAgent() {
        var session = MCPSession(appVersion: "1.0")
        let message = JSON.parse(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"claude-code","version":"2"}}}"#)!
        let out = reply(session.handle(message))
        #expect(out?["result"]?["protocolVersion"] == "2025-06-18")
        #expect(out?["result"]?["serverInfo"]?["name"] == "halo")
        #expect(session.agentName == "claude-code")
    }

    @Test func unknownVersionGetsNewest2025() {
        var session = MCPSession(appVersion: "1.0")
        let out = reply(session.handle(JSON.parse(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}"#)!))
        #expect(out?["result"]?["protocolVersion"] == "2025-11-25")
    }

    @Test func discoverAndUnsupportedMeta() {
        var session = MCPSession(appVersion: "1.0")
        let discover = reply(session.handle(JSON.parse(#"{"jsonrpc":"2.0","id":"d","method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientInfo":{"name":"Claude"}}}}"#)!))
        #expect(discover?["result"]?["supportedVersions"] != nil)
        #expect(session.agentName == "Claude")
        let bad = reply(session.handle(JSON.parse(#"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"1900-01-01"}}}"#)!))
        #expect(bad?["error"]?["code"] == .int(-32022))
    }

    @Test func notificationsGetNoReply() {
        var session = MCPSession(appVersion: "1.0")
        if case .none = session.handle(JSON.parse(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)!) {} else {
            Issue.record("expected no reply")
        }
    }

    @Test func toolsListAndCall() {
        var session = MCPSession(appVersion: "1.0")
        let list = reply(session.handle(JSON.parse(#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#)!))
        guard case .array(let tools)? = list?["result"]?["tools"] else { Issue.record("no tools"); return }
        #expect(tools.count == AgentTools.all.count)
        let call = session.handle(JSON.parse(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"take_snapshot","arguments":{}}}"#)!)
        guard case .callTool(let id, let name, _, _) = call else { Issue.record("expected a call"); return }
        #expect(id == .int(4) && name == "take_snapshot")
        let unknown = reply(session.handle(JSON.parse(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"nope"}}"#)!))
        #expect(unknown?["error"]?["code"] == .int(-32602))
    }

    @Test func resultEncodingIsOneLine() {
        let json = MCPSession.reply(id: 7, result: ToolResult([.text("a\nb"), .image(base64: "AAAA", mimeType: "image/jpeg")]))
        let line = json.line()
        #expect(!line.contains("\n"))
        #expect(JSON.parse(line) == json)
        #expect(json["result"]?["content"] != nil)
        #expect(json["id"] == .int(7))
    }

    @Test func activityPrunesAfterSevenDays() {
        let now = Date()
        let old = AgentActivity(date: now.addingTimeInterval(-8 * 86_400), agent: "a", action: "x", outcome: "Done")
        let new = AgentActivity(date: now.addingTimeInterval(-86_400), agent: "a", action: "y", outcome: "Done")
        #expect(AgentActivity.pruned([old, new], now: now) == [new])
    }

    @Test func recordingGrantLastsTenMinutes() {
        var grants = AgentGrants()
        let now = Date()
        #expect(!grants.recordingAllowed(for: "a", at: now))
        grants.allowRecording(for: "a", from: now)
        #expect(grants.recordingAllowed(for: "a", at: now.addingTimeInterval(9 * 60)))
        #expect(!grants.recordingAllowed(for: "a", at: now.addingTimeInterval(11 * 60)))
        #expect(!grants.recordingAllowed(for: "b", at: now))
    }
}
