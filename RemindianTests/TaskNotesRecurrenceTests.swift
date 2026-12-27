import XCTest
@testable import Remindian

/// TaskNotes repeats: `recurrence` becomes a native repeating reminder, and
/// checking one off logs the occurrence instead of closing the note for good.
final class TaskNotesRecurrenceTests: XCTestCase {

    private func day(_ s: String) -> Date { TaskNotesSource.parseFrontmatterDate(s)! }

    private func rule(_ rrule: String, due: String? = "2027-01-10") -> String? {
        RecurrenceConverter.obsidianRule(fromRRule: rrule, dueDate: due.map(day))
    }

    // MARK: - RRULE conversion

    func testConvertsSimpleRules() {
        XCTAssertEqual(rule("FREQ=DAILY"), "🔁 every day")
        XCTAssertEqual(rule("DTSTART:20261203;FREQ=DAILY;INTERVAL=2"), "🔁 every 2 days")
        XCTAssertEqual(rule("DTSTART:20270110;FREQ=MONTHLY;INTERVAL=3"), "🔁 every 3 months")
        XCTAssertEqual(rule("RRULE:FREQ=YEARLY"), "🔁 every year")
    }

    func testAcceptsDayRulesThatRestateTheDueDate() {
        // 2027-01-10 is a Sunday.
        XCTAssertEqual(rule("FREQ=WEEKLY;BYDAY=SU"), "🔁 every week")
        XCTAssertEqual(rule("FREQ=MONTHLY;BYMONTHDAY=10"), "🔁 every month")
        XCTAssertEqual(rule("FREQ=YEARLY;BYMONTH=1;BYMONTHDAY=10"), "🔁 every year")
    }

    func testRefusesRulesItWouldChange() {
        for r in ["FREQ=WEEKLY;BYDAY=MO,WE", "FREQ=WEEKLY;BYDAY=MO", "FREQ=MONTHLY;BYDAY=2SA",
                  "FREQ=MONTHLY;BYMONTHDAY=15", "FREQ=YEARLY;BYMONTHDAY=10", "FREQ=DAILY;UNTIL=20270101",
                  "FREQ=DAILY;COUNT=3", "FREQ=HOURLY", "INTERVAL=2", "FREQ=DAILY;INTERVAL=0", "nonsense"] {
            XCTAssertNil(rule(r), r)
        }
        XCTAssertNil(rule("FREQ=WEEKLY;BYDAY=SU", due: nil))
    }

    // MARK: - complete_instances

    func testAddsInstanceToEveryListShape() {
        let expected = "---\nstatus: open\ncomplete_instances:\n  - 2026-12-10\n  - 2027-01-10\n---\nBody\n- item"
        for list in ["complete_instances:\n  - 2026-12-10", "complete_instances: [2026-12-10]", "complete_instances: [\"2026-12-10\"]"] {
            XCTAssertEqual(TaskNotesSource.addingCompletedInstance("2027-01-10", to: "---\nstatus: open\n\(list)\n---\nBody\n- item"), expected)
        }
        XCTAssertEqual(TaskNotesSource.addingCompletedInstance("2027-01-10", to: expected), expected)
        let one = "---\nstatus: open\ncomplete_instances:\n  - 2027-01-10\n---\n"
        XCTAssertEqual(TaskNotesSource.addingCompletedInstance("2027-01-10", to: "---\nstatus: open\n---\n"), one)
        XCTAssertEqual(TaskNotesSource.addingCompletedInstance("2027-01-10", to: "---\nstatus: open\ncomplete_instances: []\n---\n"), one)
    }

    // MARK: - End to end (real files, simulated Reminders)

    private func makeVault(_ frontmatter: String) throws -> (URL, SyncConfiguration, URL) {
        let vault = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = vault.appendingPathComponent("Tasks")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let note = folder.appendingPathComponent("filters.md")
        try "---\ntitle: Clean filters\nstatus: open\npriority: normal\n\(frontmatter)\ntags:\n  - task\n---\n".write(to: note, atomically: true, encoding: .utf8)
        // Keep the note older than the sync so it doesn't look edited mid-sync.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: note.path)
        let config = SyncConfiguration()
        config.vaultPath = vault.path
        config.taskSourceType = .taskNotes
        config.taskNotesFolder = "Tasks"
        return (vault, config, note)
    }

    private func fileSource() -> TaskNotesSource {
        let source = TaskNotesSource()
        source.integrationMode = .fileBased
        return source
    }

