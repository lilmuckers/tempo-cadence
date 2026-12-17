import FiftyPIFSKit
import Foundation
import TempoCore

/// Runs one tool call against the store.
struct TempoToolRunner {
    let store: TaskStore
    let now: Date
    let calendar: Calendar
    /// The MCP client's name: who added a task, and whose changes apply directly.
    let client: String

    // MARK: Tools

    func listTasks(_ args: MCPArguments) async throws -> MCPToolOutput {
        let viewName = args.string("view") ?? "today"
        guard let view = TaskLists.View(rawValue: viewName) else {
            throw MCPToolError("Unknown view \(viewName). Use today, incoming, upcoming, done, area or all.", kind: .invalidArguments)
        }
        var areaID: UUID?
        if view == .area {
            areaID = try await resolveArea(try args.requiredString("area"))
        }
        let lists = try await lists()
        let areas = try await areaNames()
        var tasks = lists.list(view, area: areaID)
        if args.bool("include_done") == true, view != .done { tasks += lists.doneToday() }
        return try .json(encoding: TaskListDTO(
            view: view.rawValue, count: tasks.count, urgentCount: lists.urgentCount,
            dayStarted: lists.hasStartedToday, addedSinceMorning: view == .today ? lists.addedSinceMorning().count : nil,
            tasks: tasks.map { TaskDTO($0, areas: areas, calendar: calendar) }))
    }

    func listAreas() async throws -> MCPToolOutput {
        let lists = try await lists()
        let open = lists.list(.all)
        let areas = try await store.areas().map { area in
            AreaDTO(id: area.id.uuidString, name: area.name, color: area.color,
                    openTasks: open.filter { $0.task.areaID == area.id }.count)
        }
        return try .json(encoding: ["areas": areas])
    }

    func addTask(_ args: MCPArguments) async throws -> MCPToolOutput {
        let title = try args.requiredString("title")
        var task = TempoTask(title: title, created: now, source: .mcp, incoming: true, createdBy: client)
        var change = try await self.change(from: args)
        change.title = nil
        let subtasks = change.subtasks
        change.subtasks = nil
        change.apply(to: &task)
        if let parent = args.string("parent") {
            task.parentID = try uuid(parent)
            task.incoming = false // subtasks follow their parent
        }
        task.meta["mcp.client"] = client

        let saved: TempoTask
        if let ref = args.string("source_ref") {
            task.sourceRef = "\(client):\(ref)"
            saved = try await store.upsertImported(task, autoAccept: false)
        } else {
            saved = try await store.add(task)
        }
        if let subtasks, !subtasks.isEmpty {
            try await store.update(saved.id, TaskChange(subtasks: subtasks))
        }
        return try await taskResult(saved.id, note: saved.isInIncoming ? "Added to Incoming for the user to accept." : "Added.")
    }

    func updateTask(_ args: MCPArguments) async throws -> MCPToolOutput {
        let id = try uuid(try args.requiredString("id"))
        guard let task = try await store.task(id) else { throw MCPToolError("No task with id \(id.uuidString).", kind: .notFound) }
        let change = try await self.change(from: args)
        guard !change.isEmpty else { throw MCPToolError("Nothing to change: pass at least one field.", kind: .invalidArguments) }
        if task.createdBy == client {
            try await store.update(id, change)
            return try await taskResult(id, note: "Updated.")
        }
        let suggestion = try await store.add(Suggestion(taskID: id, change: change, reason: args.string("reason") ?? "Suggested by \(client)",
                                                        from: client, created: now))
        return .json(["applied": false, "suggestion_id": .string(suggestion.id.uuidString),
                      "note": "You didn't add this task, so the change is a suggestion in Incoming for the user to Apply or Dismiss."])
    }

    func completeTask(_ args: MCPArguments) async throws -> MCPToolOutput {
        let id = try uuid(try args.requiredString("id"))
        let done = args.bool("done") ?? true
        guard try await store.task(id) != nil else { throw MCPToolError("No task with id \(id.uuidString).", kind: .notFound) }
        let (_, next) = try await store.setDone(id, done, now: now)
        var note = done ? "Ticked off." : "Un-ticked."
        if let next, let due = next.due { note += " Next occurrence due \(due.stringValue) (id \(next.id.uuidString))." }
        return try await taskResult(id, note: note)
    }

    func suggest(_ args: MCPArguments) async throws -> MCPToolOutput {
        let id = try uuid(try args.requiredString("id"))
        let reason = try args.requiredString("reason")
        guard let object = args["change"]?.objectValue else { throw MCPToolError.missing("change") }
        let change = try await self.change(from: MCPArguments(object))
        guard !change.isEmpty else { throw MCPToolError("The change is empty.", kind: .invalidArguments) }
        let suggestion = try await store.add(Suggestion(taskID: id, change: change, reason: reason, from: client, created: now))
        return .json(["suggestion_id": .string(suggestion.id.uuidString), "note": "Shown in Incoming for the user to Apply or Dismiss."])
    }

    // MARK: Helpers

    private func lists() async throws -> TaskLists {
        TaskLists(tasks: try await store.tasks(), now: now, scorer: PriorityScorer(calendar: calendar),
                  dayStarted: try await store.dayStarted())
    }

    private func areaNames() async throws -> [UUID: String] {
        Dictionary(uniqueKeysWithValues: try await store.areas().map { ($0.id, $0.name) })
    }

    private func resolveArea(_ name: String) async throws -> UUID {
        guard let area = try await store.area(named: name) else {
            let known = try await store.areas().map(\.name)
            throw MCPToolError("No area called \(name). Areas: \(known.isEmpty ? "none yet" : known.joined(separator: ", ")).", kind: .notFound)
        }
        return area.id
    }

