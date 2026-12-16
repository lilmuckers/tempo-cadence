import Foundation

/// A grouping of tasks: Area, then task, then subtask.
public struct Area: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var name: String
    /// `#RRGGBB`.
    public var color: String
    /// Where imported tasks go, e.g. meetings with travelodge.co.uk attendees → Travelodge.
    public var rules: [AreaRule]
    public var sortOrder: Int

    public init(id: UUID = UUID(), name: String, color: String = "#8E8E93", rules: [AreaRule] = [], sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.color = color
        self.rules = rules
        self.sortOrder = sortOrder
    }
}

/// An import rule. Open question in the plan: whether calendar name and title keywords count too,
/// so the type is open to more cases.
public enum AreaRule: Hashable, Sendable, Codable {
    case attendeeDomain(String)
    case calendarName(String)
    case titleKeyword(String)
}