    private func age(_ note: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: note.path)
    }

    func testCheckingOffLogsTheOccurrenceAndKeepsTheNoteOpen() async throws {
        let (vault, config, note) = try makeVault("due: 2027-01-10\nrecurrence: DTSTART:20270110;FREQ=MONTHLY")
        defer { try? FileManager.default.removeItem(at: vault) }
        let reminders = RollingReminders()
        let engine = SyncEngine(source: fileSource(), destination: reminders, syncState: SyncState())

        _ = await engine.performSync(config: config)
        XCTAssertEqual(reminders.tasks.count, 1)
        XCTAssertEqual(reminders.tasks.first?.recurrenceRule, "🔁 every month")

        for (done, next) in [("2027-01-10", "2027-02-10"), ("2027-02-10", "2027-03-10")] {
            reminders.checkOff(next: day(next))
            try age(note)
            let result = await engine.performSync(config: config)
            XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
            let text = try String(contentsOf: note, encoding: .utf8)
            XCTAssertTrue(text.contains("status: open"), text)
            XCTAssertTrue(text.contains("  - \(done)"), text)
            XCTAssertTrue(text.contains("due: \(next)"), text)
        }

        // Nothing left to do: the pair has settled, with no duplicates.
        try age(note)
        let before = try String(contentsOf: note, encoding: .utf8)
        let quiet = await engine.performSync(config: config)
        XCTAssertEqual(quiet.updated, 0)
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), before)
        XCTAssertEqual(reminders.tasks.filter { !$0.isCompleted }.count, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: note.deletingLastPathComponent().path).count, 1)
    }

    func testPostponingIsNotACompletion() async throws {
        let (vault, config, note) = try makeVault("due: 2027-01-10\nrecurrence: FREQ=MONTHLY")
        defer { try? FileManager.default.removeItem(at: vault) }
        let reminders = RollingReminders()
        let engine = SyncEngine(source: fileSource(), destination: reminders, syncState: SyncState())
        _ = await engine.performSync(config: config)
        reminders.tasks[0].dueDate = day("2027-01-12")
        try age(note)
        _ = await engine.performSync(config: config)
        XCTAssertFalse(try String(contentsOf: note, encoding: .utf8).contains("complete_instances"))
    }

    func testOneOffTaskStillCloses() async throws {
        let (vault, config, note) = try makeVault("due: 2027-01-10")
        defer { try? FileManager.default.removeItem(at: vault) }
        let reminders = RollingReminders()
        let engine = SyncEngine(source: fileSource(), destination: reminders, syncState: SyncState())
        _ = await engine.performSync(config: config)
        reminders.tasks[0].isCompleted = true
        reminders.tasks[0].completedDate = Date()
        try age(note)
        _ = await engine.performSync(config: config)
        XCTAssertTrue(try String(contentsOf: note, encoding: .utf8).contains("status: done"))
    }
}

/// Behaves like Apple Reminders: checking off a repeating reminder moves that
/// reminder to its next date and leaves a completed copy with a new identifier.
private final class RollingReminders: TaskDestination {
    let destinationName = "RollingReminders"
    var tasks: [SyncTask] = []

    func checkOff(next: Date) {
        let i = tasks.firstIndex { !$0.isCompleted }!
        let t = tasks[i]
        tasks.append(SyncTask(title: t.title, isCompleted: true, priority: t.priority, dueDate: t.dueDate, completedDate: Date(),
                              targetList: t.targetList, remindersId: UUID().uuidString, recurrenceRule: t.recurrenceRule))
        tasks[i].dueDate = next
    }

    private func stored(_ t: SyncTask, id: String, list: String?) -> SyncTask {
        SyncTask(title: t.title, isCompleted: t.isCompleted, priority: t.priority, dueDate: t.dueDate, completedDate: t.completedDate,
                 targetList: list, remindersId: id, url: URL(string: "obsidian://open"), recurrenceRule: t.recurrenceRule)
    }

    func requestAccess() async throws -> Bool { true }
    func fetchAllTasks() async throws -> [SyncTask] { tasks }
    func getAvailableLists() async -> [String] { ["Reminders"] }
    func createTask(from task: SyncTask, inList listName: String, config: SyncConfiguration) async throws -> String {
        let id = UUID().uuidString
        tasks.append(stored(task, id: id, list: listName))
        return id
    }
    func updateTask(withId id: String, from task: SyncTask, config: SyncConfiguration) async throws {
        guard let i = tasks.firstIndex(where: { $0.remindersId == id }) else { return }
        tasks[i] = stored(task, id: id, list: tasks[i].targetList)
    }
    func moveTask(withId id: String, toList listName: String) async throws {
        guard let i = tasks.firstIndex(where: { $0.remindersId == id }) else { return }
        tasks[i].targetList = listName
    }
    func deleteTask(withId id: String) async throws { tasks.removeAll { $0.remindersId == id } }
    func currentTask(withId id: String) async -> SyncTask? { tasks.first { $0.remindersId == id } }
    func refresh() {}
}
