import Foundation

/// A tool an MCP server offers.
public struct MCPTool: Sendable {
    /// How a tool affects the user's data; drives MCP's annotations and the app's approval policy.
    public enum Effect: Sendable {
        /// Only reads.
        case read
        /// Changes the app's own data, without asking (adding a task).
        case write
        /// Changes something the user should approve first (deleting, acting outside the app).
        case action
    }

    public var name: String
    public var title: String
    public var description: String
    public var inputSchema: JSONValue
    public var effect: Effect
    public var destructive: Bool

    public init(name: String, title: String, description: String, inputSchema: JSONValue = Schema.object(),
                effect: Effect, destructive: Bool = false) {
        self.name = name
        self.title = title
        self.description = description
        self.inputSchema = inputSchema
        self.effect = effect
        self.destructive = destructive
    }

    /// The tool as it appears in tools/list.
    public var definition: JSONValue {
        [
            "name": .string(name), "title": .string(title), "description": .string(description),
            "inputSchema": inputSchema,
            "annotations": [
                "title": .string(title),
                "readOnlyHint": .bool(effect == .read),
                "destructiveHint": .bool(destructive),
                "idempotentHint": .bool(effect == .read),
                "openWorldHint": false,
            ],
        ]
    }
}

/// JSON Schema builders for tool inputs.
public enum Schema {
    public static func object(_ properties: [String: JSONValue] = [:], required: [String] = []) -> JSONValue {
        ["type": "object", "properties": .object(properties), "required": .array(required.map { .string($0) })]
    }
    public static func string(_ description: String, enum values: [String]? = nil) -> JSONValue {
        var o: [String: JSONValue] = ["type": "string", "description": .string(description)]
        if let values { o["enum"] = .array(values.map { .string($0) }) }
        return .object(o)
    }
    public static func integer(_ description: String) -> JSONValue {
        ["type": "integer", "description": .string(description)]
    }
    public static func boolean(_ description: String) -> JSONValue {
        ["type": "boolean", "description": .string(description)]
    }
    public static func array(of items: JSONValue, _ description: String) -> JSONValue {
        ["type": "array", "items": items, "description": .string(description)]
    }
}

/// A tool failure the model should see (as a tool result with `isError`), not a protocol error.
public struct MCPToolError: LocalizedError, Sendable, Equatable {
    public enum Kind: Sendable { case failed, invalidArguments, notFound, denied }
    public var message: String
    public var kind: Kind
    public init(_ message: String, kind: Kind = .failed) {
        self.message = message
        self.kind = kind
    }
    public var errorDescription: String? { message }

    public static func missing(_ argument: String) -> MCPToolError {
        MCPToolError("Missing required argument: \(argument)", kind: .invalidArguments)
    }
}

/// Typed access to a tools/call `arguments` object.
public struct MCPArguments: Sendable {
    public var values: [String: JSONValue]
    public init(_ values: [String: JSONValue]) { self.values = values }

    public subscript(key: String) -> JSONValue? {
        guard let v = values[key], !v.isNull else { return nil }
        return v
    }

    public func string(_ key: String) -> String? {
        self[key]?.stringValue.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }
    public func requiredString(_ key: String) throws -> String {
        guard let s = string(key) else { throw MCPToolError.missing(key) }
        return s
    }
    public func int(_ key: String) -> Int? { self[key]?.intValue }
    public func bool(_ key: String) -> Bool? { self[key]?.boolValue }
    public func date(_ key: String) throws -> Date? {
        guard let s = string(key) else { return nil }
        guard let d = ISO8601.parse(s) else {
            throw MCPToolError("\(key) must be an ISO 8601 date (2026-12-18) or date-time.", kind: .invalidArguments)
        }
        return d
    }
    public func decode<T: Decodable>(_ key: String, as type: T.Type = T.self) throws -> T? {
        guard let v = self[key] else { return nil }
        do { return try v.decode(as: T.self) } catch {
            throw MCPToolError("\(key) has the wrong shape: \(error.localizedDescription)", kind: .invalidArguments)
        }
    }
}
