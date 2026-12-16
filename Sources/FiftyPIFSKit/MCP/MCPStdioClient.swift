#if os(macOS)
import Darwin
import Foundation

/// An MCP client that launches a server over stdio (e.g. `reprise-mcp`, `cadence-mcp`) and calls
/// its tools. Requests may overlap; replies are matched by id.
public final class MCPStdioClient: @unchecked Sendable {
    public enum ClientError: LocalizedError, Equatable {
        case exited
        case timedOut(String)
        case server(String)
        case tool(String)

        public var errorDescription: String? {
            switch self {
            case .exited: "The MCP server exited."
            case .timedOut(let method): "The MCP server didn't answer \(method)."
            case .server(let message): message
            case .tool(let message): message
            }
        }
    }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let lock = NSLock()
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<JSONValue, Error>] = [:]
    private var exited = false
    private let channel: LineChannel
    public private(set) var serverInfo: JSONValue = .null

    /// Launches `executable` (with `arguments`). Call `initialize` before anything else.
    public init(executable: URL, arguments: [String] = []) throws {
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // A write after the server exits fails instead of raising SIGPIPE.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        channel = LineChannel(readFD: output.fileHandleForReading.fileDescriptor,
                              writeFD: input.fileHandleForWriting.fileDescriptor)
        try process.run()
        Thread.detachNewThread { [weak self] in self?.readLoop() }
    }

    deinit { close() }

    public func close() {
        if process.isRunning { process.terminate() }
    }

    /// The MCP handshake. Returns the server's `initialize` result.
    @discardableResult
    public func initialize(clientName: String, clientVersion: String = "1.0") async throws -> JSONValue {
        let result = try await request("initialize", [
            "protocolVersion": .string(MCPServerSession.supportedVersions[0]),
            "capabilities": [:],
            "clientInfo": ["name": .string(clientName), "version": .string(clientVersion)],
        ])
        serverInfo = result
        channel.write(JSONRPC.notification("notifications/initialized").jsonString)
        return result
    }

    public func listTools() async throws -> [JSONValue] {
        try await request("tools/list")["tools"]?.arrayValue ?? []
    }

    /// Calls a tool. Returns `structuredContent` if the server sent it, else the text parsed as
    /// JSON if it is JSON, else the text as a string. Throws `.tool` when the tool reports an error.
    public func callTool(_ name: String, arguments: [String: JSONValue] = [:]) async throws -> JSONValue {
        let result = try await request("tools/call", ["name": .string(name), "arguments": .object(arguments)])
        let text = result["content"]?.arrayValue?.compactMap { $0["text"]?.stringValue }.joined(separator: "\n") ?? ""
        if result["isError"]?.boolValue == true { throw ClientError.tool(text) }
        if let structured = result["structuredContent"] { return structured }
        return JSONValue.parse(text) ?? .string(text)
    }

    public func request(_ method: String, _ params: JSONValue? = nil, timeout: TimeInterval = 30) async throws -> JSONValue {
        let id: Int = lock.withLock { defer { nextID += 1 }; return nextID }
        return try await withThrowingTaskGroup(of: JSONValue.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { continuation in
                    let gone = self.lock.withLock {
                        if self.exited { return true }
                        self.pending[id] = continuation
                        return false
                    }
                    if gone { continuation.resume(throwing: ClientError.exited); return }
                    let line = JSONRPC.request(id: .number(Double(id)), method: method, params: params).jsonString
                    if !self.channel.write(line) { self.fail(id, ClientError.exited) }
                }
            }
            group.addTask {
                try await Task.sleep(for: .seconds(timeout))
                self.fail(id, ClientError.timedOut(method))
                throw ClientError.timedOut(method)
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    private func fail(_ id: Int, _ error: Error) {
        let continuation = lock.withLock { pending.removeValue(forKey: id) }
        continuation?.resume(throwing: error)
    }

    private func readLoop() {
        while let line = channel.readLine() {
            guard let message = JSONValue.parse(line), let id = message["id"]?.intValue else { continue }
            let continuation = lock.withLock { pending.removeValue(forKey: id) }
            if let error = message["error"] {
                continuation?.resume(throwing: ClientError.server(error["message"]?.stringValue ?? "Unknown error"))
            } else {
                continuation?.resume(returning: message["result"] ?? .null)
            }
        }
        let waiting = lock.withLock {
            exited = true
            defer { pending.removeAll() }
            return Array(pending.values)
        }
        for continuation in waiting { continuation.resume(throwing: ClientError.exited) }
    }
}
#endif
