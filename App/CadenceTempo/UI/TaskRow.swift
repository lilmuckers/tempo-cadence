import SwiftUI
import TempoCore

/// One task: tick box, title, and its due date, area and score.
struct TaskRow: View {
    @Environment(AppModel.self) private var model
    var scored: ScoredTask
    var showsScore = true

    private var task: TempoTask { scored.task }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                model.setDone(task, task.status != .done)
            } label: {
                Image(systemName: task.status == .done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.status == .done ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.status == .done ? "Un-tick" : "Tick off")

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .strikethrough(task.status == .done)
                    .foregroundStyle(task.status == .done ? .secondary : .primary)
                if let details {
                    Text(details).font(.caption).foregroundStyle(scored.score.overdue ? .red : .secondary)
                }
            }
            Spacer(minLength: 4)
            if task.pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary) }
            if showsScore, task.isOpen {
                Text("\(scored.score.value)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 5)
                    .background(scored.score.urgent ? Color.red.opacity(0.15) : Color.secondary.opacity(0.12), in: .capsule)
                    .help(scored.score.reason)
            }
        }
    }

    private var details: String? {
        var parts: [String] = []
        if let due = task.due { parts.append(DueFormat.text(due)) }
        if let area = model.area(task.areaID) { parts.append("#\(area.name)") }
        if let priority = task.priority { parts.append(priority.label) }
        if let r = task.recurrence { parts.append(r.summary) }
        if !scored.subtasks.isEmpty {
            parts.append("\(scored.subtasks.filter { $0.status == .done }.count)/\(scored.subtasks.count) subtasks")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

enum DueFormat {
    static func text(_ due: Due) -> String {
        let date = due.date()
        let cal = Calendar.current
        let day: String
        if cal.isDateInToday(date) { day = "Today" }
        else if cal.isDateInTomorrow(date) { day = "Tomorrow" }
        else if cal.isDateInYesterday(date) { day = "Yesterday" }
        else { day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
        return due.hasTime ? "\(day) \(date.formatted(date: .omitted, time: .shortened))" : day
    }
}
