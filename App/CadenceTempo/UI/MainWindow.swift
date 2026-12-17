import SwiftUI
import TempoCore

/// Sidebar (Today, Incoming, Upcoming, Done, Areas), the task list, and an inspector.
struct MainWindow: View {
    static let id = "main"

    enum Section: Hashable {
        case today, incoming, upcoming, done
        case area(UUID)
    }

    @Environment(AppModel.self) private var model
    @State private var section: Section? = .today
    @State private var selection: UUID?
    @State private var showInspector = true

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            TaskListView(section: section ?? .today, selection: $selection)
                .inspector(isPresented: $showInspector) {
                    if let task = model.tasks.first(where: { $0.id == selection }) {
                        TaskInspector(task: task)
                    } else {
                        ContentUnavailableView("No Selection", systemImage: "checklist")
                    }
                }
                .toolbar {
                    ToolbarItem {
                        Button { showInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.right") }
                    }
                }
        }
    }

    private var sidebar: some View {
        let lists = model.lists
        return List(selection: $section) {
            Label("Today", systemImage: "sun.max").badge(lists.today().filter(\.task.isOpen).count).tag(Section.today)
            Label("Incoming", systemImage: "tray").badge(model.incomingCount).tag(Section.incoming)
            Label("Upcoming", systemImage: "calendar").tag(Section.upcoming)
            Label("Done", systemImage: "checkmark.circle").tag(Section.done)
            if !model.areas.isEmpty {
                SwiftUI.Section("Areas") {
                    ForEach(model.areas) { area in
                        Label {
                            Text(area.name)
                        } icon: {
                            Circle().fill(Color(hex: area.color)).frame(width: 10, height: 10)
                        }
                        .badge(lists.list(.area, area: area.id).count)
                        .tag(Section.area(area.id))
                    }
                }
            }
        }
        .navigationTitle("Cadence Tempo")
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        #endif
    }
}

/// The tasks in one sidebar section, with Quick Add on top.
struct TaskListView: View {
    @Environment(AppModel.self) private var model
    var section: MainWindow.Section
    @Binding var selection: UUID?
    @State private var newTask = ""
    @State private var showStartDay = false

    var body: some View {
        let lists = model.lists
        let tasks = items(lists)
        VStack(spacing: 0) {
            TextField("New task — try “Call Sam friday !1 #Work”", text: $newTask)
                .textFieldStyle(.roundedBorder)
                .padding(10)
                .onSubmit {
                    model.quickAdd(newTask)
                    newTask = ""
                }
            if section == .today, !lists.hasStartedToday {
                HStack {
                    Label("Today is a proposal until you start the day.", systemImage: "sun.horizon")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Start the day") { showStartDay = true }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }
            let added = section == .today ? lists.addedSinceMorning() : []
            List(selection: $selection) {
                if section == .incoming, !model.suggestions.isEmpty {
                    SwiftUI.Section("Suggestions") {
                        ForEach(model.suggestions) { SuggestionRow(suggestion: $0) }
                    }
                }
                if added.isEmpty {
                    ForEach(tasks) { row($0, lists) }
                } else {
                    // The committed list first, under its own heading; later arrivals below it.
                    SwiftUI.Section("Today") {
                        ForEach(tasks) { row($0, lists) }
                    }
                    SwiftUI.Section("Added since morning") {
                        ForEach(added) { scored in
                            HStack {
                                TaskRow(scored: scored)
                                Button("Add to today") { model.setOnToday(scored.task, true) }.controlSize(.small)
                            }
                            .tag(scored.task.id)
                        }
                    }
                }
            }
            .overlay {
                if tasks.isEmpty, added.isEmpty, !(section == .incoming && !model.suggestions.isEmpty) {
                    ContentUnavailableView(emptyText, systemImage: "checkmark.circle")
                }
            }
        }
        .navigationTitle(title)
        .sheet(isPresented: $showStartDay) {
            StartDayView(onDone: { showStartDay = false })
                .frame(minHeight: 360)
        }
    }

    @ViewBuilder
    private func row(_ scored: ScoredTask, _ lists: TaskLists) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TaskRow(scored: scored)
            if section == .incoming {
                HStack {
                    Button("Add") { model.accept(scored.task) }
                    Button("Dismiss", role: .destructive) { model.dismiss(scored.task) }
                }
                .controlSize(.small)
            }
            ForEach(scored.subtasks) { sub in
                TaskRow(scored: ScoredTask(task: sub, score: lists.scorer.score(sub, now: lists.now)), showsScore: false)
                    .padding(.leading, 24)
            }
        }
        .tag(scored.task.id)
        .contextMenu {
            Button(scored.task.pinned ? "Unpin" : "Pin") { model.update(scored.task, TaskChange(pinned: !scored.task.pinned)) }
            if section == .today, lists.hasStartedToday {
                Button("Not today") { model.setOnToday(scored.task, false) }
            }
            Button("Delete", role: .destructive) { model.drop(scored.task) }
        }
    }

