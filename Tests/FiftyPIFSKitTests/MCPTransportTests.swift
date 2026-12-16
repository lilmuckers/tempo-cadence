#if os(macOS)
import Foundation
import Testing
@testable import FiftyPIFSKit

private struct PingBackend: MCPServerBackend {
    var info: MCPServerInfo { MCPServerInfo(name: "ping", title: "Ping", version: "1", instructions: "") }
    func tools() async -> [MCPTool] { [MCPTool(name: "pong", title: "Pong", description: "", effect: .read)] }
    func callTool(_ name: String, arguments: MCPArguments, context: MCPCallContext) async throws -> MCPToolOutput {
        .json(["pong": true, "client": .string(context.clientName)])
    }
}

struct MCPTransportTests {
    /// Unix socket server ↔ raw client over a real socket.
    @Test func socketServerServesSessions() async throws {
        let path = "/tmp/fpk-\(UUID().uuidString.prefix(8)).sock"
        let server = MCPSocketServer(path: path) { PingBackend() }
        try server.start()
        defer { server.stop() }

        let fd = try #require(UnixSocket.connect(path: path))
        let channel = LineChannel(socket: fd)
        defer { channel.close() }
        channel.write(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"sock"}}}"#)
        let first = try #require(channel.readLine().flatMap(JSONValue.parse))
        #expect(first["result"]?["serverInfo"]?["name"] == "ping")
        channel.write(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"pong"}}"#)
        let second = try #require(channel.readLine().flatMap(JSONValue.parse))
        #expect(second["result"]?["structuredContent"] == ["pong": true, "client": "sock"])
    }

    /// MCPStdioClient against a real child process speaking MCP (`cat` echoes requests back,
    /// which aren't valid replies, so use a tiny shell responder instead).
    @Test func stdioClientMatchesRepliesAndReportsExit() async throws {
        let script = #"while IFS= read -r l; do id=$(printf '%s' "$l" | sed -n 's/.*"id":\([0-9]*\).*/\1/p'); [ -n "$id" ] && printf '{"jsonrpc":"2.0","id":%s,"result":{"content":[{"type":"text","text":"{\\"ok\\":true}"}],"isError":false}}\n' "$id"; done"#
        let client = try MCPStdioClient(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", script])
        try await client.initialize(clientName: "test")
        let result = try await client.callTool("anything")
        #expect(result == ["ok": true])
        client.close()
        await #expect(throws: MCPStdioClient.ClientError.self) { try await client.callTool("after-exit", arguments: [:]) }
    }
}
#endif
