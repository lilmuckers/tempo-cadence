import FiftyPIFSKit
import Foundation

/// The tool catalog. `sync_pull`, `sync_push` and `resolve_link` join it with the ledger (milestone 2).
public enum TempoTools {
    static let taskID = Schema.string("A task id from list_tasks.")
    static let due = Schema.string("Due date: ISO 8601 date (2026-12-18) or date-time with a time only when one was given. Empty string clears it.")
    static let area = Schema.string("Area name (see list_areas). Empty string clears it.")
    static let priority = Schema.integer("Explicit priority: 1 (highest), 2 or 3. 0 clears it.")
    static let links = Schema.array(of: Schema.string("A fiftypifs:// link"), "Links to meetings, digests or other items, as fiftypifs:// URIs.")
    static let meta: JSONValue = ["type": "object", "additionalProperties": ["type": "string"],
                                  "description": "Namespaced key-values (user.*, mcp.*, cadence.*, reprise.*). An empty value removes a key."]
    static let tags = Schema.array(of: ["type": "string"], "Flat tags. Replaces the existing tags.")
    static let recurrence = Schema.string("How it repeats: daily, weekly:mon,fri, monthly:15, or 'every friday'. Empty string clears it.")

    static let changeProperties: [String: JSONValue] = [
        "title": Schema.string("New title."),
        "due": due, "area": area, "priority": priority,
        "pinned": Schema.boolean("Keep at the top of the list whatever its score."),
        "tags": tags, "meta": meta, "links": links, "recurrence": recurrence,
        "subtasks": Schema.array(of: ["type": "string"], "Titles of subtasks to add under the task (one level deep)."),
    ]

    public static let all: [MCPTool] = [
        MCPTool(name: "list_tasks", title: "List tasks",
                description: "Tasks with their priority score (0-100), the reason for it, and subtasks. Views: today (the committed Today list, or the proposal if the user hasn't started the day), incoming (waiting for Add or Dismiss), upcoming (by due date), done (ticked today), area (one area; pass area), all (every open task on the list).",
                inputSchema: Schema.object([
                    "view": Schema.string("Which list. Default today.", enum: ["today", "incoming", "upcoming", "done", "area", "all"]),
                    "area": Schema.string("Area name, for view = area."),
                    "include_done": Schema.boolean("Also return tasks ticked today. Default false."),
                ]), effect: .read),
        MCPTool(name: "list_areas", title: "List areas",
                description: "The user's areas (groups of tasks), with how many open tasks each has.",
                effect: .read),
        MCPTool(name: "add_task", title: "Add task",
                description: "Adds a task to Incoming, where the user Adds or Dismisses it. Pass source_ref (your own id for the item) to make repeated calls update the same task instead of adding duplicates.",
                inputSchema: Schema.object([
                    "title": Schema.string("What to do, as a clear next action."),
                    "due": due, "area": area, "priority": priority, "links": links, "meta": meta, "tags": tags,
                    "recurrence": recurrence,
                    "parent": Schema.string("Make this a subtask of the task with this id (one level deep)."),
                    "source_ref": Schema.string("Your own stable id for this item, for de-duplication."),
                ], required: ["title"]), effect: .write),
        MCPTool(name: "update_task", title: "Update task",
                description: "Changes a task. Applies directly to tasks you added; for any other task it becomes a suggestion the user Applies or Dismisses in Incoming. The result says which.",
                inputSchema: Schema.object(changeProperties.merging(["id": taskID, "reason": Schema.string("Why, shown with a suggestion.")]) { a, _ in a },
                                           required: ["id"]), effect: .write),
        MCPTool(name: "complete_task", title: "Complete task",
                description: "Ticks a task off (done = true) or un-ticks it (done = false). Ticking a recurring task creates its next occurrence.",
                inputSchema: Schema.object(["id": taskID, "done": Schema.boolean("True to tick, false to un-tick. Default true.")],
                                           required: ["id"]), effect: .write),
        MCPTool(name: "suggest", title: "Suggest a change",
                description: "Proposes a change to a task (reword, split into subtasks, area, due date, priority) for the user to Apply or Dismiss in Incoming. Never changes the task itself.",
                inputSchema: Schema.object([
                    "id": taskID,
                    "change": Schema.object(changeProperties),
                    "reason": Schema.string("One line on why, shown to the user."),
                ], required: ["id", "change", "reason"]), effect: .write),
    ]
}
