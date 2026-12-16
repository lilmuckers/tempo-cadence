import Foundation

/// Who the server is, as told to clients in `initialize`.
public struct MCPServerInfo: Sendable {
    public var name: String
    public var title: String
    public var version: String
    /// Shown to the model: what the server is for and how to use its tools.
    public var instructions: String

    public init(name: String, title: String, version: String, instructions: String) {
        self.name = name
        self.title = title
        self.version = version
        self.instructions = instructions
    }
}

/// Who is calling a tool.
public struct MCPCallContext: Sendable {
    public var clientName: String
    public var clientVersion: String?
    public init(clientName: String, clientVersion: String? = nil) {
        self.clientName = clientName
        self.clientVersion = clientVersion
    }
}

/// A tool's successful result.
public struct MCPToolOutput: Sendable, Equatable {
    public var text: String
    /// Returned as `structuredContent` (always an object, per the spec).
    public var structured: JSONValue?

    public init(text: String, structured: JSONValue? = nil) {
        self.text = text
        self.structured = structured
    }

    /// A JSON result: the model reads the text, clients that understand structured content get the object.
    public static func json(_ value: JSONValue) -> MCPToolOutput {
        let object: JSONValue = value.objectValue != nil ? value : ["result": value]
        return MCPToolOutput(text: value.jsonString, structured: object)
    }

    public static func json<T: Encodable>(encoding value: T) throws -> MCPToolOutput {
        .json(try JSONValue(encoding: value))
    }
}

/// What an MCP server session needs from the app: its identity, its tools, and how to run them.
public protocol MCPServerBackend: Sendable {
    var info: MCPServerInfo { get }
    func tools() async -> [MCPTool]
    /// Runs a tool. Throw `MCPToolError` for failures the model should see.
    func callTool(_ name: String, arguments: MCPArguments, context: MCPCallContext) async throws -> MCPToolOutput
}

/// One client connection speaking MCP (JSON-RPC 2.0, one message per line).
/// Transport-agnostic: feed it lines, write back what it returns.
public actor MCPServerSession {
    public static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    private let backend: MCPServerBackend
    public private(set) var context = MCPCallContext(clientName: "An assistant")
    public private(set) var protocolVersion = MCPServerSession.supportedVersions[0]
    public private(set) var initialized = false

    public init(backend: MCPServerBackend) {
        self.backend = backend
    }

    /// Handles one incoming line and returns the lines to send back (empty for notifications).
    public func handle(_ line: String) async -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard let message = JSONValue.parse(trimmed) else {
            return [JSONRPC.error(id: .null, code: JSONRPC.parseError, message: "Parse error").jsonString]
        }
        if case .array(let batch) = message {
            var out: [String] = []
            for item in batch { out += await handle(item.jsonString) }
            return out
        }
        guard case .object(let msg) = message, let method = msg["method"]?.stringValue else {
            // Responses to requests we never send, or junk: nothing to answer.
            if let id = message["id"], message["result"] == nil, message["error"] == nil {
                return [JSONRPC.error(id: id, code: JSONRPC.invalidRequest, message: "Invalid request").jsonString]
            }
            return []
        }
        let params = msg["params"] ?? [:]
        guard let id = msg["id"] else {
            handleNotification(method, params: params)
            return []
        }
        do {
            let result = try await handleRequest(method, params: params)
            return [JSONRPC.result(id: id, result).jsonString]
        } catch let error as RPCError {
            return [JSONRPC.error(id: id, code: error.code, message: error.message).jsonString]
        } catch {
            return [JSONRPC.error(id: id, code: JSONRPC.internalError, message: error.localizedDescription).jsonString]
        }
    }

    // MARK: Requests

    private struct RPCError: Error {
        var code: Int
        var message: String
    }

    private func handleRequest(_ method: String, params: JSONValue) async throws -> JSONValue {
        switch method {
        case "initialize":
            return initialize(params)
        case "ping":
            return [:]
        case "tools/list":
            return ["tools": .array(await backend.tools().map(\.definition))]
        case "tools/call":
            return await callTool(params)
        case "resources/list":
            return ["resources": []]
        case "resources/templates/list":
            return ["resourceTemplates": []]
        case "prompts/list":
            return ["prompts": []]
        case "logging/setLevel":
            return [:]
        default:
            throw RPCError(code: JSONRPC.methodNotFound, message: "Method not found: \(method)")
        }
    }

    private func initialize(_ params: JSONValue) -> JSONValue {
        let requested = params["protocolVersion"]?.stringValue ?? ""
        protocolVersion = Self.supportedVersions.contains(requested) ? requested : Self.supportedVersions[0]
        if let client = params["clientInfo"] {
            context = MCPCallContext(clientName: client["title"]?.stringValue ?? client["name"]?.stringValue ?? context.clientName,
                                     clientVersion: client["version"]?.stringValue)
        }
        let info = backend.info
        return [
            "protocolVersion": .string(protocolVersion),
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": .string(info.name), "title": .string(info.title), "version": .string(info.version)],
            "instructions": .string(info.instructions),
        ]
    }

    private func callTool(_ params: JSONValue) async -> JSONValue {
        guard let name = params["name"]?.stringValue else {
            return Self.errorResult("tools/call needs a tool name.")
        }
        let arguments = MCPArguments(params["arguments"]?.objectValue ?? [:])
        do {
            let output = try await backend.callTool(name, arguments: arguments, context: context)
            var result: [String: JSONValue] = ["content": [["type": "text", "text": .string(output.text)]], "isError": false]
            if let structured = output.structured { result["structuredContent"] = structured }
            return .object(result)
        } catch {
            return Self.errorResult(error.localizedDescription)
        }
    }

    static func errorResult(_ message: String) -> JSONValue {
        ["content": [["type": "text", "text": .string(message)]], "isError": true]
    }

    // MARK: Notifications

    private func handleNotification(_ method: String, params: JSONValue) {
        if method == "notifications/initialized" { initialized = true }
    }
}
