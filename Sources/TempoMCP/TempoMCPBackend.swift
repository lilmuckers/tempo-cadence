import FiftyPIFSKit
import Foundation
import TempoCore

/// Where Tempo's MCP lives on this Mac.
public enum TempoMCPEndpoint {
    public static let bundleID = "com.fiftypifs.tempo"

    /// `~/Library/Application Support/Tempo/mcp.sock`.
    public static var socketPath: String {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tempo/mcp.sock").path
    }
}

/// Tempo's MCP tools, over a `TaskStore`. Runs inside the app (one per connection); the
/// `tempo-mcp` helper relays assistants to it.
public struct TempoMCPBackend: MCPServerBackend {
    public let store: TaskStore
    public let version: String
    public var now: @Sendable () -> Date
    public var calendar: Calendar

    public init(store: TaskStore, version: String = "0.1.0", calendar: Calendar = .current, now: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.version = version
        self.calendar = calendar
        self.now = now
    }

    public var info: MCPServerInfo {
        MCPServerInfo(name: "tempo", title: "Cadence Tempo", version: version, instructions: Self.instructions)
    }

    static let instructions = """
    Tempo is the user's to-do list on this Mac. It holds tasks they typed, tasks imported from Cadence \
    (calendar) and Cadence Reprise (meeting actions), and tasks added by assistants. Each open task has a \
    priority score (0-100) with a one-line reason; "urgent" means 70+ or overdue. list_tasks shows the \
    Today list, Incoming (tasks waiting for the user to Add or Dismiss), upcoming, done, an area, or all. \
    add_task puts a task in Incoming for the user to accept. update_task changes tasks you created \
    directly; for anyone else's task it becomes a suggestion the user can Apply or Dismiss (as does \
    suggest). complete_task ticks or un-ticks. Dates are ISO 8601 in the user's time zone.
    """

    public func tools() async -> [MCPTool] { TempoTools.all }

    public func callTool(_ name: String, arguments: MCPArguments, context: MCPCallContext) async throws -> MCPToolOutput {
        let runner = TempoToolRunner(store: store, now: now(), calendar: calendar, client: context.clientName)
        switch name {
        case "list_tasks": return try await runner.listTasks(arguments)
        case "list_areas": return try await runner.listAreas()
        case "add_task": return try await runner.addTask(arguments)
        case "update_task": return try await runner.updateTask(arguments)
        case "complete_task": return try await runner.completeTask(arguments)
        case "suggest": return try await runner.suggest(arguments)
        default: throw MCPToolError("Unknown tool: \(name)", kind: .notFound)
        }
    }
}
