import FiftyPIFSKit
import Foundation
import Observation
import TempoCore
import TempoMCP

/// The app's state: a snapshot of the store, reloaded on every change and once a minute
/// (scores move with the clock).
@MainActor
@Observable
final class AppModel {
    let store: TaskStore
    private(set) var tasks: [TempoTask] = []
    private(set) var areas: [Area] = []
    private(set) var suggestions: [Suggestion] = []
    private(set) var dayStarted: DayDate?
    private(set) var now = Date()
    private(set) var lastError: String?

    @ObservationIgnored private var tasksObserver: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?
    #if os(macOS)
    @ObservationIgnored private var mcpServer: MCPSocketServer?
    #endif

    init(store: TaskStore) {
        self.store = store
        tasksObserver = Task { [weak self] in
            guard let changes = await self?.store.changes() else { return }
            for await _ in changes { await self?.reload() }
        }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                self?.now = Date()
            }
        }
        #if os(macOS)
        startMCP()
        #endif
    }

    /// The live store, or an in-memory one if it can't be opened (with the error shown).
    static func live() -> AppModel {
        do {
            return AppModel(store: try TaskStore(url: TaskStore.defaultURL))
        } catch {
            let model = AppModel(store: try! TaskStore.inMemory())
            model.lastError = "Couldn't open Tempo's database: \(error.localizedDescription). Changes won't be kept."
            return model
        }
    }

    // MARK: Lists

    var lists: TaskLists { TaskLists(tasks: tasks, now: now, dayStarted: dayStarted) }

    func area(_ id: UUID?) -> Area? { id.flatMap { id in areas.first { $0.id == id } } }

    /// Everything waiting for a decision: incoming tasks plus suggested changes. Sidebar and
    /// menu bar both show this number.
    var incomingCount: Int { lists.list(.incoming).count + suggestions.count }

    func suggestions(for task: UUID) -> [Suggestion] { suggestions.filter { $0.taskID == task } }

    // MARK: Actions

    /// Quick Add: parses dates, `!1`–`!3`, `#area` and "every …"; goes straight onto the list.
    func quickAdd(_ text: String) {
        let parsed = QuickAddParser().parse(text, now: Date())
        guard !parsed.title.isEmpty else { return }
        // Make sure a quick add is visible at once, whatever the clock tick says.
        now = Date()
        run {
            var areaID: UUID?
            if let name = parsed.areaName {
                if let existing = try await self.store.area(named: name) {
                    areaID = existing.id
                } else {
                    areaID = try await self.store.save(Area(name: name, sortOrder: self.areas.count)).id
                }
            }
            try await self.store.add(TempoTask(title: parsed.title, due: parsed.due, areaID: areaID,
                                               priority: parsed.priority, recurrence: parsed.recurrence))
        }
    }

    func setDone(_ task: TempoTask, _ done: Bool) {
        run { try await self.store.setDone(task.id, done) }
    }

    func accept(_ task: TempoTask) { run { try await self.store.accept(task.id) } }
    func dismiss(_ task: TempoTask) { run { try await self.store.drop(task.id) } }
    func drop(_ task: TempoTask) { run { try await self.store.drop(task.id) } }
    func update(_ task: TempoTask, _ change: TaskChange) { run { try await self.store.update(task.id, change) } }
    func apply(_ suggestion: Suggestion) { run { try await self.store.apply(suggestion: suggestion.id) } }
    func dismiss(_ suggestion: Suggestion) { run { try await self.store.dismiss(suggestion: suggestion.id) } }

    /// Start the day: commit the chosen tasks to today's list.
    func startDay(with ids: Set<UUID>) {
        run { try await self.store.startDay(ids, day: DayDate(Date())) }
    }

    /// Put a task on (or take it off) today's committed list.
    func setOnToday(_ task: TempoTask, _ on: Bool) {
        run { try await self.store.setOnToday(task.id, on, day: DayDate(Date())) }
    }

    func clearError() { lastError = nil }

    // MARK: Internals

    private func reload() async {
        do {
            let (t, a, s, d) = (try await store.tasks(), try await store.areas(), try await store.suggestions(), try await store.dayStarted())
            tasks = t
            areas = a
            suggestions = s
            dayStarted = d
            now = Date()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func run(_ body: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await body() } catch { lastError = error.localizedDescription }
        }
    }

    #if os(macOS)
    /// Serves MCP on the Unix socket `tempo-mcp` relays to.
    private func startMCP() {
        let store = self.store
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        let server = MCPSocketServer(path: TempoMCPEndpoint.socketPath) { TempoMCPBackend(store: store, version: version) }
        do {
            try server.start()
            mcpServer = server
        } catch {
            lastError = "Assistants can't reach Tempo: \(error.localizedDescription)"
        }
    }
    #endif
}
