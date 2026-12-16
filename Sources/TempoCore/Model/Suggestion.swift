import Foundation

/// A proposed change to a task, shown in Incoming for Apply or Dismiss. Comes from AI, or from an
/// MCP client changing a task it didn't create. AI never changes a task directly.
public struct Suggestion: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var taskID: UUID
    public var change: TaskChange
    public var reason: String
    /// Who suggested it: an MCP client name, or "AI".
    public var from: String
    public var created: Date

    public init(id: UUID = UUID(), taskID: UUID, change: TaskChange, reason: String, from: String, created: Date = Date()) {
        self.id = id
        self.taskID = taskID
        self.change = change
        self.reason = reason
        self.from = from
        self.created = created
    }
}

/// A partial update to a task. Nil leaves a field alone; the `clear…` flags empty optional fields.
public struct TaskChange: Hashable, Sendable, Codable {
    public var title: String?
    public var due: Due?
    public var clearDue: Bool
    public var areaID: UUID?
    public var clearArea: Bool
    public var priority: Priority?
    public var clearPriority: Bool
    public var pinned: Bool?
    public var tags: [String]?
    /// Keys to set; an empty value removes the key.
    public var meta: [String: String]?
    public var links: [String]?
    public var recurrence: Recurrence?
    public var clearRecurrence: Bool
    /// Subtasks to create under the task (AI's "split into subtasks").
    public var subtasks: [String]?

    public init(title: String? = nil, due: Due? = nil, clearDue: Bool = false, areaID: UUID? = nil,
                clearArea: Bool = false, priority: Priority? = nil, clearPriority: Bool = false,
                pinned: Bool? = nil, tags: [String]? = nil, meta: [String: String]? = nil,
                links: [String]? = nil, recurrence: Recurrence? = nil, clearRecurrence: Bool = false,
                subtasks: [String]? = nil) {
        self.title = title
        self.due = due
        self.clearDue = clearDue
        self.areaID = areaID
        self.clearArea = clearArea
        self.priority = priority
        self.clearPriority = clearPriority
        self.pinned = pinned
        self.tags = tags
        self.meta = meta
        self.links = links
        self.recurrence = recurrence
        self.clearRecurrence = clearRecurrence
        self.subtasks = subtasks
    }

    public var isEmpty: Bool { self == TaskChange() }

    /// Applies the field changes (not `subtasks`, which the store creates).
    public func apply(to task: inout TempoTask) {
        if let title, !title.isEmpty { task.title = title }
        if clearDue { task.due = nil } else if let due { task.due = due }
        if clearArea { task.areaID = nil } else if let areaID { task.areaID = areaID }
        if clearPriority { task.priority = nil } else if let priority { task.priority = priority }
        if let pinned { task.pinned = pinned }
        if let tags { task.tags = tags }
        if let meta {
            for (k, v) in meta { task.meta[k] = v.isEmpty ? nil : v }
        }
        if let links { task.links = links }
        if clearRecurrence { task.recurrence = nil } else if let recurrence { task.recurrence = recurrence }
    }
}
