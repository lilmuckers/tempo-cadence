import Foundation
import Testing
@testable import FiftyPIFSKit

private struct EchoBackend: MCPServerBackend {
    var info: MCPServerInfo { MCPServerInfo(name: "echo", title: "Echo", version: "1", instructions: "Echoes.") }
    func tools() async -> [MCPTool] {
        [MCPTool(name: "echo", title: "Echo", description: "Echo text", inputSchema: Schema.object(["text": Schema.string("t")], required: ["text"]), effect: .read)]
    }
    func callTool(_ name: String, arguments: MCPArguments, context: MCPCallContext) async throws -> MCPToolOutput {
        guard name == "echo" else { throw MCPToolError("Unknown tool: \(name)") }
        return .json(["text": .string(try arguments.requiredString("text")), "client": .string(context.clientName)])
    }
}

struct MCPServerSessionTests {
    func reply(_ session: MCPServerSession, _ line: String) async -> JSONValue? {
        await session.handle(line).first.flatMap(JSONValue.parse)
    }

    @Test func handshakeNegotiatesVersionAndRecordsClient() async {
        let s = MCPServerSession(backend: EchoBackend())
        let r = await reply(s, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","clientInfo":{"name":"claude-code"}}}"#)
        #expect(r?["result"]?["protocolVersion"] == "2024-11-05")
        #expect(r?["result"]?["serverInfo"]?["name"] == "echo")
        #expect(await s.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#).isEmpty)
        #expect(await s.initialized)
        let unknown = await reply(s, #"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#)
        #expect(unknown?["result"]?["protocolVersion"] == .string(MCPServerSession.supportedVersions[0]))
    }

    @Test func toolsListAndCall() async {
        let s = MCPServerSession(backend: EchoBackend())
        _ = await s.handle(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"t"}}}"#)
        let list = await reply(s, #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        #expect(list?["result"]?["tools"]?.arrayValue?.first?["annotations"]?["readOnlyHint"] == true)
        let call = await reply(s, #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"echo","arguments":{"text":"hi"}}}"#)
        #expect(call?["result"]?["isError"] == false)
        #expect(call?["result"]?["structuredContent"] == ["text": "hi", "client": "t"])
    }

    @Test func toolErrorsAreResultsNotProtocolErrors() async {
        let s = MCPServerSession(backend: EchoBackend())
        let missing = await reply(s, #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":{}}}"#)
        #expect(missing?["result"]?["isError"] == true)
        #expect(missing?["result"]?["content"]?.arrayValue?.first?["text"] == "Missing required argument: text")
    }

    @Test func protocolErrors() async {
        let s = MCPServerSession(backend: EchoBackend())
        #expect(await reply(s, "not json")?["error"]?["code"] == .number(Double(JSONRPC.parseError)))
        #expect(await reply(s, #"{"jsonrpc":"2.0","id":9,"method":"nope"}"#)?["error"]?["code"] == .number(Double(JSONRPC.methodNotFound)))
        #expect(await reply(s, #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#)?["result"] == [:])
    }
}

struct JSONValueTests {
    @Test func roundTripsAndIntegersStayIntegers() {
        let v: JSONValue = ["a": 1, "b": [true, nil, "x"], "c": 1.5]
        #expect(v.jsonString == #"{"a":1,"b":[true,null,"x"],"c":1.5}"#)
        #expect(JSONValue.parse(v.jsonString) == v)
    }

    @Test func iso8601AcceptsDatesAndDateTimes() {
        #expect(ISO8601.parse("2026-12-18") != nil)
        #expect(ISO8601.parse("2026-12-18T09:30:00Z") != nil)
        #expect(ISO8601.parse("2026-12-18T09:30:00.250+01:00") != nil)
        #expect(ISO8601.parse("next tuesday") == nil)
    }
}

struct FiftyPIFSLinkTests {
    @Test func parsesAndBuilds() throws {
        let link = try #require(FiftyPIFSLink("fiftypifs://reprise/meeting/abc-123?t=754"))
        #expect(link.app == .reprise && link.kind == "meeting" && link.id == "abc-123")
        #expect(link.query == [URLQueryItem(name: "t", value: "754")])
        #expect(FiftyPIFSLink(link.description) == link)
        #expect(FiftyPIFSLink("https://reprise/meeting/x") == nil)
        #expect(FiftyPIFSLink("fiftypifs://other/meeting/x") == nil)
        #expect(FiftyPIFSLink("fiftypifs://cadence/event") == nil)
    }
}
