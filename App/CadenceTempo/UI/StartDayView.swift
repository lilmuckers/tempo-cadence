import SwiftUI
import TempoCore

/// The morning proposal: everything due today plus urgent tasks. Untick what can wait, then
/// Start the day. The menu bar counts down against what's left ticked.
struct StartDayView: View {
    @Environment(AppModel.self) private var model
    var onDone: () -> Void = {}
    @State private var chosen: Set<UUID>?

    var body: some View {
        let proposal = model.lists.proposedToday()
        let selected = chosen ?? Set(proposal.map(\.id))
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Good \(greeting)").font(.title2.bold())
                Text(proposal.isEmpty
                     ? "Nothing is due or urgent today."
                     : "Here's what's due or urgent. Untick anything that can wait.")
                    .foregroundStyle(.secondary)
            }

            if !proposal.isEmpty {
                List {
                    ForEach(proposal) { scored in
                        Toggle(isOn: Binding(
                            get: { selected.contains(scored.id) },
                            set: { on in
                                var s = selected
                                if on { s.insert(scored.id) } else { s.remove(scored.id) }
                                chosen = s
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(scored.task.title)
                                Text(scored.score.reason.isEmpty ? "score \(scored.score.value)" : scored.score.reason)
                                    .font(.caption).foregroundStyle(scored.score.overdue ? .red : .secondary)
                            }
                        }
                        #if os(macOS)
                        .toggleStyle(.checkbox)
                        #endif
                    }
                }
                .frame(minHeight: 160)
            }

            HStack {
                Text("\(selected.count) for today").foregroundStyle(.secondary)
                Spacer()
                Button("Later") { onDone() }
                    .keyboardShortcut(.cancelAction)
                Button("Start the day") {
                    model.startDay(with: selected)
                    onDone()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(minWidth: 380)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: model.now) {
        case ..<12: "morning"
        case ..<18: "afternoon"
        default: "evening"
        }
    }
}
