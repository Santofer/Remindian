import XCTest
@testable import Remindian

/// TaskNotes repeats: `recurrence` becomes a native repeating reminder, and
/// checking one off logs the occurrence instead of closing the note for good.
final class TaskNotesRecurrenceTests: XCTestCase {

    private func day(_ s: String) -> Date { TaskNotesSource.parseFrontmatterDate(s)! }

    private func text(_ rrule: String) -> String? { RepeatRule(rrule: rrule)?.text }

    // MARK: - Rules

    func testPlainRulesReadLikeObsidianTasks() {
        XCTAssertEqual(text("FREQ=DAILY"), "🔁 every day")
        XCTAssertEqual(text("DTSTART:20261203;FREQ=DAILY;INTERVAL=2"), "🔁 every 2 days")
        XCTAssertEqual(text("DTSTART:20270110;FREQ=MONTHLY;INTERVAL=3"), "🔁 every 3 months")
        XCTAssertEqual(text("RRULE:FREQ=YEARLY"), "🔁 every year")
        XCTAssertEqual(text("DTSTART:20270110;FREQ=DAILY;INTERVAL=2;UNTIL=20270201"), "🔁 every 2 days until 2027-02-01")
        XCTAssertEqual(text("FREQ=DAILY;UNTIL=20270201T170000Z"), "🔁 every day until 2027-02-01")
    }

    /// Dates as Apple Reminders really moved a reminder with each rule (macOS 15.7).
    /// COUNT is turned into an end date, so counting must land on the same days.
    func testEveryKindOfRuleMatchesReminders() throws {
        let cases: [(start: String, rrule: String, dates: [String])] = [
            ("20270104", "FREQ=WEEKLY;BYDAY=MO,WE", ["20270106", "20270111", "20270113", "20270118"]),
            ("20270104", "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE", ["20270106", "20270118", "20270120", "20270201"]),
            ("20270108", "FREQ=DAILY;BYDAY=MO,TU,WE,TH,FR", ["20270111", "20270112", "20270113", "20270114"]),
            ("20270109", "FREQ=MONTHLY;BYDAY=2SA", ["20270213", "20270313", "20270410", "20270508"]),
            ("20270109", "FREQ=MONTHLY;BYDAY=SA;BYSETPOS=2", ["20270213", "20270313", "20270410", "20270508"]),
            ("20270129", "FREQ=MONTHLY;BYDAY=-1FR", ["20270226", "20270326", "20270430", "20270528"]),
            ("20270101", "FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=1", ["20270201", "20270301", "20270401", "20270503"]),
            ("20270101", "FREQ=MONTHLY;BYMONTHDAY=1,15", ["20270115", "20270201", "20270215", "20270301"]),
            ("20270131", "FREQ=MONTHLY;BYMONTHDAY=-1", ["20270228", "20270331", "20270430", "20270531"]),
            ("20270131", "FREQ=MONTHLY;BYMONTHDAY=31", ["20270331", "20270531", "20270731", "20270831"]),
            ("20270109", "FREQ=MONTHLY;INTERVAL=3;BYDAY=2SA", ["20270410", "20270710", "20271009", "20280108"]),
            ("20270509", "FREQ=YEARLY;BYMONTH=5;BYDAY=2SU", ["20280514", "20290513", "20300512", "20310511"]),
            ("20270110", "FREQ=YEARLY;BYMONTH=1,7;BYMONTHDAY=10", ["20270710", "20280110", "20280710", "20290110"]),
            ("20261113", "FREQ=MONTHLY;BYDAY=FR;BYMONTHDAY=13", ["20270813", "20281013", "20290413", "20290713"]),
            ("20270104", "FREQ=DAILY;INTERVAL=2;BYDAY=MO,TU,WE,TH,FR", ["20270106", "20270108", "20270112", "20270114"]),
            ("20270104", "FREQ=MONTHLY;BYMONTH=1,2;BYDAY=1MO", ["20270201", "20280103", "20280207", "20290101"]),
        ]
        for c in cases {
            for (i, date) in ([c.start] + c.dates).enumerated() {
                let counted = try XCTUnwrap(RepeatRule(rrule: "DTSTART:\(c.start);\(c.rrule);COUNT=\(i + 1)"), c.rrule)
                XCTAssertEqual(counted.lastDay, date, "\(c.rrule) ×\(i + 1)")
            }
            // Vault → Reminders → vault gives the same rule back.
            let rule = try XCTUnwrap(RepeatRule(rrule: "\(c.rrule);UNTIL=20300101"))
            XCTAssertEqual(RepeatRule(rule: rule.eventKitRule, due: nil), rule, c.rrule)
            XCTAssertEqual(RepeatRule(rrule: rule.rrule), rule, c.rrule)
        }
    }