    private func uuid(_ s: String) throws -> UUID {
        guard let id = UUID(uuidString: s) else { throw MCPToolError("\(s) isn't a task id.", kind: .invalidArguments) }
        return id
    }

    private func taskResult(_ id: UUID, note: String) async throws -> MCPToolOutput {
        let lists = try await lists()
        let all = lists.list(.all) + lists.list(.incoming) + lists.doneToday()
        let areas = try await areaNames()
        var scored = all.first { $0.id == id }
        if scored == nil, let task = try await store.task(id) {
            scored = ScoredTask(task: task, score: lists.scorer.score(task, now: now))
        }
        guard let scored else { throw MCPToolError("No task with id \(id.uuidString).", kind: .notFound) }
        var json = try JSONValue(encoding: TaskDTO(scored, areas: areas, calendar: calendar))
        if case .object(var o) = json { o["note"] = .string(note); json = .object(o) }
        return .json(json)
    }

    /// Reads change fields (shared by add_task, update_task and suggest).
    private func change(from args: MCPArguments) async throws -> TaskChange {
        var c = TaskChange()
        c.title = args.string("title")
        if let raw = args["due"]?.stringValue {
            if raw.trimmingCharacters(in: .whitespaces).isEmpty { c.clearDue = true }
            else if let due = Due(string: raw, calendar: calendar) { c.due = due }
            else { throw MCPToolError("due must be an ISO 8601 date (2026-12-18) or date-time.", kind: .invalidArguments) }
        }
        if let raw = args["area"]?.stringValue {
            if raw.trimmingCharacters(in: .whitespaces).isEmpty { c.clearArea = true } else { c.areaID = try await resolveArea(raw) }
        }
        if let p = args.int("priority") {
            if p == 0 { c.clearPriority = true }
            else if let priority = Priority(rawValue: p) { c.priority = priority }
            else { throw MCPToolError("priority must be 1, 2 or 3 (0 clears it).", kind: .invalidArguments) }
        }
        c.pinned = args.bool("pinned")
        c.tags = try args.decode("tags", as: [String].self)
        if let meta = try args.decode("meta", as: [String: String].self) {
            if let bad = meta.keys.first(where: { !$0.contains(".") || $0.hasPrefix("tempo.") }) {
                throw MCPToolError("meta key \(bad) needs a namespace such as user. or mcp. (tempo.* is reserved).", kind: .invalidArguments)
            }
            c.meta = meta
        }
        if let links = try args.decode("links", as: [String].self) {
            if let bad = links.first(where: { FiftyPIFSLink($0) == nil }) {
                throw MCPToolError("\(bad) isn't a fiftypifs:// link.", kind: .invalidArguments)
            }
            c.links = links
        }
        if let raw = args["recurrence"]?.stringValue {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { c.clearRecurrence = true }
            else if let r = Recurrence(string: trimmed) ?? QuickAddParser(calendar: calendar).parse(trimmed, now: now).recurrence {
                c.recurrence = r
            } else {
                throw MCPToolError("recurrence must be daily, weekly:mon,fri, monthly:15 or like 'every friday'.", kind: .invalidArguments)
            }
        }
        c.subtasks = try args.decode("subtasks", as: [String].self)
        return c
    }
}

// MARK: Output shapes

struct TaskListDTO: Encodable {
    var view: String
    var count: Int
    var urgentCount: Int
    var dayStarted: Bool
    var addedSinceMorning: Int?
    var tasks: [TaskDTO]

    enum CodingKeys: String, CodingKey {
        case view, count, tasks
        case urgentCount = "urgent_count"
        case dayStarted = "day_started"
        case addedSinceMorning = "added_since_morning"
    }
}

struct AreaDTO: Encodable {
    var id: String
    var name: String
    var color: String
    var openTasks: Int

    enum CodingKeys: String, CodingKey {
        case id, name, color
        case openTasks = "open_tasks"
    }
}

struct TaskDTO: Encodable {
    struct Subtask: Encodable {
        var id: String
        var title: String
        var status: String
    }

    var id: String
    var title: String
    var status: String
    var due: String?
    var area: String?
    var priority: Int?
    var score: Int
    var reason: String
    var urgent: Bool
    var overdue: Bool
    var pinned: Bool
    var incoming: Bool
    var source: String
    var sourceRef: String?
    var recurrence: String?
    var tags: [String]
    var meta: [String: String]
    var links: [String]
    var created: Date
    var completed: Date?
    var subtasks: [Subtask]

    enum CodingKeys: String, CodingKey {
        case id, title, status, due, area, priority, score, reason, urgent, overdue, pinned, incoming, source
        case recurrence, tags, meta, links, created, completed, subtasks
        case sourceRef = "source_ref"
    }

    init(_ s: ScoredTask, areas: [UUID: String], calendar: Calendar) {
        let t = s.task
        id = t.id.uuidString
        title = t.title
        status = t.status.rawValue
        due = t.due?.stringValue
        area = t.areaID.flatMap { areas[$0] }
        priority = t.priority?.rawValue
        score = s.score.value
        reason = s.score.reason
        urgent = s.score.urgent
        overdue = s.score.overdue
        pinned = t.pinned
        incoming = t.isInIncoming
        source = t.source.rawValue
        sourceRef = t.sourceRef
        recurrence = t.recurrence?.description
        tags = t.tags
        meta = t.meta.filter { !$0.key.hasPrefix("tempo.") }
        links = t.links
        created = t.created
        completed = t.completed
        subtasks = s.subtasks.map { Subtask(id: $0.id.uuidString, title: $0.title, status: $0.status.rawValue) }
    }
}