    private func items(_ lists: TaskLists) -> [ScoredTask] {
        switch section {
        case .today: lists.today()
        case .incoming: lists.list(.incoming)
        case .upcoming: lists.list(.upcoming)
        case .done: lists.doneToday()
        case .area(let id): lists.list(.area, area: id)
        }
    }

    private var title: String {
        switch section {
        case .today: "Today"
        case .incoming: "Incoming"
        case .upcoming: "Upcoming"
        case .done: "Done"
        case .area(let id): model.area(id)?.name ?? "Area"
        }
    }

    private var emptyText: String {
        switch section {
        case .incoming: "Nothing waiting"
        case .done: "Nothing ticked off yet today"
        default: "All clear"
        }
    }
}

/// An Apply/Dismiss card for a suggested change.
struct SuggestionRow: View {
    @Environment(AppModel.self) private var model
    var suggestion: Suggestion

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.tasks.first { $0.id == suggestion.taskID }?.title ?? "A task").font(.headline)
            Text(summary).font(.callout)
            Text("\(suggestion.reason) — \(suggestion.from)").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Apply") { model.apply(suggestion) }
                Button("Dismiss") { model.dismiss(suggestion) }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    private var summary: String {
        let c = suggestion.change
        var parts: [String] = []
        if let t = c.title { parts.append("Rename to “\(t)”") }
        if let d = c.due { parts.append("Due \(DueFormat.text(d))") }
        if c.clearDue { parts.append("Remove due date") }
        if let p = c.priority { parts.append("Priority \(p.label)") }
        if let a = c.areaID { parts.append("Move to #\(model.area(a)?.name ?? "area")") }
        if let s = c.subtasks, !s.isEmpty { parts.append("Split into: " + s.joined(separator: ", ")) }
        if let r = c.recurrence { parts.append("Repeat \(r.summary)") }
        return parts.isEmpty ? "Change details" : parts.joined(separator: "; ")
    }
}

/// Due date, priority with its reason, source, created, tags, links and metadata.
struct TaskInspector: View {
    @Environment(AppModel.self) private var model
    var task: TempoTask

    var body: some View {
        let score = model.lists.scorer.score(task, now: model.now)
        Form {
            SwiftUI.Section {
                Text(task.title).font(.headline)
                LabeledContent("Status", value: task.status.rawValue.capitalized)
                LabeledContent("Due", value: task.due.map(DueFormat.text) ?? "—")
                LabeledContent("Priority") {
                    VStack(alignment: .trailing) {
                        Text("\(score.value)\(score.urgent ? " · urgent" : "")")
                        if !score.reason.isEmpty { Text(score.reason).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                Picker("Explicit priority", selection: Binding(
                    get: { task.priority?.rawValue ?? 0 },
                    set: { model.update(task, $0 == 0 ? TaskChange(clearPriority: true) : TaskChange(priority: Priority(rawValue: $0))) }
                )) {
                    Text("None").tag(0)
                    ForEach(Priority.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
                if let r = task.recurrence { LabeledContent("Repeats", value: r.summary) }
                LabeledContent("Area", value: model.area(task.areaID)?.name ?? "—")
            }
            SwiftUI.Section("Origin") {
                LabeledContent("Source", value: task.source.rawValue.capitalized)
                if let ref = task.sourceRef { LabeledContent("Source ref", value: ref) }
                LabeledContent("Created", value: task.created.formatted(date: .abbreviated, time: .shortened))
                if let c = task.completed { LabeledContent("Completed", value: c.formatted(date: .abbreviated, time: .shortened)) }
            }
            if !task.tags.isEmpty {
                SwiftUI.Section("Tags") { Text(task.tags.map { "#\($0)" }.joined(separator: " ")) }
            }
            if !task.links.isEmpty {
                SwiftUI.Section("Links") {
                    ForEach(task.links, id: \.self) { link in
                        if let url = URL(string: link) { Link(link, destination: url) } else { Text(link) }
                    }
                }
            }
            let meta = task.meta.filter { !$0.key.hasPrefix("tempo.") }.sorted { $0.key < $1.key }
            if !meta.isEmpty {
                SwiftUI.Section("Metadata") {
                    ForEach(meta, id: \.key) { LabeledContent($0.key, value: $0.value) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

extension Color {
    /// `#RRGGBB`; grey if it doesn't parse.
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count == 6, let v = UInt32(s, radix: 16) else { self = .gray; return }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