    func testMonthEndsKeepTheirDay() {
        // Not clamped to the 28th for good after the first February.
        XCTAssertEqual(RepeatRule(rrule: "DTSTART:20270131;FREQ=MONTHLY")?.rrule, "FREQ=MONTHLY;BYMONTHDAY=31")
        XCTAssertEqual(RepeatRule(rrule: "DTSTART:20280229;FREQ=YEARLY")?.rrule, "FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=29")
        XCTAssertEqual(RepeatRule(rrule: "DTSTART:20270115;FREQ=MONTHLY")?.rrule, "FREQ=MONTHLY")
        // How Reminders itself writes "monthly" from the 31st.
        XCTAssertNotNil(RepeatRule(rrule: "FREQ=MONTHLY;BYMONTHDAY=28,29,30,31;BYSETPOS=-1"))
    }

    func testRefusesRulesItWouldChange() {
        for r in ["FREQ=DAILY;UNTIL=20271340", "FREQ=DAILY;COUNT=3", "DTSTART:20270101;FREQ=DAILY;COUNT=0",
                  "FREQ=DAILY;BYDAY=2MO;INTERVAL=2", "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,SU;WKST=SU",
                  "FREQ=MONTHLY;BYDAY=1FR;BYMONTHDAY=13", "FREQ=MONTHLY;BYDAY=20MO", "FREQ=YEARLY;BYYEARDAY=100", "FREQ=MONTHLY;BYWEEKNO=5",
                  "FREQ=MONTHLY;BYMONTHDAY=0", "FREQ=WEEKLY;BYDAY=XX", "FREQ=HOURLY", "INTERVAL=2",
                  "FREQ=DAILY;INTERVAL=0", "FREQ=DAILY;COUNT=2;UNTIL=20270101", "nonsense", ""] {
            XCTAssertNil(RepeatRule(rrule: r), r)
        }
        // Counts from completion: no fixed last date.
        XCTAssertNil(RepeatRule(rrule: "DTSTART:20270101;FREQ=DAILY;COUNT=3", fromCompletion: true))
    }

    func testTheLastDayCountsInFull() throws {
        let end = try XCTUnwrap(RepeatRule(rrule: "FREQ=DAILY;UNTIL=20270201")?.eventKitRule.recurrenceEnd?.endDate)
        XCTAssertGreaterThan(end, day("2027-02-01").addingTimeInterval(21 * 3600))
        XCTAssertLessThan(end, day("2027-02-02"))
    }

