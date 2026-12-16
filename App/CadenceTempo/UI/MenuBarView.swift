#if os(macOS)
import SwiftUI
import TempoCore

/// The menu bar popover: New task, Today with progress, today's open tasks (up to 7),
/// Incoming, Done today, Open Tempo.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var newTask = ""
    @State private var showDone = false

    var body: some View {
        let lists = model.lists
        let today = lists.today()
        let open = today.filter(\.task.isOpen)
        let done = lists.doneToday()
        let incoming = lists.list(.incoming)

        VStack(alignment: .leading, spacing: 10) {
            TextField("New task", text: $newTask)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    model.quickAdd(newTask)
                    newTask = ""
                }

            HStack {
                Text("Today").font(.headline)
                Spacer()
                Text("\(done.count) of \(open.count + done.count) done").font(.caption).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(done.count), total: Double(max(1, open.count + done.count)))

            if open.isEmpty {
                Text("Nothing left for today.").foregroundStyle(.secondary).padding(.vertical, 4)
            } else {
                ForEach(open.prefix(7)) { TaskRow(scored: $0) }
            }

            if !incoming.isEmpty {
                Divider()
                Button {
                    openMain()
                } label: {
                    Label("Incoming", systemImage: "tray")
                    Spacer()
                    Text("\(incoming.count)").monospacedDigit().foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if !done.isEmpty {
                Divider()
                DisclosureGroup("Done today (\(done.count))", isExpanded: $showDone) {
                    ForEach(done) { TaskRow(scored: $0, showsScore: false) }
                }
            }

            if let error = model.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
            }

            Divider()
            HStack {
                Button("Open Tempo") { openMain() }.keyboardShortcut("o")
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(12)
        .frame(width: 340)
    }

    private func openMain() {
        openWindow(id: MainWindow.id)
        NSApplication.shared.activate()
    }
}
#endif
