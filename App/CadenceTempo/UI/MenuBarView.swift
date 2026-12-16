#if os(macOS)
import SwiftUI
import TempoCore

/// The menu bar popover: New task, Today with progress, today's open tasks (up to 7),
/// Incoming, Done today, Open Tempo, Quick Add.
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
        let progress = lists.todayProgress
        let added = lists.addedSinceMorning()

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
                if lists.hasStartedToday {
                    Text("\(progress.done) of \(progress.total) done").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button("Start the day") { MacServices.shared.showStartDay() }
                        .controlSize(.small)
                }
            }
            ProgressView(value: Double(progress.done), total: Double(max(1, progress.total)))

            if open.isEmpty {
                Text("Nothing left for today.").foregroundStyle(.secondary).padding(.vertical, 4)
            } else {
                ForEach(open.prefix(7)) { TaskRow(scored: $0) }
                if open.count > 7 {
                    Button("\(open.count - 7) more…") { openMain() }.buttonStyle(.link).font(.caption)
                }
            }
            if !added.isEmpty {
                Text("\(added.count) added since morning")
                    .font(.caption).foregroundStyle(.secondary)
                    .help(added.map(\.task.title).joined(separator: "\n"))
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
                Button("Quick Add") { MacServices.shared.showQuickAdd() }
                    .help(Preferences.shared.quickAddHotKey.map { "Anywhere: \($0.display)" } ?? "")
                Spacer()
                SettingsLink { Image(systemName: "gearshape") }
                    .keyboardShortcut(",")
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
