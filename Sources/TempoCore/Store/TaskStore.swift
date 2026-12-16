import Foundation

/// Tempo's own data in SQLite: tasks, areas and suggestions.
/// One actor owns the connection; observers get a signal after every change.
public actor TaskStore {
    public enum StoreError: LocalizedError, Equatable {
        case notFound(UUID)
        case subtaskTooDeep
        case emptyTitle

        public var errorDescription: String? {
            switch self {
            case .notFound(let id): "No task or suggestion with id \(id.uuidString)."
            case .subtaskTooDeep: "Subtasks are one level deep: a subtask can't have subtasks."
            case .emptyTitle: "A task needs a title."
            }
        }
    }

    private let db: SQLiteDatabase
    private let calendar: Calendar
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]

    /// Opens the store at `url`, creating it (and its folder) if needed.
    public init(url: URL, calendar: Calendar = .current) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try self.init(path: url.path, calendar: calendar)
    }

    /// A throwaway store, for tests and previews.
    public static func inMemory(calendar: Calendar = .current) throws -> TaskStore {
        try TaskStore(path: ":memory:", calendar: calendar)
    }

    private init(path: String, calendar: Calendar) throws {
        db = try SQLiteDatabase(path: path)
        self.calendar = calendar
        try Self.migrate(db)
    }

    /// `~/Library/Application Support/Tempo/tempo.sqlite` (the app container's on iOS).
    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tempo", isDirectory: true)
            .appendingPathComponent("tempo.sqlite")
    }

    // MARK: Observing

    /// Yields after every change (and once straight away), so views can reload.
    public func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        continuation.yield()
        return stream
    }

    private func removeObserver(_ id: UUID) { observers[id] = nil }

    private func changed() {
        for continuation in observers.values { continuation.yield() }
    }

    // MARK: Reading tasks

    /// Every task, dropped ones only when asked.
    public func tasks(includeDropped: Bool = false) throws -> [TempoTask] {
        let sql = "SELECT * FROM tasks" + (includeDropped ? "" : " WHERE status != 'dropped'") + " ORDER BY created"
        return try db.query(sql).map(Self.task(from:))
    }

    public func task(_ id: UUID) throws -> TempoTask? {
        try db.query("SELECT * FROM tasks WHERE id = ?", [.text(id.uuidString)]).first.map(Self.task(from:))
    }

    public func task(source: TaskSource, ref: String) throws -> TempoTask? {
        try db.query("SELECT * FROM tasks WHERE source = ? AND source_ref = ?", [.text(source.rawValue), .text(ref)])
            .first.map(Self.task(from:))
    }

    public func subtasks(of id: UUID) throws -> [TempoTask] {
        try db.query("SELECT * FROM tasks WHERE parent_id = ? AND status != 'dropped' ORDER BY created", [.text(id.uuidString)])
            .map(Self.task(from:))
    }

    // MARK: Writing tasks

    /// Adds a task. A subtask's parent must exist and not itself be a subtask.
    @discardableResult
    public func add(_ task: TempoTask) throws -> TempoTask {
        var task = task
        task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.title.isEmpty else { throw StoreError.emptyTitle }
        if let parentID = task.parentID {
            guard let parent = try self.task(parentID) else { throw StoreError.notFound(parentID) }
            guard parent.parentID == nil else { throw StoreError.subtaskTooDeep }
        }
        try write(task, insert: true)
        changed()
        return task
    }

    /// Applies a change. Subtasks named in the change are created under the task.
    @discardableResult
    public func update(_ id: UUID, _ change: TaskChange) throws -> TempoTask {
        let updated = try db.transaction { () throws -> TempoTask in
            guard var task = try self.task(id) else { throw StoreError.notFound(id) }
            change.apply(to: &task)
            try write(task, insert: false)
            for title in change.subtasks ?? [] where !title.trimmingCharacters(in: .whitespaces).isEmpty {
                guard task.parentID == nil else { throw StoreError.subtaskTooDeep }
                try write(TempoTask(title: title, areaID: task.areaID, parentID: task.id, source: task.source), insert: true)
            }
            return task
        }
        changed()
        return updated
    }

    /// Ticks or un-ticks. Ticking a recurring task creates its next occurrence as a new task;
    /// un-ticking it again removes that occurrence if it hasn't been touched.
    @discardableResult
    public func setDone(_ id: UUID, _ done: Bool, now: Date = Date()) throws -> (task: TempoTask, next: TempoTask?) {
        let result = try db.transaction { () throws -> (TempoTask, TempoTask?) in
            guard var task = try self.task(id) else { throw StoreError.notFound(id) }
            var next: TempoTask?
            if done, task.status != .done {
                task.status = .done
                task.completed = now
                task.incoming = false
                if let recurrence = task.recurrence, task.parentID == nil {
                    let from = task.due?.day(in: calendar) ?? DayDate(now, calendar: calendar)
                    var occurrence = task
                    occurrence.id = UUID()
                    occurrence.status = .open
                    occurrence.completed = nil
                    occurrence.created = now
                    occurrence.today = nil
                    occurrence.sourceRef = nil
                    occurrence.due = .day(recurrence.next(after: max(from, DayDate(now, calendar: calendar).adding(days: -1, calendar: calendar)), calendar: calendar))
                    if case .time(let t)? = task.due, case .day(let d)? = occurrence.due {
                        // Keep the time of day.
                        let hm = calendar.dateComponents([.hour, .minute], from: t)
                        occurrence.due = .time(calendar.date(bySettingHour: hm.hour!, minute: hm.minute!, second: 0, of: d.start(in: calendar))!)
                    }
                    occurrence.meta["tempo.previous"] = task.id.uuidString
                    task.meta["tempo.next"] = occurrence.id.uuidString
                    try write(occurrence, insert: true)
                    next = occurrence
                }
            } else if !done, task.status == .done {
                task.status = .open
                task.completed = nil
                if let nextID = task.meta["tempo.next"].flatMap(UUID.init(uuidString:)),
                   let occurrence = try self.task(nextID), occurrence.status == .open {
                    try db.execute("UPDATE tasks SET status = 'dropped' WHERE id = ?", [.text(nextID.uuidString)])
                }
                task.meta["tempo.next"] = nil
            }
            try write(task, insert: false)
            return (task, next)
        }
        changed()
        return result
    }

    /// Marks a task dropped (deleted, or gone from its source), with its subtasks.
    public func drop(_ id: UUID) throws {
        guard try task(id) != nil else { throw StoreError.notFound(id) }
        try db.execute("UPDATE tasks SET status = 'dropped' WHERE id = ? OR parent_id = ?", [.text(id.uuidString), .text(id.uuidString)])
        changed()
    }

    /// Incoming → the list.
    @discardableResult
    public func accept(_ id: UUID) throws -> TempoTask {
        guard var task = try task(id) else { throw StoreError.notFound(id) }
        task.incoming = false
        task.needsReview = false
        try write(task, insert: false)
        changed()
        return task
    }

    /// Start the day: commits tasks to the day's Today list (taking others off it) and records that
    /// the day has started, so an empty list stays empty instead of falling back to the proposal.
    public func startDay(_ ids: Set<UUID>, day: DayDate) throws {
        try db.transaction {
            try db.execute("UPDATE tasks SET today = NULL WHERE today = ?", [.text(day.stringValue)])
            for id in ids {
                try db.execute("UPDATE tasks SET today = ? WHERE id = ?", [.text(day.stringValue), .text(id.uuidString)])
            }
            try setSettingLocked(Self.dayStartedKey, day.stringValue)
        }
        changed()
    }

    /// Adds a task to (or takes it off) the Today list of a day that has started.
    public func setOnToday(_ id: UUID, _ on: Bool, day: DayDate) throws {
        guard try task(id) != nil else { throw StoreError.notFound(id) }
        try db.execute("UPDATE tasks SET today = ? WHERE id = ?", [on ? .text(day.stringValue) : .null, .text(id.uuidString)])
        changed()
    }

    /// The last day the user pressed Start the day.
    public func dayStarted() throws -> DayDate? {
        try setting(Self.dayStartedKey).flatMap { DayDate(string: $0) }
    }

    static let dayStartedKey = "today.started"

    // MARK: Settings

    /// A small key-value store for app state that belongs with the data (not per-device prefs).
    public func setting(_ key: String) throws -> String? {
        try db.query("SELECT value FROM settings WHERE key = ?", [.text(key)]).first?["value"]?.string
    }

    public func setSetting(_ key: String, _ value: String?) throws {
        try setSettingLocked(key, value)
        changed()
    }

    private func setSettingLocked(_ key: String, _ value: String?) throws {
        if let value {
            try db.execute("INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                           [.text(key), .text(value)])
        } else {
            try db.execute("DELETE FROM settings WHERE key = ?", [.text(key)])
        }
    }

    /// Adds or refreshes a task imported from another app, matched by source and source ref.
    /// A refresh updates what the source owns (title, due, links, the source's meta namespace)
    /// and leaves the user's own changes alone. Imports land in Incoming unless `autoAccept`.
    @discardableResult
    public func upsertImported(_ incoming: TempoTask, autoAccept: Bool) throws -> TempoTask {
        precondition(incoming.sourceRef != nil, "imports need a source ref")
        if var existing = try task(source: incoming.source, ref: incoming.sourceRef!) {
            existing.title = incoming.title
            existing.due = incoming.due
            existing.links = Array(Set(existing.links).union(incoming.links)).sorted()
            existing.needsReview = existing.needsReview || incoming.needsReview
            let namespace = incoming.source.rawValue + "."
            existing.meta = existing.meta.filter { !$0.key.hasPrefix(namespace) }
                .merging(incoming.meta.filter { $0.key.hasPrefix(namespace) }) { _, new in new }
            if incoming.status == .dropped, existing.status == .open { existing.status = .dropped }
            try write(existing, insert: false)
            changed()
            return existing
        }
        var task = incoming
        task.incoming = !autoAccept
        return try add(task)
    }

    // MARK: Areas

    public func areas() throws -> [Area] {
        try db.query("SELECT * FROM areas ORDER BY sort_order, name").map { row in
            Area(id: UUID(uuidString: row["id"]?.string ?? "") ?? UUID(), name: row["name"]?.string ?? "",
                 color: row["color"]?.string ?? "#8E8E93", rules: Self.decode(row["rules"]) ?? [],
                 sortOrder: row["sort_order"]?.int ?? 0)
        }
    }

    public func area(named name: String) throws -> Area? {
        try areas().first { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    @discardableResult
    public func save(_ area: Area) throws -> Area {
        try db.execute("""
            INSERT INTO areas (id, name, color, rules, sort_order) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET name = excluded.name, color = excluded.color,
                rules = excluded.rules, sort_order = excluded.sort_order
            """, [.text(area.id.uuidString), .text(area.name), .text(area.color), .text(Self.encode(area.rules)), .int(Int64(area.sortOrder))])
        changed()
        return area
    }

    /// Deletes an area; its tasks keep going, with no area.
    public func deleteArea(_ id: UUID) throws {
        try db.transaction {
            try db.execute("UPDATE tasks SET area_id = NULL WHERE area_id = ?", [.text(id.uuidString)])
            try db.execute("DELETE FROM areas WHERE id = ?", [.text(id.uuidString)])
        }
        changed()
    }

    // MARK: Suggestions

    public func suggestions() throws -> [Suggestion] {
        try db.query("SELECT * FROM suggestions ORDER BY created").compactMap { row in
            guard let id = row["id"]?.string.flatMap(UUID.init(uuidString:)),
                  let taskID = row["task_id"]?.string.flatMap(UUID.init(uuidString:)),
                  let change: TaskChange = Self.decode(row["change"]) else { return nil }
            return Suggestion(id: id, taskID: taskID, change: change, reason: row["reason"]?.string ?? "",
                              from: row["from_client"]?.string ?? "", created: row["created"]?.date ?? Date())
        }
    }

    @discardableResult
    public func add(_ suggestion: Suggestion) throws -> Suggestion {
        guard try task(suggestion.taskID) != nil else { throw StoreError.notFound(suggestion.taskID) }
        try db.execute("INSERT INTO suggestions (id, task_id, change, reason, from_client, created) VALUES (?, ?, ?, ?, ?, ?)",
                       [.text(suggestion.id.uuidString), .text(suggestion.taskID.uuidString), .text(Self.encode(suggestion.change)),
                        .text(suggestion.reason), .text(suggestion.from), .init(suggestion.created)])
        changed()
        return suggestion
    }

    /// Applies a suggestion to its task and removes it.
    @discardableResult
    public func apply(suggestion id: UUID) throws -> TempoTask {
        guard let suggestion = try suggestions().first(where: { $0.id == id }) else { throw StoreError.notFound(id) }
        let task = try update(suggestion.taskID, suggestion.change)
        try db.execute("DELETE FROM suggestions WHERE id = ?", [.text(id.uuidString)])
        changed()
        return task
    }

    public func dismiss(suggestion id: UUID) throws {
        try db.execute("DELETE FROM suggestions WHERE id = ?", [.text(id.uuidString)])
        changed()
    }

    // MARK: Rows

    private func write(_ t: TempoTask, insert: Bool) throws {
        let values: [SQLiteDatabase.Value] = [
            .text(t.title), .text(t.status.rawValue), .init(t.due?.stringValue), .init(t.areaID?.uuidString),
            .init(t.parentID?.uuidString), .init(t.created), .init(t.completed), .text(t.source.rawValue),
            .init(t.sourceRef), .init(t.needsReview), .init(t.incoming), .init(t.pinned), .init(t.priority?.rawValue),
            .init(t.recurrence?.description), .text(Self.encode(t.tags)), .text(Self.encode(t.meta)),
            .text(Self.encode(t.links)), .init(t.today?.stringValue), .init(t.createdBy), .text(t.id.uuidString),
        ]
        if insert {
            try db.execute("""
                INSERT INTO tasks (title, status, due, area_id, parent_id, created, completed, source, source_ref,
                    needs_review, incoming, pinned, priority, recurrence, tags, meta, links, today, created_by, id)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, values)
        } else {
            try db.execute("""
                UPDATE tasks SET title = ?, status = ?, due = ?, area_id = ?, parent_id = ?, created = ?, completed = ?,
                    source = ?, source_ref = ?, needs_review = ?, incoming = ?, pinned = ?, priority = ?, recurrence = ?,
                    tags = ?, meta = ?, links = ?, today = ?, created_by = ?
                WHERE id = ?
                """, values)
        }
    }

    private static func task(from row: SQLiteDatabase.Row) -> TempoTask {
        TempoTask(
            id: row["id"]?.string.flatMap(UUID.init(uuidString:)) ?? UUID(),
            title: row["title"]?.string ?? "",
            status: row["status"]?.string.flatMap(TaskStatus.init(rawValue:)) ?? .open,
            due: row["due"]?.string.flatMap { Due(string: $0) },
            areaID: row["area_id"]?.string.flatMap(UUID.init(uuidString:)),
            parentID: row["parent_id"]?.string.flatMap(UUID.init(uuidString:)),
            created: row["created"]?.date ?? Date(),
            completed: row["completed"]?.date,
            source: row["source"]?.string.flatMap(TaskSource.init(rawValue:)) ?? .typed,
            sourceRef: row["source_ref"]?.string,
            needsReview: row["needs_review"]?.bool ?? false,
            incoming: row["incoming"]?.bool ?? false,
            pinned: row["pinned"]?.bool ?? false,
            priority: row["priority"]?.int.flatMap(Priority.init(rawValue:)),
            recurrence: row["recurrence"]?.string.flatMap { Recurrence(string: $0) },
            tags: decode(row["tags"]) ?? [],
            meta: decode(row["meta"]) ?? [:],
            links: decode(row["links"]) ?? [],
            today: row["today"]?.string.flatMap { DayDate(string: $0) },
            createdBy: row["created_by"]?.string
        )
    }

    private static func encode<T: Encodable>(_ value: T) -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? String(decoding: e.encode(value), as: UTF8.self)) ?? "null"
    }

    private static func decode<T: Decodable>(_ value: SQLiteDatabase.Value?) -> T? {
        guard let s = value?.string else { return nil }
        return try? JSONDecoder().decode(T.self, from: Data(s.utf8))
    }

    // MARK: Schema

    private static func migrate(_ db: SQLiteDatabase) throws {
        if db.userVersion < 1 {
            try db.transaction {
                try db.execute("""
                    CREATE TABLE tasks (
                        id TEXT PRIMARY KEY,
                        title TEXT NOT NULL,
                        status TEXT NOT NULL DEFAULT 'open',
                        due TEXT,
                        area_id TEXT,
                        parent_id TEXT REFERENCES tasks(id),
                        created REAL NOT NULL,
                        completed REAL,
                        source TEXT NOT NULL DEFAULT 'typed',
                        source_ref TEXT,
                        needs_review INTEGER NOT NULL DEFAULT 0,
                        incoming INTEGER NOT NULL DEFAULT 0,
                        pinned INTEGER NOT NULL DEFAULT 0,
                        priority INTEGER,
                        recurrence TEXT,
                        tags TEXT NOT NULL DEFAULT '[]',
                        meta TEXT NOT NULL DEFAULT '{}',
                        links TEXT NOT NULL DEFAULT '[]',
                        today TEXT,
                        created_by TEXT
                    )
                    """)
                try db.execute("CREATE UNIQUE INDEX tasks_source_ref ON tasks(source, source_ref) WHERE source_ref IS NOT NULL")
                try db.execute("CREATE INDEX tasks_parent ON tasks(parent_id)")
                try db.execute("CREATE INDEX tasks_status ON tasks(status)")
                try db.execute("""
                    CREATE TABLE areas (
                        id TEXT PRIMARY KEY,
                        name TEXT NOT NULL,
                        color TEXT NOT NULL,
                        rules TEXT NOT NULL DEFAULT '[]',
                        sort_order INTEGER NOT NULL DEFAULT 0
                    )
                    """)
                try db.execute("""
                    CREATE TABLE suggestions (
                        id TEXT PRIMARY KEY,
                        task_id TEXT NOT NULL REFERENCES tasks(id),
                        change TEXT NOT NULL,
                        reason TEXT NOT NULL,
                        from_client TEXT NOT NULL,
                        created REAL NOT NULL
                    )
                    """)
            }
            db.userVersion = 1
        }
        if db.userVersion < 2 {
            try db.execute("CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
            db.userVersion = 2
        }
    }
}