    func testSameRepeatInOtherWords() throws {
        let sunday = day("2027-01-10")
        let weekly = try XCTUnwrap(RepeatRule(rrule: "FREQ=WEEKLY")), sundays = try XCTUnwrap(RepeatRule(rrule: "FREQ=WEEKLY;BYDAY=SU"))
        XCTAssertTrue(weekly.isEquivalent(to: sundays, due: sunday))
        XCTAssertFalse(weekly.isEquivalent(to: sundays, due: day("2027-01-11")))
        XCTAssertFalse(weekly.isEquivalent(to: try XCTUnwrap(RepeatRule(rrule: "FREQ=WEEKLY;UNTIL=20270301")), due: sunday))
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

    /// A synced pair, the note aged so the next sync doesn't see it as being edited.
    private func synced(_ frontmatter: String) async throws -> (RollingReminders, URL, () async throws -> String) {
        let (vault, config, note) = try makeVault(frontmatter)
        addTeardownBlock { try? FileManager.default.removeItem(at: vault) }
        let reminders = RollingReminders()
        let engine = SyncEngine(source: fileSource(), destination: reminders, syncState: SyncState())
        let sync: () async throws -> String = {
            try self.age(note)
            let result = await engine.performSync(config: config)
            XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
            return try String(contentsOf: note, encoding: .utf8)
        }
        _ = try await sync()
        return (reminders, note, sync)
    }

    func testRepeatEditedInRemindersReachesTheNote() async throws {
        let (reminders, _, sync) = try await synced("due: 2027-01-10\nrecurrence: DTSTART:20270110;FREQ=WEEKLY;BYDAY=SU")
        // To two weekdays: Obsidian Tasks text says "every week" for both.
        for (edit, stored) in [("FREQ=WEEKLY;BYDAY=SU,WE", "FREQ=WEEKLY;BYDAY=SU,WE"),
                               ("FREQ=WEEKLY;BYDAY=SU,WE;UNTIL=20270301", "FREQ=WEEKLY;BYDAY=SU,WE;UNTIL=20270301"),
                               ("FREQ=MONTHLY;BYDAY=-1FR", "FREQ=MONTHLY;BYDAY=-1FR")] {
            reminders.setRepeat(RepeatRule(rrule: edit))
            let text = try await sync()
            XCTAssertTrue(text.contains("recurrence: DTSTART:20270110;\(stored)\n"), text)
            XCTAssertEqual(reminders.open.repeatRule, RepeatRule(rrule: edit), "pushed back unchanged")
            let again = try await sync()
            XCTAssertEqual(again, text)
        }
        reminders.setRepeat(nil)
        let removed = try await sync()
        XCTAssertFalse(removed.contains("recurrence"), removed)
        XCTAssertTrue(removed.contains("status: open"), removed)
        XCTAssertNil(reminders.open.repeatRule)
    }

    func testRepeatEditedInTheNoteReachesReminders() async throws {
        let (reminders, note, sync) = try await synced("due: 2027-01-10\nrecurrence: FREQ=WEEKLY")
        for new in ["FREQ=MONTHLY;BYDAY=2SU", "FREQ=DAILY;UNTIL=20270120"] {
            var text = try String(contentsOf: note, encoding: .utf8)
            text = text.replacingOccurrences(of: #"recurrence: .*"#, with: "recurrence: \(new)", options: .regularExpression)
            try text.write(to: note, atomically: true, encoding: .utf8)
            let after = try await sync()
            XCTAssertEqual(after, text)
            XCTAssertEqual(reminders.open.repeatRule?.rrule, new)
        }
        var text = try String(contentsOf: note, encoding: .utf8)
        text = text.replacingOccurrences(of: #"recurrence: .*\n"#, with: "", options: .regularExpression)
        try text.write(to: note, atomically: true, encoding: .utf8)
        _ = try await sync()
        XCTAssertNil(reminders.open.repeatRule)
    }

    /// Reminders rewords some rules on saving. That is not an edit.
    func testRewordedRuleIsNotAnEdit() async throws {
        let (vault, config, note) = try makeVault("due: 2027-01-31\nrecurrence: FREQ=MONTHLY")
        defer { try? FileManager.default.removeItem(at: vault) }
        let reminders = RollingReminders()
        reminders.reword = { _ in RepeatRule(rrule: "FREQ=MONTHLY;BYMONTHDAY=28,29,30,31;BYSETPOS=-1") }
        let engine = SyncEngine(source: fileSource(), destination: reminders, syncState: SyncState())
        let before = try String(contentsOf: note, encoding: .utf8)
        for _ in 0..<3 { _ = await engine.performSync(config: config); try age(note) }
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), before)
    }

    /// A rule Reminders can't hold stays in the note, whatever the reminder says.
    func testUnsupportedRuleIsNeverTouched() async throws {
        let (reminders, _, sync) = try await synced("due: 2027-01-10\nrecurrence: FREQ=YEARLY;BYYEARDAY=100")
        XCTAssertNil(reminders.open.repeatRule)
        let text = try await sync()
        XCTAssertTrue(text.contains("recurrence: FREQ=YEARLY;BYYEARDAY=100"), text)
    }

    /// Reminders ends these after one check-off, so Remindian moves them on.
    func testRepeatsThatRemindersCannotDo() async throws {
        for (start, rrule, next, last) in [("2027-02-01", "FREQ=YEARLY;BYWEEKNO=5;BYDAY=MO;COUNT=2", "2028-01-31", "20280131"),
                                           ("2027-05-17", "FREQ=YEARLY;BYDAY=20MO;COUNT=2", "2028-05-15", "20280515")] {
            let stored = "DTSTART:" + start.replacingOccurrences(of: "-", with: "") + ";" + rrule
            let rule = try XCTUnwrap(RepeatRule(rrule: stored))
            XCTAssertFalse(rule.isNative)
            XCTAssertEqual(rule.lastDay, last)
            let (reminders, _, sync) = try await synced("due: \(start)T09:00\nrecurrence: \(stored)")
            XCTAssertNil(reminders.open.repeatRule, "goes out as a one-off")

            reminders.finish()
            var text = try await sync()
            XCTAssertTrue(text.contains("status: open"), text)
            XCTAssertTrue(text.contains("due: \(next)T09:00"), text)
            XCTAssertTrue(text.contains("  - \(start)"), text)
            XCTAssertEqual(reminders.open.dueDate, TaskNotesSource.parseFrontmatterDate("\(next)T09:00"))
            do { let again = try await sync(); XCTAssertEqual(again, text) }

            reminders.finish()
            text = try await sync()
            XCTAssertTrue(text.contains("status: done"), text)
            XCTAssertTrue(text.contains("  - \(next)"), text)
        }
    }

    func testRepeatCreatedInRemindersIsKept() async throws {
        let (vault, config, note) = try makeVault("due: 2027-01-10")
        defer { try? FileManager.default.removeItem(at: vault) }
        config.enableNewTaskWriteback = true
        let reminders = RollingReminders()
        var new = SyncTask(title: "Water plants", dueDate: day("2027-01-08"), targetList: "Reminders", remindersId: "phone", recurrenceRule: "🔁 every week")
        new.repeatRule = RepeatRule(rrule: "FREQ=WEEKLY;BYDAY=MO,FR")
        reminders.tasks.append(new)
        let engine = SyncEngine(source: fileSource(), destination: reminders, syncState: SyncState())
        for _ in 0..<3 { _ = await engine.performSync(config: config) }
        let folder = note.deletingLastPathComponent()
        let file = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: folder.path).first { $0 != "filters.md" })
        let text = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
        XCTAssertTrue(text.contains("recurrence: DTSTART:20270108;FREQ=WEEKLY;BYDAY=MO,FR\n"), text)
        XCTAssertEqual(reminders.tasks.first { $0.remindersId == "phone" }?.repeatRule, new.repeatRule)
    }

    func testSeveralCheckOffsBetweenSyncs() async throws {
        let (reminders, _, sync) = try await synced("due: 2027-01-10\nrecurrence: FREQ=DAILY")
        for next in ["2027-01-11", "2027-01-12", "2027-01-13"] { reminders.checkOff(next: day(next)) }
        let text = try await sync()
        XCTAssertTrue(text.contains("complete_instances:\n  - 2027-01-10\n  - 2027-01-11\n  - 2027-01-12\n"), text)
        XCTAssertTrue(text.contains("due: 2027-01-13"), text)
    }

    func testCountingFromCompletion() async throws {
        let (reminders, _, sync) = try await synced("due: 2027-01-10T09:00\nrecurrence: DTSTART:20270110;FREQ=DAILY;INTERVAL=3;UNTIL=20270120\nrecurrence_anchor: completion")
        // Two days late: Reminders says the 13th, the note's own rule says the 15th.
        reminders.checkOff(next: day("2027-01-13"), on: day("2027-01-12"))
        var text = try await sync()
        XCTAssertTrue(text.contains("due: 2027-01-15T09:00"), text)
        XCTAssertTrue(text.contains("recurrence: DTSTART:20270112;FREQ=DAILY;INTERVAL=3;UNTIL=20270120"), text)
        XCTAssertTrue(text.contains("  - 2027-01-10"), text)
        XCTAssertEqual(reminders.open.dueDate, TaskNotesSource.parseFrontmatterDate("2027-01-15T09:00"))
        do { let again = try await sync(); XCTAssertEqual(again, text) }

        // Next would be the 22nd, past the end: finished on both sides.
        reminders.checkOff(next: day("2027-01-18"), on: day("2027-01-19"))
        text = try await sync()
        XCTAssertTrue(text.contains("status: done"), text)
        XCTAssertTrue(text.contains("  - 2027-01-15"), text)
        XCTAssertTrue(reminders.tasks.allSatisfy(\.isCompleted))
        do { let again = try await sync(); XCTAssertEqual(again, text) }
    }

    func testLastOccurrenceIsLoggedAndClosesTheNote() async throws {
        let (reminders, _, sync) = try await synced("due: 2027-01-10\nrecurrence: DTSTART:20270110;FREQ=DAILY;INTERVAL=2;COUNT=2")
        XCTAssertEqual(reminders.open.repeatRule?.lastDay, "20270112")
        reminders.checkOff(next: day("2027-01-12"))
        var text = try await sync()
        XCTAssertTrue(text.contains("status: open"), text)
        XCTAssertTrue(text.contains("COUNT=2"), text)
        reminders.finish()   // Nothing follows the last one, so it ends up completed.
        text = try await sync()
        XCTAssertTrue(text.contains("status: done"), text)
        XCTAssertTrue(text.contains("complete_instances:\n  - 2027-01-10\n  - 2027-01-12\n"), text)
    }

    // MARK: - Contexts

    func testContextsPickTheList() async throws {
        let mapping = [SyncConfiguration.ListMapping(obsidianTag: "@office", remindersList: "Office"),
                       SyncConfiguration.ListMapping(obsidianTag: "errands", remindersList: "Errands")]
        for (frontmatter, list) in [("contexts:\n  - quick\n  - office", "Office"), ("contexts: [quick, \"@office\"]", "Office"),
                                    ("contexts: office", "Office"), ("contexts:\n  - quick", "Reminders"), ("contexts: []", "Reminders"),
                                    ("contexts:\n  - errands", "Reminders"), ("contexts:\n  - office\nlabels:\n  - x", "Office")] {
            for field in ["tags", "context"] where !(field == "context" && list == "Reminders") {
                let (vault, config, _) = try makeVault("due: 2027-01-10\n" + frontmatter)
                defer { try? FileManager.default.removeItem(at: vault) }
                config.listMappings = mapping
                config.unmappedTagsCreateLists = false
                let source = fileSource()
                source.listField = field
                source.fieldMapping.context = "contexts"
                let task = try XCTUnwrap(try source.scanTasks(config: config).first)
                XCTAssertEqual(config.resolveTargetList(for: task), list, "\(frontmatter) by \(field)")
                XCTAssertEqual(task.tags, ["#task"])
            }
        }
    }

    /// An explicit tag mapping beats a context; a context beats the plain list field.
    func testContextPrecedence() throws {
        let config = SyncConfiguration()
        config.listMappings = [.init(obsidianTag: "@office", remindersList: "Office"), .init(obsidianTag: "errands", remindersList: "Errands")]
        XCTAssertEqual(config.resolveTargetList(tag: nil, filePath: nil, tags: ["#errands"], contexts: ["office"]), "Errands")
        XCTAssertEqual(config.resolveTargetList(tag: "Reminders", filePath: nil, tags: ["#task"], contexts: ["office"]), "Office")
        XCTAssertEqual(config.obsidianTagForWriteback(list: "Office"), "Office")  // never "#@office" on a line
    }

    func testListFieldWithSeveralValues() throws {
        let (vault, config, _) = try makeVault("projects:\n  - \"[[Trip: Rome]]\"\n  - \"[[Garden]]\"")
        defer { try? FileManager.default.removeItem(at: vault) }
        config.listMappings = [.init(obsidianTag: "Garden", remindersList: "Outside")]
        let source = fileSource()
        source.listField = "project"
        source.fieldMapping.project = "projects"
        let task = try XCTUnwrap(try source.scanTasks(config: config).first)
        XCTAssertEqual(task.targetList, "Trip: Rome")
        XCTAssertEqual(config.resolveTargetList(for: task), "Outside")
    }

    func testTaskAddedInRemindersGetsItsContext() throws {
        let (vault, config, note) = try makeVault("due: 2027-01-10")
        defer { try? FileManager.default.removeItem(at: vault) }
        config.listMappings = [.init(obsidianTag: "@office", remindersList: "Office")]
        let source = fileSource()
        source.listField = "context"
        source.fieldMapping.context = "contexts"
        for (list, expected) in [("Office", "contexts:\n  - office\n"), ("Garden", "contexts:\n  - Garden\n"), (config.defaultList, "")] {
            let made = try source.appendNewTask(SyncTask(title: "Ask about \(list)", targetList: list), config: config)
            let text = try String(contentsOf: vault.appendingPathComponent(String(made.filePath.dropFirst())), encoding: .utf8)
            XCTAssertEqual(text.contains("contexts"), !expected.isEmpty, text)
            XCTAssertTrue(text.contains(expected) || expected.isEmpty, text)
        }
        _ = note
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

    /// How the app words a rule once saved.
    var reword: (RepeatRule) -> RepeatRule? = { $0 }
    var open: SyncTask { tasks.first { !$0.isCompleted }! }

    func setRepeat(_ rule: RepeatRule?) {
        let i = tasks.firstIndex { !$0.isCompleted }!
        tasks[i].repeatRule = rule
        tasks[i].recurrenceRule = rule.flatMap { RecurrenceConverter.format(rule: $0.eventKitRule) }
    }

    func finish() {
        let i = tasks.firstIndex { !$0.isCompleted }!
        tasks[i].isCompleted = true
        tasks[i].completedDate = Date()
    }


    func checkOff(next: Date, on completed: Date = Date()) {
        let i = tasks.firstIndex { !$0.isCompleted }!
        let t = tasks[i]
        tasks.append(SyncTask(title: t.title, isCompleted: true, priority: t.priority, dueDate: t.dueDate, completedDate: completed,
                              targetList: t.targetList, remindersId: UUID().uuidString, recurrenceRule: t.recurrenceRule))
        tasks[i].dueDate = next
    }

    private func stored(_ t: SyncTask, id: String, list: String?) -> SyncTask {
        var s = SyncTask(title: t.title, isCompleted: t.isCompleted, priority: t.priority, dueDate: t.dueDate, completedDate: t.completedDate,
                         targetList: list, remindersId: id, url: URL(string: "obsidian://open"))
        // Like the real thing: only what EventKit holds comes back.
        s.repeatRule = t.repeatRule.flatMap { $0.isNative ? $0 : nil }.flatMap { RepeatRule(rule: $0.eventKitRule, due: t.dueDate) }.flatMap(reword)
        s.recurrenceRule = s.repeatRule.flatMap { RecurrenceConverter.format(rule: $0.eventKitRule) }
        return s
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
