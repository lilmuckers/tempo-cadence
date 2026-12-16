import SwiftUI
import TempoCore

/// Quick Add: one field, plus a live line showing what the parser understood.
/// Enter adds; Tab adds and clears the field for the next one; Esc cancels.
struct QuickAddField: View {
    @Environment(AppModel.self) private var model
    var onDone: () -> Void = {}
    @State private var text = ""
    @State private var added = 0
    @FocusState private var focused: Bool

    var body: some View {
        let parsed = QuickAddParser().parse(text, now: model.now)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor).font(.title2)
                TextField("New task — “Call Sam friday !1 #Work”", text: $text)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { add(thenClose: true) }
                    .onKeyPress(.tab) {
                        add(thenClose: false)
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        onDone()
                        return .handled
                    }
            }
            HStack(spacing: 6) {
                if text.isEmpty {
                    Text(added > 0 ? "Added \(added). Keep going, or Esc to close." : "Enter adds · Tab adds another · Esc closes")
                } else {
                    ForEach(chips(parsed), id: \.self) { chip in
                        Text(chip).padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.15), in: .capsule)
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.leading, 34)
        }
        .padding(14)
        .onAppear { focused = true }
    }

    private func add(thenClose: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            model.quickAdd(trimmed)
            added += 1
            text = ""
        }
        if thenClose { onDone() }
    }

    private func chips(_ r: QuickAddResult) -> [String] {
        var chips = [r.title.isEmpty ? "(no title)" : r.title]
        if let due = r.due { chips.append(DueFormat.text(due)) }
        if let p = r.priority { chips.append(p.label) }
        if let a = r.areaName { chips.append(model.areas.contains { $0.name.caseInsensitiveCompare(a) == .orderedSame } ? "#\(a)" : "#\(a) (new)") }
        if let rec = r.recurrence { chips.append(rec.summary) }
        return chips
    }
}
