import Foundation
import Combine

/// Core sync engine that handles synchronization.
/// Uses protocol-based TaskSource and TaskDestination for extensibility.
/// The source is always the source of truth. Writeback to the source is opt-in.
class SyncEngine {
    private let source: TaskSource
    private let destination: TaskDestination
    private let backupService = FileBackupService.shared
    private var syncState: SyncState

    /// Where the sync-state file is read from / written to. (#15) Set at
    /// construction from config; all `syncState.save()` and `resetSyncState()`
    /// calls route through these so the file consistently lives in the
    /// configured location (Application Support or the vault's `.remindian`).
    private let stateLocation: SyncConfiguration.SyncStateLocation
    private let stateVaultPath: String
    /// Per-profile state-file key (empty = the legacy `sync_state.json`, used by
    /// the Default profile so existing installs are untouched). (multi-profile)
    private let stateProfileKey: String

    /// Back-compat / test convenience — Application Support storage.
    convenience init(source: TaskSource, destination: TaskDestination) {
        self.init(source: source, destination: destination, syncState: SyncState.load())
    }

    /// Production init — loads sync state from the configured location.
    /// SyncManager rebuilds the engine before every sync, so this re-reads the
    /// (possibly vault-shared) state each time, which is exactly what lets a
    /// second device pick up the first device's mappings. (#15) `profileKey`
    /// scopes the state file to a sync profile (multi-profile).
    convenience init(source: TaskSource, destination: TaskDestination, stateLocation: SyncConfiguration.SyncStateLocation, vaultPath: String, profileKey: String = "") {
        let loaded = SyncState.load(location: stateLocation, vaultPath: vaultPath, profileKey: profileKey)
        self.init(source: source, destination: destination, syncState: loaded,
                  stateLocation: stateLocation, stateVaultPath: vaultPath, stateProfileKey: profileKey)
    }

    /// Designated init exposing the SyncState seam so tests can drive
    /// `performSync(...)` without touching the real Application Support
    /// directory. Production callers should use a convenience init above.
    init(source: TaskSource, destination: TaskDestination, syncState: SyncState,
         stateLocation: SyncConfiguration.SyncStateLocation = .applicationSupport,
         stateVaultPath: String = "",
         stateProfileKey: String = "") {
        self.source = source
        self.destination = destination
        self.syncState = syncState
        self.stateLocation = stateLocation
        self.stateVaultPath = stateVaultPath
        self.stateProfileKey = stateProfileKey
    }

    // Mutex to prevent concurrent sync operations
    private let syncLock = NSLock()
    private var _isSyncing = false
    private var _cancellationRequested = false

    var isSyncing: Bool {
        syncLock.lock()
        defer { syncLock.unlock() }
        return _isSyncing
    }

    /// Request cancellation of the current sync operation (#26).
    func requestCancellation() {
        syncLock.lock()
        _cancellationRequested = true
        syncLock.unlock()
    }

    /// Check if cancellation was requested.
    private var isCancelled: Bool {
        syncLock.lock()
        defer { syncLock.unlock() }
        return _cancellationRequested
    }

    // MARK: - Result Types

    struct SyncResult {
        var created: Int = 0
        var updated: Int = 0
        var deleted: Int = 0
        var completionsWrittenBack: Int = 0
        var metadataWrittenBack: Int = 0
        var conflicts: [SyncConflict] = []
        var errors: [Error] = []
        var details: [SyncLogDetail] = []
        var isDryRun: Bool = false
        var duration: TimeInterval = 0

        var summary: String {
            var parts: [String] = []
            if isDryRun { parts.append("[DRY RUN]") }
            if created > 0 { parts.append("\(created) created") }
            if updated > 0 { parts.append("\(updated) updated") }
            if deleted > 0 { parts.append("\(deleted) deleted") }
            if completionsWrittenBack > 0 { parts.append("\(completionsWrittenBack) completed in Obsidian") }
            if metadataWrittenBack > 0 { parts.append("\(metadataWrittenBack) metadata written to Obsidian") }
            if conflicts.count > 0 { parts.append("\(conflicts.count) conflicts") }
            if errors.count > 0 { parts.append("\(errors.count) errors") }
            return parts.isEmpty ? "No changes" : parts.joined(separator: ", ")
        }
    }

    struct SyncLogDetail: Codable {
        let action: ActionType
        let taskTitle: String
        let filePath: String?
        let errorMessage: String?

        enum ActionType: String, Codable {
            case created
            case updated
            case deleted
            case completionWriteback
            case metadataWriteback
            case error
            case skipped
        }
    }

    struct SyncConflict {
        let task: SyncTask
        let obsidianVersion: SyncTask
        let remindersVersion: SyncTask
        var resolution: ConflictResolutionChoice?

        enum ConflictResolutionChoice {
            case useObsidian
            case useReminders
            case merge(SyncTask)
        }
    }

    // MARK: - Filters

    // MARK: - Natively recurring reminders

    /// A completed vault line paired with a natively recurring reminder that is
    /// already on a later occurrence.
    ///
    /// Completing a recurring reminder does not complete *that* reminder: Apple
    /// keeps its identifier as the next occurrence (new due date, incomplete) and
    /// leaves a completed copy behind. So when such a pair exists, "the vault says
    /// done, the reminder says not done" is true forever — and every sync that
    /// "fixes" it pushes the user's real reminder one period further into the
    /// future and adds another completed copy. One vault had 16,000 reminders
    /// from this. The pair is not out of sync, it is mismatched: the line is
    /// history, the reminder has moved on.
    ///
    /// A line and a reminder on the *same* due day are the same occurrence, and
    /// completing that one is exactly what the user asked for.
    static func isStaleRecurringPair(obsidian: SyncTask, reminder: SyncTask, calendar: Calendar = .current) -> Bool {
        guard obsidian.isCompleted, !reminder.isCompleted, reminder.recurrenceRule != nil else { return false }
        guard let lineDue = obsidian.dueDate, let reminderDue = reminder.dueDate else { return true }
        return calendar.startOfDay(for: reminderDue) > calendar.startOfDay(for: lineDue)
    }

    /// The occurrences checked off in the destination since the last sync, oldest first.
    ///
    /// Checking off a repeating reminder never shows up as a completion: the
    /// reminder moves to its next date and leaves a completed copy behind. A
    /// later date alone could be the user postponing it, so the completed copies —
    /// same title, due from the day the vault still has — are what tell them
    /// apart. There can be several when this Mac was asleep for a while.
    static func completedOccurrences(obsidian: SyncTask, reminder: SyncTask, destinationTasks: [SyncTask], calendar: Calendar = .current) -> [(due: Date, completed: Date?)] {
        guard !obsidian.isCompleted, obsidian.repeatRule != nil || obsidian.recurrenceRule != nil,
              reminder.isCompleted || reminder.repeatRule != nil || reminder.recurrenceRule != nil,
              let due = obsidian.dueDate, let next = reminder.dueDate else { return [] }
        let first = calendar.startOfDay(for: due), end = calendar.startOfDay(for: next)
        guard end > first else { return [] }
        let copies: [(due: Date, completed: Date?)] = destinationTasks.compactMap { copy in
            guard copy.isCompleted, copy.title == reminder.title, copy.remindersId != reminder.remindersId,
                  let day = copy.dueDate, calendar.startOfDay(for: day) >= first, day < end else { return nil }
            return (day, copy.completedDate)
        }.sorted { $0.due < $1.due }
        // Without the vault's own day among them it was moved, not checked off.
        guard let earliest = copies.first, calendar.isDate(earliest.due, inSameDayAs: due) else { return [] }
        return copies
    }

    static func sameRepeat(_ a: SyncTask, _ b: SyncTask) -> Bool {
        switch (a.repeatRule, b.repeatRule) {
        case (nil, nil): return true
        case let (x?, y?): return x.isEquivalent(to: y, due: b.dueDate)
        default: return false
        }
    }

    /// `day` with the time of day of `date`.
    static func keepingTime(of date: Date?, on day: Date, calendar: Calendar = .current) -> Date {
        guard let date = date else { return day }
        let t = calendar.dateComponents([.hour, .minute], from: date)
        return calendar.date(bySettingHour: t.hour ?? 0, minute: t.minute ?? 0, second: 0, of: day) ?? day
    }

    /// The vault task that a mapped task was renamed to, or nil.
    ///
    /// A task's ID includes its title, so a rename looks like one task deleted
    /// and another created (#113). A candidate counts as the renamed task only
    /// when it is identical to the task last synced except for the title:
    ///
    /// - Its hash, ignoring the title, equals the mapping's last source hash:
    ///   same done state, priority, dates, list, tags, repeat and sub-tasks.
    /// - Its ID with the old title equals the mapping's old ID: same file and
    ///   tags, and for repeating tasks the same line.
    ///
    /// Exactly one candidate must qualify. Two identical tasks renamed in the
    /// same sync are ambiguous, so neither is matched and the old behaviour
    /// (delete and create) applies. So does a rename made together with another
    /// change, such as a new due date, since the hashes then differ.
    static func renamedTaskId(
        lastObsidianId: String,
        lastObsidianHash: String,
        candidates: [String: SyncTask],
        generateId: (SyncTask) -> String
    ) -> String? {
        guard let lastHashData = Data(base64Encoded: lastObsidianHash),
              let lastHash = String(data: lastHashData, encoding: .utf8) else { return nil }
        var found: String?
        for (id, task) in candidates where id != lastObsidianId {
            guard let hashData = Data(base64Encoded: SyncState.generateTaskHash(task)),
                  let hash = String(data: hashData, encoding: .utf8),
                  hash.hasPrefix(task.title + "|") else { continue }
            // Everything after the title. The last hash must end with exactly
            // this, after its own (old) title.
            let rest = String(hash.dropFirst(task.title.count + 1))
            guard lastHash.hasSuffix("|" + rest) else { continue }
            let oldTitle = String(lastHash.dropLast(rest.count + 1))
            guard oldTitle != task.title else { continue }
            var asBefore = task
            asBefore.title = oldTitle
            guard generateId(asBefore) == lastObsidianId else { continue }
            if found != nil { return nil }   // ambiguous
            found = id
        }
        return found
    }

    /// Which unmatched same-title reminder a new vault task should be reconnected
    /// to, or nil to create a fresh one.
    ///
    /// Taking simply the first candidate paired completed lines with the live
    /// occurrence of a recurring reminder (see `isStaleRecurringPair`) and open
    /// tasks with completed copies, which then got un-completed into duplicates.
    /// Same completion state wins, then the same list.
    static func reconnectCandidateIndex(for task: SyncTask, targetList: String, candidates: [SyncTask]) -> Int? {
        let eligible = candidates.indices.filter {
            // An open task is new work. A completed reminder with the same title
            // is history (often a past occurrence of a routine); reopening it
            // would rewrite that history, so a fresh reminder is created instead.
            if !task.isCompleted && candidates[$0].isCompleted { return false }
            return !isStaleRecurringPair(obsidian: task, reminder: candidates[$0])
        }
        return eligible.max { a, b in
            func score(_ i: Int) -> Int {
                (candidates[i].isCompleted == task.isCompleted ? 2 : 0) + (candidates[i].targetList == targetList ? 1 : 0)
            }
            // `max` keeps the last of equals; prefer the earliest for stable results.
            return score(a) < score(b) || (score(a) == score(b) && a > b)
        }
    }

    /// Compute the completed-task age cutoff for this sync. Returns nil when
    /// the filter is disabled (`maxCompletedTaskAgeDays <= 0`).
    ///
    /// Computed once per sync — callers pass the resulting cutoff into
    /// `isCompletedTaskTooOld(_:cutoff:)` for every task. This keeps the cutoff
    /// stable across all tasks evaluated in the same sync (rather than
    /// re-sampling `Date()` per task) and concentrates the calendar-arithmetic
    /// fallback in one place.
    ///
    /// The `.distantPast` fallback (used when `Calendar.current.date(byAdding:)`
    /// returns nil) means a calendar-arithmetic failure degrades to "keep
    /// everything" — anything compared against `distantPast` with `<=` is false.
    /// The earlier `?? Date()` fallback had the opposite effect: cutoff = now
    /// silently filtered every completed task.
    static func completedTaskCutoffDate(for config: SyncConfiguration) -> Date? {
        guard config.maxCompletedTaskAgeDays > 0 else { return nil }
        return Calendar.current.date(byAdding: .day, value: -config.maxCompletedTaskAgeDays, to: Date()) ?? .distantPast
    }

    /// Latest due date still in scope, or `nil` when no horizon is configured.
    static func dueDateHorizon(for config: SyncConfiguration) -> Date? {
        guard config.maxDueDateHorizonDays > 0 else { return nil }
        let end = Calendar.current.date(byAdding: .day, value: config.maxDueDateHorizonDays, to: Date()) ?? .distantFuture
        // Include the whole of the final day.
        return Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: end) ?? end
    }

    /// True when a task is due beyond the configured horizon and should sit this
    /// sync out. Tasks with **no** due date are always in scope — a horizon limits
    /// how far ahead you look, it isn't a filter on undated work.
    static func isBeyondDueHorizon(_ task: SyncTask, horizon: Date) -> Bool {
        guard let due = task.dueDate else { return false }
        return due > horizon
    }

    /// True if a completed task is older than the supplied cutoff and should
    /// be excluded from sync. Uncompleted tasks and a nil cutoff (filter
    /// disabled) always return false. Falls back to `lastModified` when
    /// `completedDate` is missing — matches the legacy source-scan behavior.
    ///
    /// Used in two places: the source scan (Step 1) and the Reminders → Obsidian
    /// writeback loop (Step 6). Without applying it on both sides, a user with
    /// `enableNewTaskWriteback = true` and a long history of completed reminders
    /// gets every old completion written into the vault on next sync — exactly
    /// the symptom #11 was filed for.
    static func isCompletedTaskTooOld(_ task: SyncTask, cutoff: Date?) -> Bool {
        guard let cutoff, task.isCompleted else { return false }
        if let completedDate = task.completedDate {
            return completedDate <= cutoff
        }
        return task.lastModified <= cutoff
    }

    // MARK: - Main Sync

    /// Perform sync: Source -> Destination (source is the source of truth).
    /// Optionally writes completion status back to source (surgical edit only).
    func performSync(config: SyncConfiguration, onProgress: ((String) -> Void)? = nil) async -> SyncResult {
        let startTime = Date()
        var result = SyncResult()
        result.isDryRun = config.dryRunMode

        // Acquire sync lock
        syncLock.lock()
        guard !_isSyncing else {
            syncLock.unlock()
            result.errors.append(SyncError.syncAlreadyInProgress)
            return result
        }
        _isSyncing = true
        _cancellationRequested = false
        syncLock.unlock()

        defer {
            syncLock.lock()
            _isSyncing = false
            syncLock.unlock()
            result.duration = Date().timeIntervalSince(startTime)
        }

        // Validate vault path
        guard !config.vaultPath.isEmpty else {
            result.errors.append(SyncError.noVaultConfigured)
            return result
        }

        guard FileManager.default.fileExists(atPath: config.vaultPath) else {
            result.errors.append(SyncError.vaultPathNotFound(config.vaultPath))
            return result
        }

        // Only check for .obsidian directory when using Obsidian Tasks source
        if config.taskSourceType == .obsidianTasks {
            let obsidianDir = URL(fileURLWithPath: config.vaultPath).appendingPathComponent(".obsidian")
            guard FileManager.default.fileExists(atPath: obsidianDir.path) else {
                result.errors.append(SyncError.notAnObsidianVault(config.vaultPath))
                return result
            }
        }

        // Reset the destination's internal cache before syncing to clear stale state
        // (prevents errors like ReminderKit -3002 from lingering across syncs)
        destination.refresh()
        debugLog("[SyncEngine] Destination cache refreshed")

        do {
            // Step 1: Get all tasks from source
            onProgress?("Scanning vault...")
            debugLog("[SyncEngine] Scanning source: \(source.sourceName)")
            debugLog("[SyncEngine] Vault: \(config.vaultPath), excluded: \(config.excludedFolders), included: \(config.includedFolders)")
            var obsidianTasks = try source.scanTasks(config: config)
            debugLog("[SyncEngine] Found \(obsidianTasks.count) source tasks")

            // Filter out old completed tasks if configured
            if let sourceCutoff = SyncEngine.completedTaskCutoffDate(for: config) {
                let beforeCount = obsidianTasks.count
                obsidianTasks = obsidianTasks.filter { !SyncEngine.isCompletedTaskTooOld($0, cutoff: sourceCutoff) }
                let filtered = beforeCount - obsidianTasks.count
                if filtered > 0 {
                    debugLog("[SyncEngine] Filtered out \(filtered) completed tasks older than \(config.maxCompletedTaskAgeDays) days")
                }
            }

            // Due-date horizon: only look N days ahead. Undated tasks always stay.
            if let horizon = SyncEngine.dueDateHorizon(for: config) {
                let beforeCount = obsidianTasks.count
                obsidianTasks = obsidianTasks.filter { !SyncEngine.isBeyondDueHorizon($0, horizon: horizon) }
                let filtered = beforeCount - obsidianTasks.count
                if filtered > 0 {
                    debugLog("[SyncEngine] Due horizon \(config.maxDueDateHorizonDays)d: held back \(filtered) far-future tasks")
                }
            }
            // Filter tasks with excluded tags (#47)
            if !config.excludedTags.isEmpty {
                let excludedLower = Set(config.excludedTags.map {
                    $0.hasPrefix("#") ? String($0.dropFirst()).lowercased() : $0.lowercased()
                })
                let beforeCount = obsidianTasks.count
                obsidianTasks = obsidianTasks.filter { task in
                    let taskTagsLower = task.tags.map {
                        $0.hasPrefix("#") ? String($0.dropFirst()).lowercased() : $0.lowercased()
                    }
                    return !taskTagsLower.contains(where: { excludedLower.contains($0) })
                }
                let filtered = beforeCount - obsidianTasks.count
                if filtered > 0 {
                    debugLog("[SyncEngine] Filtered \(filtered) tasks with excluded tags: \(config.excludedTags)")
                }
            }

            for (i, task) in obsidianTasks.prefix(5).enumerated() {
                debugLog("[SyncEngine]   Task \(i): \"\(task.title)\" completed=\(task.isCompleted) file=\(task.obsidianSource?.filePath ?? "?")")
            }
            if obsidianTasks.count > 5 {
                debugLog("[SyncEngine]   ... and \(obsidianTasks.count - 5) more")
            }

            // Check for cancellation (#26)
            if isCancelled {
                debugLog("[SyncEngine] Sync cancelled after source scan")
                result.errors.append(SyncError.syncCancelled)
                return result
            }

            // Capture file timestamps AFTER vault scan completes.
            // Any edits saved by Obsidian before/during the scan are already
            // reflected in our task data, so they shouldn't block writeback.
            let syncStartTimestamp = Date()

            // Step 2: Get all tasks from destination
            onProgress?("Fetching from \(destination.destinationName)...")
            debugLog("[SyncEngine] Fetching from destination: \(destination.destinationName)...")

            // Wire the granular progress callback so destinations that do
            // per-list fetching (e.g. Things 3, which iterates Today/Inbox/
            // Anytime/Upcoming/Someday/Logbook) can surface which list is in
            // flight. Cleared after fetch to avoid holding a stale closure. (#56)
            destination.progressCallback = onProgress
            defer { destination.progressCallback = nil }

            var remindersTasks = try await destination.fetchAllTasks()
            debugLog("[SyncEngine] Found \(remindersTasks.count) destination tasks")

            // Surface non-fatal per-list fetch warnings from the destination
            // (e.g. a single Things 3 list timed out but the rest succeeded).
            // These appear in the sync result errors so the user knows which
            // list was skipped without the sync being marked as a total failure.
            if let things3 = destination as? Things3Destination,
               !things3.lastFetchWarnings.isEmpty {
                for warning in things3.lastFetchWarnings {
                    result.errors.append(warning)
                    result.details.append(SyncLogDetail(
                        action: .skipped,
                        taskTitle: "List fetch",
                        filePath: nil,
                        errorMessage: warning.localizedDescription
                    ))
                }
            }

            // Build a set of already-mapped destination task IDs so we never
            // filter them out. This is important for completed tasks that moved
            // to a different list (e.g. Things 3 Logbook) — they must still be
            // visible to the sync engine for completion writeback to work.
            let mappedDestinationIds = Set(syncState.mappings.map { $0.remindersId })
            // Mapped reminders in an excluded list, when those are ignored
            // completely. Their mappings are skipped below, not treated as
            // deleted, so nothing is recreated elsewhere.
            var ignoredMappedReminderIds: Set<String> = []

            // Filter by synced Reminders lists if configured (whitelist)
            if !config.syncedRemindersLists.isEmpty {
                let allowedLists = Set(config.syncedRemindersLists.map { $0.lowercased() })
                let beforeCount = remindersTasks.count
                remindersTasks = remindersTasks.filter { task in
                    // Always keep already-mapped tasks (completion writeback needs them)
                    if let id = task.remindersId, mappedDestinationIds.contains(id) { return true }
                    guard let list = task.targetList else { return false }
                    return allowedLists.contains(list.lowercased())
                }
                debugLog("[SyncEngine] Filtered destination tasks to allowed lists: \(beforeCount) → \(remindersTasks.count)")
            }

            // Filter out excluded Reminders lists (#21)
            if !config.excludedRemindersLists.isEmpty {
                let excludedLists = Set(config.excludedRemindersLists.map { $0.lowercased() })
                let beforeCount = remindersTasks.count
                remindersTasks = remindersTasks.filter { task in
                    let isExcluded = task.targetList.map { excludedLists.contains($0.lowercased()) } ?? false
                    // Keep already-mapped tasks (completion writeback needs them),
                    // unless excluded lists are ignored completely.
                    if let id = task.remindersId, mappedDestinationIds.contains(id) {
                        if isExcluded && config.ignoreExcludedListsCompletely {
                            ignoredMappedReminderIds.insert(id)
                            return false
                        }
                        return true
                    }
                    return !isExcluded
                }
                debugLog("[SyncEngine] Filtered out excluded lists: \(beforeCount) → \(remindersTasks.count)")
            }

            // Step 3: Build lookup maps
            onProgress?("Comparing \(obsidianTasks.count) tasks...")
            var obsidianMap: [String: SyncTask] = [:]
            for task in obsidianTasks {
                let id = source.generateTaskId(for: task)
                obsidianMap[id] = task
            }
            debugLog("[SyncEngine] Obsidian map has \(obsidianMap.count) unique IDs (from \(obsidianTasks.count) tasks)")

            // Build remindersMap early so pass (a) dedup can consult reminder state
            // (needed to detect recurring-task completion events — see #57).
            var remindersMap: [String: SyncTask] = [:]
            for task in remindersTasks {
                if let id = task.remindersId {
                    remindersMap[id] = task
                }
            }

            // Step 3b: Deduplicate tasks with the same title across the vault.
            //
            // Two dedup passes:
            //  (a) Same-file recurring: completed [x] + uncompleted [ ] with same title
            //      in the same file → drop the completed copy (it's just history).
            //  (b) Cross-file duplicates: identical title appears in multiple files
            //      (e.g. Inbox.md writeback + original file). Keep only one copy,
            //      preferring: uncompleted > completed, non-Inbox > Inbox, earlier mapping.
            var idsToRemove: Set<String> = []

            // --- Pass (a): same-file recurring pairs ---
            // The Obsidian Tasks plugin inserts a new uncompleted occurrence above
            // the just-completed copy (e.g. after marking "Pay rent 🔁 every month"
            // complete, the file has both `- [ ] Pay rent 🔁 …` and `- [x] Pay rent 🔁 …`).
            // Normally we drop the completed sibling so we don't try to sync it
            // separately. BUT if the completed copy has an existing mapping (i.e.
            // this is a brand-new completion event we haven't propagated yet), we
            // MUST keep it in the map so the mapping loop below detects the
            // completion and writes it to the destination. The Step 5 "new tasks"
            // loop has a matching recurring-sibling-inherit step that reuses the
            // mapping on the uncompleted copy, so no duplicate gets created. (#57)
            var activeTasksByFileAndTitle: [String: String] = [:]  // "file|title" → obsidianId
            for (id, task) in obsidianMap {
                if !task.isCompleted, let filePath = task.obsidianSource?.filePath {
                    let key = "\(filePath)|\(task.title)"
                    activeTasksByFileAndTitle[key] = id
                }
            }
            for (id, task) in obsidianMap {
                if task.isCompleted, let filePath = task.obsidianSource?.filePath {
                    let key = "\(filePath)|\(task.title)"
                    if activeTasksByFileAndTitle[key] != nil {
                        // For RECURRING tasks, keep the completed copy in the map.
                        // The mapping loop needs to see it to propagate the completion
                        // to the destination (scenario 1 in #57); Step 5's
                        // recurring-sibling inheritance then transfers the mapping
                        // to the new uncompleted occurrence without creating a dup.
                        // For non-recurring tasks (e.g. one-off tasks duplicated in
                        // the same file by mistake), keep the original dedup behavior.
                        if task.recurrenceRule != nil {
                            continue
                        }
                        idsToRemove.insert(id)
                        debugLog("[SyncEngine] Dedup: same-file pair → skipping completed \"\(task.title)\" in \(filePath)")
                    }
                }
            }

            // --- Pass (b): cross-file duplicates (same title, different files) ---
            // Only dedup when at least one copy is in Inbox.md (writeback artifact).
            // Identical titles in different non-Inbox files are intentional (#46)
            // and should each get their own destination task.
            let inboxSuffix = "/Inbox.md"
            var tasksByTitle: [String: [(id: String, task: SyncTask)]] = [:]
            for (id, task) in obsidianMap where !idsToRemove.contains(id) {
                tasksByTitle[task.title, default: []].append((id: id, task: task))
            }
            for (title, entries) in tasksByTitle where entries.count > 1 {
                // Only dedup if at least one entry is from Inbox.md
                let hasInboxCopy = entries.contains { ($0.task.obsidianSource?.filePath ?? "").hasSuffix(inboxSuffix) }
                guard hasInboxCopy else { continue }

                // Multiple copies including an Inbox copy — keep the non-Inbox one.
                // Scoring: uncompleted > completed, non-Inbox > Inbox, has existing mapping > no mapping
                let sorted = entries.sorted { a, b in
                    let aCompleted = a.task.isCompleted ? 1 : 0
                    let bCompleted = b.task.isCompleted ? 1 : 0
                    if aCompleted != bCompleted { return aCompleted < bCompleted }

                    let aInbox = (a.task.obsidianSource?.filePath ?? "").hasSuffix(inboxSuffix) ? 1 : 0
                    let bInbox = (b.task.obsidianSource?.filePath ?? "").hasSuffix(inboxSuffix) ? 1 : 0
                    if aInbox != bInbox { return aInbox < bInbox }

                    // Prefer the one that already has a sync mapping
                    let aHasMapping = syncState.hasMapping(obsidianId: a.id) ? 0 : 1
                    let bHasMapping = syncState.hasMapping(obsidianId: b.id) ? 0 : 1
                    return aHasMapping < bHasMapping
                }
                // Keep first (best), remove the Inbox duplicates. A completed
                // copy that is already mapped stays: it is history with its own
                // (completed) reminder. Removing it orphans that mapping, and the
                // re-link pass would then pair the completed reminder with the
                // open copy, which "completed in Reminders" would tick off.
                for entry in sorted.dropFirst() {
                    if entry.task.isCompleted && syncState.hasMapping(obsidianId: entry.id) { continue }
                    idsToRemove.insert(entry.id)
                    debugLog("[SyncEngine] Dedup: cross-file → skipping \"\(title)\" in \(entry.task.obsidianSource?.filePath ?? "?")")
                }
            }

            // Remove all duplicates from the map
            for id in idsToRemove {
                obsidianMap.removeValue(forKey: id)
            }
            if !idsToRemove.isEmpty {
                debugLog("[SyncEngine] Removed \(idsToRemove.count) duplicate tasks total")
            }

            debugLog("[SyncEngine] Existing mappings: \(syncState.mappings.count)")

            // Safety check: an *empty* scan against a populated state is the
            // signature of a scan that failed (volume not mounted yet, iCloud not
            // downloaded), not of someone deleting every task they have.
            //
            // This used to fire whenever the source count fell below half the
            // mapping count. That is a proxy, and it was wrong in both directions:
            // deleting several tasks from a small vault tripped it, and because it
            // returned before the mappings could be cleaned up it then blocked
            // every later sync until the state was reset (#98). Deletions are now
            // judged where they are actually known — the mass-deletion guard below,
            // which counts real pending deletes against a limit the user controls.
            let existingMappingCount = syncState.mappings.count
            if existingMappingCount > 10 && obsidianMap.isEmpty {
                debugLog("[SyncEngine] SAFETY: Source returned no tasks but \(existingMappingCount) are mapped. Aborting to prevent mass deletion.")
                result.errors.append(SyncError.safetyAbort(
                    "The vault scan found no tasks at all, but \(existingMappingCount) are synced. That usually means the vault wasn't readable (not mounted or not downloaded yet), so nothing was changed. If you really did remove every task, use Reset Sync State in Settings → Advanced."
                ))
                return result
            }

            // Check for cancellation (#26)
            if isCancelled {
                debugLog("[SyncEngine] Sync cancelled before processing")
                result.errors.append(SyncError.syncCancelled)
                return result
            }

            // Step 4: Process existing mappings
            var processedObsidianIds: Set<String> = []
            var relinkedRemindersIds: Set<String> = []  // Track re-linked reminders to prevent duplicate deletion

            // Track recurrence insertions per file: when markTaskComplete inserts a
            // recurrence line, tasks BELOW that point shift down by 1. We record the
            // original line number of each insertion so we can compute position-aware
            // offsets (only tasks at or below the insertion point are affected).
            var fileInsertions: [String: [Int]] = [:]

            // Tasks that had completion writeback in this cycle. Their vault line
            // content changed (- [ ] → - [x] + ✅), making originalLine stale for
            // any subsequent metadata writeback on the same task.
            var completionWritebackIds: Set<String> = Set()

            // Files this sync's own writebacks have touched. The file-mod guard
            // below compares the file's mtime to a single sync-start timestamp,
            // so once the engine writes file X (e.g. a completion), the NEXT
            // task in X would see "modified during sync" — caused by US, not an
            // external editor. Track our own writes and don't flag them. This is
            // what produced spurious "File was modified during sync" errors when
            // several tasks live in the same file (and on iCloud vaults).
            var filesWrittenByEngine: Set<String> = Set()

            var pendingDeletions: [(obsidianId: String, remindersId: String, title: String)] = []
            for mapping in syncState.mappings {
                // Leave a reminder in an ignored excluded list alone: no update,
                // move, completion writeback, delete or recreate. Marking its
                // source task processed keeps it from being treated as new.
                if ignoredMappedReminderIds.contains(mapping.remindersId) {
                    processedObsidianIds.insert(mapping.obsidianId)
                    continue
                }
                let obsidianTask = obsidianMap[mapping.obsidianId]
                let remindersTask = remindersMap[mapping.remindersId]

                switch (obsidianTask, remindersTask) {
                case (.some(let oTask), .some(let rTask)):
                    // A completed line tied to a recurring reminder that has moved
                    // on is not something to reconcile — untie them and leave both
                    // alone. The line is then matched again below like any new
                    // task, where it can only land on a completed copy.
                    if SyncEngine.isStaleRecurringPair(obsidian: oTask, reminder: rTask) {
                        debugLog("[SyncEngine] Detaching completed line \"\(oTask.title)\" from recurring reminder \(mapping.remindersId): the reminder is on a later occurrence")
                        if !config.dryRunMode {
                            syncState.removeMapping(obsidianId: mapping.obsidianId)
                        }
                        continue
                    }

                    // Both exist - check what changed
                    let oHash = SyncState.generateTaskHash(oTask)
                    let rHash = SyncState.generateTaskHash(rTask)
                    let oChanged = mapping.hasObsidianChanged(currentHash: oHash)
                    // A repeat edited in the destination. Compared with what the
                    // reminder held after the last sync, so the app rewording a rule
                    // we wrote is not an edit. Unknown until recorded once.
                    let repeatEdited = source.writesRepeats
                        && !oTask.isCompleted && !rTask.isCompleted
                        && oTask.hasUnsupportedRepeat != true && rTask.hasUnsupportedRepeat != true
                        && mapping.lastRemindersRepeat != nil && mapping.lastRemindersRepeat != rTask.repeatKey
                        && !SyncEngine.sameRepeat(oTask, rTask)
                    let rChanged = mapping.hasRemindersChanged(currentHash: rHash) || repeatEdited

                    // Check if completion status differs between Obsidian and Reminders.
                    // This should trigger writeback regardless of oChanged, because oChanged
                    // can be true due to metadata changes unrelated to completion.
                    let completionDiffers = rTask.isCompleted != oTask.isCompleted

                    // Pre-check file modification for writeback safety
                    // (computed once before any writes to avoid false positives from our own edits)
                    let fileNotModifiedBeforeSync: Bool = {
                        // Our own earlier writeback to this file isn't an external
                        // modification — don't let it block subsequent writebacks
                        // to the same file (or trip on iCloud mtime churn we caused).
                        if let fp = oTask.obsidianSource?.filePath, filesWrittenByEngine.contains(fp) {
                            return true
                        }
                        return !source.hasFileChanged(
                            task: oTask,
                            since: syncStartTimestamp,
                            config: config
                        )
                    }()

                    // Debug: log changes
                    if completionDiffers {
                        debugLog("[SyncEngine] Completion diff for \"\(oTask.title)\": obsidian=\(oTask.isCompleted), reminders=\(rTask.isCompleted), oChanged=\(oChanged)")
                    }
                    if rChanged && !oChanged {
                        debugLog("[SyncEngine] Reminders changed for \"\(oTask.title)\": rChanged=\(rChanged), oChanged=\(oChanged)")
                    }

                    // Backfill obsidian:// URL if the setting is on but the reminder doesn't have one yet.
                    // This handles the case where addTaskLinkToReminders was enabled after tasks were already synced.
                    let needsURLBackfill = config.addTaskLinkToReminders
                        && oTask.obsidianSource != nil
                        && !config.vaultPath.isEmpty
                        && (rTask.url == nil || rTask.url?.scheme != "obsidian")
                    // Routing settings are independent from a task's content, so
                    // their changes don't alter either task hash. Compare the live
                    // destination list explicitly: adding/changing a tag, heading,
                    // file, or folder mapping must relocate existing reminders even
                    // when their Markdown line is otherwise untouched.
                    let resolvedList = config.resolveTargetList(for: oTask)
                    let needsListMove = resolvedList.caseInsensitiveCompare(rTask.targetList ?? "") != .orderedSame
                    if needsListMove {
                        debugLog("[SyncEngine] Routing \"\(oTask.title)\" to \"\(resolvedList)\" (was \"\(rTask.targetList ?? "no list")\")")
                    }

                    if oChanged || completionDiffers || rChanged || needsURLBackfill || needsListMove {
                        do {
                            var taskForReminders = oTask

                            // When the file-modification guard blocks an Obsidian-side
                            // writeback (completion or metadata), we MUST NOT advance the
                            // stored hashes to reflect a writeback that never happened.
                            // Otherwise the next sync sees no diff to retry and the user's
                            // Reminders-side change is permanently lost. Tracked here so
                            // the syncState save below can preserve the prior hashes.
                            var obsidianWritebackSkippedDueToFileMod = false

                            // If only Reminders changed (not Obsidian), preserve the
                            // Reminders values so we don't revert the user's edits.
                            // The metadata writeback will selectively write enabled
                            // fields back to Obsidian.
                            if rChanged && !oChanged && !completionDiffers {
                                // Dates are adopted only when they differ by calendar
                                // day — the same granularity the writeback below uses.
                                // A destination that drops the time-of-day (Reminders
                                // with "Include due time" off) reports midnight for a
                                // task due at 10:00; adopting that would store a
                                // fingerprint the vault never matches and manufacture
                                // an Obsidian-side "change" on the next sync (#99).
                                if !datesAreEqualByDay(rTask.dueDate, oTask.dueDate) {
                                    taskForReminders.dueDate = rTask.dueDate
                                }
                                if !datesAreEqualByDay(rTask.startDate, oTask.startDate) {
                                    taskForReminders.startDate = rTask.startDate
                                }
                                taskForReminders.priority = rTask.priority
                                if repeatEdited {
                                    taskForReminders.repeatRule = rTask.repeatRule
                                    taskForReminders.recurrenceRule = rTask.repeatRule?.text
                                }
                            }

                            // Checked off, but the task repeats in a way Reminders can't.
                            // Move it to its next date instead of closing it.
                            var movedOn = false
                            if completionDiffers, rTask.isCompleted, config.enableCompletionWriteback,
                               let rule = oTask.repeatRule, !rule.isNative, let due = oTask.dueDate,
                               let next = rule.next(after: oTask.repeatsFromCompletion == true ? (rTask.completedDate ?? Date()) : due) {
                                movedOn = true
                                completionWritebackIds.insert(mapping.obsidianId)
                                taskForReminders.dueDate = SyncEngine.keepingTime(of: due, on: next)
                                if !fileNotModifiedBeforeSync {
                                    throw ObsidianError.fileModifiedDuringSync   // retried next sync
                                }
                                if !config.dryRunMode {
                                    var changes = MetadataChanges()
                                    changes.newDueDate = .some(taskForReminders.dueDate)
                                    if oTask.repeatsFromCompletion == true {
                                        changes.newRecurrence = .some(rule.taskNotesValue(start: rTask.completedDate ?? Date()))
                                    }
                                    try source.recordCompletedOccurrence(task: oTask, occurrence: due, config: config)
                                    try source.updateTaskMetadata(task: oTask, changes: changes, config: config)
                                    if let fp = oTask.obsidianSource?.filePath { filesWrittenByEngine.insert(fp) }
                                }
                                result.completionsWrittenBack += 1
                                debugLog("[SyncEngine] Repeat moved on by Remindian: \"\(oTask.title)\"")
                            }

                            // If completed in Reminders but not in Obsidian, keep it completed
                            // and write back to Obsidian (including recurrence handling)
                            if completionDiffers && rTask.isCompleted && !oTask.isCompleted && !movedOn {
                                taskForReminders.isCompleted = true
                                taskForReminders.completedDate = rTask.completedDate
                                debugLog("[SyncEngine] Task completed in Reminders: \"\(oTask.title)\", writeback enabled=\(config.enableCompletionWriteback), vaultPath=\(config.vaultPath)")

                                // Write completion back to Obsidian (surgical edit)
                                if config.enableCompletionWriteback {
                                        // Check file hasn't changed since sync started
                                    if !fileNotModifiedBeforeSync {
                                        obsidianWritebackSkippedDueToFileMod = true
                                        result.errors.append(ObsidianError.fileModifiedDuringSync)
                                        result.details.append(SyncLogDetail(
                                            action: .error,
                                            taskTitle: oTask.title,
                                            filePath: oTask.obsidianSource?.filePath,
                                            errorMessage: "File modified during sync"
                                        ))
                                    } else if !config.dryRunMode {
                                        // Build an adjusted task: only count recurrence insertions
                                        // that occurred at or above this task's original line.
                                        var adjustedTask = oTask
                                        if let src = oTask.obsidianSource {
                                            let insertions = fileInsertions[src.filePath] ?? []
                                            let offset = insertions.filter { $0 <= src.lineNumber }.count
                                            adjustedTask.obsidianSource = SyncTask.ObsidianSource(
                                                filePath: src.filePath,
                                                lineNumber: src.lineNumber + offset,
                                                originalLine: src.originalLine
                                            )
                                        }
                                        debugLog("[SyncEngine] Writing completion back: \"\(oTask.title)\"")
                                        // The final occurrence of a repeat that ends:
                                        // log it like the ones before it.
                                        if oTask.repeatRule != nil, let last = rTask.dueDate ?? oTask.dueDate {
                                            let earlier = SyncEngine.completedOccurrences(
                                                obsidian: oTask, reminder: rTask, destinationTasks: remindersTasks).map(\.due)
                                            for day in earlier + [last] {
                                                try source.recordCompletedOccurrence(task: adjustedTask, occurrence: day, config: config)
                                            }
                                        }
                                        let inserted = try source.markTaskComplete(
                                            task: adjustedTask,
                                            completionDate: rTask.completedDate ?? Date(),
                                            config: config
                                        )
                                        if inserted > 0, let src = oTask.obsidianSource {
                                            fileInsertions[src.filePath, default: []].append(src.lineNumber)
                                        }
                                        if let fp = oTask.obsidianSource?.filePath { filesWrittenByEngine.insert(fp) }
                                        completionWritebackIds.insert(mapping.obsidianId)
                                        debugLog("[SyncEngine] Completion writeback succeeded for: \"\(oTask.title)\" (lines inserted: \(inserted))")
                                        result.completionsWrittenBack += 1
                                        result.details.append(SyncLogDetail(
                                            action: .completionWriteback,
                                            taskTitle: oTask.title,
                                            filePath: oTask.obsidianSource?.filePath,
                                            errorMessage: nil
                                        ))
                                    } else {
                                        result.completionsWrittenBack += 1
                                        result.details.append(SyncLogDetail(
                                            action: .completionWriteback,
                                            taskTitle: "[DRY RUN] " + oTask.title,
                                            filePath: oTask.obsidianSource?.filePath,
                                            errorMessage: nil
                                        ))
                                    }
                                }
                            }

                            // Handle: completed in Obsidian, incomplete in Reminders.
                            // Obsidian is the source of truth — update Reminders to match.
                            // DO NOT revert Obsidian's completion state (#16).
                            if completionDiffers && !rTask.isCompleted && oTask.isCompleted {
                                taskForReminders.isCompleted = true
                                taskForReminders.completedDate = oTask.completedDate ?? Date()
                                debugLog("[SyncEngine] Task completed in Obsidian, updating Reminders: \"\(oTask.title)\"")
                            }

                            // MARK: Metadata writeback (due date, start date, priority)
                            // Write back when Reminders changed but Obsidian didn't
                            // (meaning the change originated from Reminders, not Obsidian).
                            // All changes are applied atomically in a single file write.
                            // Skip if completion writeback already modified this task's
                            // vault line — originalLine is stale and the task is done.
                            if rChanged && !oChanged && !completionWritebackIds.contains(mapping.obsidianId) {
                                if !fileNotModifiedBeforeSync {
                                    // File mtime bumped between sync start and now.
                                    // Without this branch the writeback would silently
                                    // skip AND the hash-save below would advance to
                                    // "synced," permanently losing the Reminders-side
                                    // change. Flag for the hash-save and surface the
                                    // skip as a non-fatal error so the user can see it.
                                    obsidianWritebackSkippedDueToFileMod = true
                                    debugLog("[SyncEngine] Metadata writeback skipped (file modified during sync) for \"\(oTask.title)\" — will retry next sync")
                                    result.errors.append(ObsidianError.fileModifiedDuringSync)
                                    result.details.append(SyncLogDetail(
                                        action: .error,
                                        taskTitle: oTask.title,
                                        filePath: oTask.obsidianSource?.filePath,
                                        errorMessage: "Metadata writeback skipped: file modified during sync (will retry)"
                                    ))
                                } else {
                                    var metadataChanges = MetadataChanges()
                                    var changeDescriptions: [String] = []

                                    // Due date writeback
                                    let dueDateDiffers = !datesAreEqualByDay(rTask.dueDate, oTask.dueDate)
                                    // A checked-off occurrence always moves the date on,
                                    // even with due-date writeback off. Otherwise the vault
                                    // would push the finished date back to the reminder.
                                    let occurrences = SyncEngine.completedOccurrences(
                                        obsidian: oTask, reminder: rTask, destinationTasks: remindersTasks)
                                    var newDue = rTask.dueDate
                                    var seriesIsOver = false
                                    if oTask.repeatsFromCompletion == true, let rule = oTask.repeatRule,
                                       let done = occurrences.last {
                                        // Reminders counted from the due date. Count from
                                        // the day it was checked off instead.
                                        let doneOn = done.completed ?? Date()
                                        if let next = rule.next(after: doneOn) {
                                            newDue = SyncEngine.keepingTime(of: oTask.dueDate, on: next)
                                            metadataChanges.newRecurrence = .some(rule.taskNotesValue(start: doneOn))
                                        } else {
                                            seriesIsOver = true
                                            newDue = done.due
                                        }
                                    }
                                    if dueDateDiffers && (config.enableDueDateWriteback || !occurrences.isEmpty) {
                                        debugLog("[SyncEngine] Due date changed in destination for \"\(oTask.title)\"")
                                        metadataChanges.newDueDate = .some(newDue)
                                        taskForReminders.dueDate = newDue
                                        changeDescriptions.append("Due date → \(newDue.map { DateFormatter.obsidianDateFormatter.string(from: $0) } ?? "removed")")
                                    }

                                    // Start date writeback
                                    let startDateDiffers = !datesAreEqualByDay(rTask.startDate, oTask.startDate)
                                    if startDateDiffers && config.enableStartDateWriteback {
                                        debugLog("[SyncEngine] Start date changed in destination for \"\(oTask.title)\"")
                                        metadataChanges.newStartDate = .some(rTask.startDate)
                                        taskForReminders.startDate = rTask.startDate
                                        changeDescriptions.append("Start date → \(rTask.startDate.map { DateFormatter.obsidianDateFormatter.string(from: $0) } ?? "removed")")
                                    }

                                    // Repeat writeback
                                    if repeatEdited {
                                        debugLog("[SyncEngine] Repeat changed in destination for \"\(oTask.title)\"")
                                        if let rule = rTask.repeatRule, let start = newDue {
                                            metadataChanges.newRecurrence = .some(rule.taskNotesValue(start: start))
                                        } else {
                                            metadataChanges.newRecurrence = .some(nil)
                                        }
                                        changeDescriptions.append("Repeat → \(rTask.repeatRule?.text ?? "removed")")
                                    }

                                    // Priority writeback
                                    if rTask.priority != oTask.priority && config.enablePriorityWriteback {
                                        debugLog("[SyncEngine] Priority changed in destination for \"\(oTask.title)\"")
                                        metadataChanges.newPriority = rTask.priority
                                        taskForReminders.priority = rTask.priority
                                        changeDescriptions.append("Priority → \(rTask.priority.displayName)")
                                    }

                                    // Tag writeback (#17 — GoodTask support). Tags are
                                    // read back from the `Tags:` line in the notes; when
                                    // that line isn't written the destination reports no
                                    // tags at all, and writing *that* back would strip
                                    // every tag from the vault.
                                    if config.enableTagWriteback && config.writeTagsToReminderNotes {
                                        let rTags = Set(rTask.tags)
                                        let oTags = Set(oTask.tags)
                                        if rTags != oTags {
                                            debugLog("[SyncEngine] Tags changed in destination for \"\(oTask.title)\": \(oTags) → \(rTags)")
                                            metadataChanges.newTags = rTask.tags
                                            taskForReminders.tags = rTask.tags
                                            changeDescriptions.append("Tags → \(rTask.tags.joined(separator: ", "))")
                                        }
                                    }

                                    // Apply all metadata changes atomically.
                                    // Wrapped in its own do/catch so a writeback failure
                                    // doesn't prevent the destination update below.
                                    if metadataChanges.hasChanges {
                                        if !config.dryRunMode {
                                            var adjustedTask = oTask
                                            if let src = oTask.obsidianSource {
                                                let insertions = fileInsertions[src.filePath] ?? []
                                                let offset = insertions.filter { $0 <= src.lineNumber }.count
                                                adjustedTask.obsidianSource = SyncTask.ObsidianSource(
                                                    filePath: src.filePath,
                                                    lineNumber: src.lineNumber + offset,
                                                    originalLine: src.originalLine
                                                )
                                            }
                                            do {
                                                for occurrence in occurrences {
                                                    try source.recordCompletedOccurrence(task: adjustedTask, occurrence: occurrence.due, config: config)
                                                }
                                                try source.updateTaskMetadata(task: adjustedTask, changes: metadataChanges, config: config)
                                                if seriesIsOver {
                                                    // Take the repeat off first: completing a
                                                    // repeating reminder only moves it on.
                                                    let done = occurrences.last?.completed ?? Date()
                                                    try source.markTaskComplete(task: adjustedTask, completionDate: done, config: config)
                                                    taskForReminders.repeatRule = nil
                                                    taskForReminders.recurrenceRule = nil
                                                    try await destination.updateTask(withId: mapping.remindersId, from: taskForReminders, config: config)
                                                    taskForReminders.isCompleted = true
                                                    taskForReminders.completedDate = done
                                                }
                                                if let fp = oTask.obsidianSource?.filePath { filesWrittenByEngine.insert(fp) }
                                            } catch {
                                                debugLog("[SyncEngine] Metadata writeback failed for \"\(oTask.title)\": \(error)")
                                                result.errors.append(error)
                                                result.details.append(SyncLogDetail(
                                                    action: .error,
                                                    taskTitle: oTask.title,
                                                    filePath: oTask.obsidianSource?.filePath,
                                                    errorMessage: "Metadata writeback failed: \(error.localizedDescription)"
                                                ))
                                            }
                                        }
                                        result.metadataWrittenBack += changeDescriptions.count
                                        result.details.append(SyncLogDetail(
                                            action: .metadataWriteback,
                                            taskTitle: (config.dryRunMode ? "[DRY RUN] " : "") + oTask.title,
                                            filePath: oTask.obsidianSource?.filePath,
                                            errorMessage: changeDescriptions.joined(separator: "; ")
                                        ))
                                    }
                                }
                            }

                            // Skip the destination update when the only change was
                            // completion flowing FROM the destination (e.g. Things 3 Logbook).
                            // The task is already in its final state there; sending a redundant
                            // update can fail for tasks in the Logbook/archive.
                            let completionFromDestination = completionDiffers && rTask.isCompleted && !oTask.isCompleted && !movedOn
                            let needsDestinationUpdate = !completionFromDestination || oChanged

                            if !config.dryRunMode {
                                if needsDestinationUpdate {
                                    try await destination.updateTask(
                                        withId: mapping.remindersId,
                                        from: taskForReminders,
                                        config: config
                                    )

                                    // Move to correct list if needed
                                    if needsListMove {
                                        try await destination.moveTask(withId: mapping.remindersId, toList: resolvedList)
                                    }
                                }

                                if obsidianWritebackSkippedDueToFileMod {
                                    // Preserve the pre-sync hashes so the next sync still
                                    // detects rChanged and retries the writeback. Without
                                    // this the Reminders-side change would be permanently
                                    // lost (and on the sync after that, the "obsidian wins"
                                    // path would push the stale Obsidian value back to
                                    // Reminders, destroying the user's edit there too).
                                    syncState.addOrUpdateMapping(
                                        obsidianId: mapping.obsidianId,
                                        remindersId: mapping.remindersId,
                                        obsidianHash: mapping.lastObsidianHash,
                                        remindersHash: mapping.lastRemindersHash,
                                        remindersRepeat: mapping.lastRemindersRepeat
                                    )
                                } else {
                                    // Store each side's post-sync fingerprint.
                                    //
                                    // Obsidian side: the Obsidian task as it will be
                                    // re-scanned next sync (taskForReminders carries
                                    // oTask's identity fields incl. its empty/tag-derived
                                    // targetList) — matches generateTaskHash(oTask).
                                    //
                                    // Reminders side: must reflect what the REMINDER
                                    // hashes to on the next fetch, NOT the Obsidian task.
                                    // The reminder lives in the resolved destination list
                                    // (it was created there, or we just moved it there at
                                    // line ~721) — e.g. "Inbox" or "Someday" — whereas
                                    // oTask.targetList is empty (inbox) or the raw lower-
                                    // case tag ("someday"). Storing the Obsidian hash here
                                    // left lastRemindersHash permanently out of sync with
                                    // the live reminder, so every subsequent sync saw a
                                    // phantom rChanged=true and redundantly re-pushed — the
                                    // "N updated every sync with nothing changing" bug.
                                    // Seed it with the resolved list so the two agree.
                                    var reminderStateAfterSync = taskForReminders
                                    reminderStateAfterSync.targetList = config.resolveTargetList(for: oTask)
                                    // Prefer what the destination actually holds over
                                    // the prediction above. Destinations are lossy (time
                                    // of day dropped, recurrence rules rewritten, their
                                    // own completion timestamp), and a prediction that
                                    // never matches the next fetch makes every sync see a
                                    // phantom destination-side change — one task was
                                    // re-pushed 16,500 times in a month this way (#99).
                                    let observedReminder = await destination.currentTask(withId: mapping.remindersId)
                                    syncState.addOrUpdateMapping(
                                        obsidianId: mapping.obsidianId,
                                        remindersId: mapping.remindersId,
                                        obsidianHash: SyncState.generateTaskHash(taskForReminders),
                                        remindersHash: SyncState.generateTaskHash(observedReminder ?? reminderStateAfterSync),
                                        remindersRepeat: observedReminder?.repeatKey
                                    )
                                }
                            }
                            result.updated += 1
                            result.details.append(SyncLogDetail(
                                action: .updated,
                                taskTitle: oTask.title,
                                filePath: oTask.obsidianSource?.filePath,
                                errorMessage: nil
                            ))
                        } catch {
                            result.errors.append(error)
                            result.details.append(SyncLogDetail(
                                action: .error,
                                taskTitle: oTask.title,
                                filePath: oTask.obsidianSource?.filePath,
                                errorMessage: error.localizedDescription
                            ))
                        }
                    } else if source.writesRepeats, mapping.lastRemindersRepeat != rTask.repeatKey, !config.dryRunMode {
                        syncState.recordRepeat(rTask.repeatKey, obsidianId: mapping.obsidianId)
                    }

                    processedObsidianIds.insert(mapping.obsidianId)
                    remindersMap.removeValue(forKey: mapping.remindersId)

                case (.some(let oTask), .none):
                    // Reminder mapping broken — before recreating, check if there's
                    // already an existing reminder with the same title (e.g., after
                    // a previous delete+recreate cycle that changed the remindersId).
                    var reconnected = false
                    for (existingRemindersId, existingRTask) in remindersMap {
                        if existingRTask.title == oTask.title {
                            // Found an existing reminder — reconnect instead of recreating
                            debugLog("[SyncEngine] Reconnecting \"\(oTask.title)\" to existing reminder (id changed)")
                            if !config.dryRunMode {
                                syncState.addOrUpdateMapping(
                                    obsidianId: mapping.obsidianId,
                                    remindersId: existingRemindersId,
                                    obsidianHash: SyncState.generateTaskHash(oTask),
                                    remindersHash: SyncState.generateTaskHash(existingRTask)
                                )
                            }
                            remindersMap.removeValue(forKey: existingRemindersId)
                            reconnected = true
                            result.details.append(SyncLogDetail(
                                action: .updated,
                                taskTitle: oTask.title,
                                filePath: oTask.obsidianSource?.filePath,
                                errorMessage: "Reconnected to existing reminder"
                            ))
                            break
                        }
                    }

                    if !reconnected {
                        // Truly deleted — recreate from Obsidian
                        do {
                            let listName = config.resolveTargetList(for: oTask)
                            if !config.dryRunMode {
                                let newId = try await destination.createTask(
                                    from: oTask,
                                    inList: listName,
                                    config: config
                                )
                                syncState.addOrUpdateMapping(
                                    obsidianId: mapping.obsidianId,
                                    remindersId: newId,
                                    obsidianHash: SyncState.generateTaskHash(oTask),
                                    remindersHash: SyncState.generateTaskHash(oTask)
                                )
                            }
                            result.created += 1
                            result.details.append(SyncLogDetail(
                                action: .created,
                                taskTitle: oTask.title,
                                filePath: oTask.obsidianSource?.filePath,
                                errorMessage: nil
                            ))
                        } catch {
                            result.errors.append(error)
                            result.details.append(SyncLogDetail(
                                action: .error,
                                taskTitle: oTask.title,
                                filePath: oTask.obsidianSource?.filePath,
                                errorMessage: error.localizedDescription
                            ))
                        }
                    }
                    processedObsidianIds.insert(mapping.obsidianId)

                case (.none, .some(let rTask)):
                    // Obsidian ID not found — could be a genuine deletion OR an ID
                    // format change (e.g., after dates/priority were removed from the ID).
                    // Before deleting, try to re-link to an unmatched Obsidian task.
                    //
                    // Matching strategy: find the best candidate by title + list/tags.
                    // Use a score-based approach so partial matches still work.
                    var relinked = false
                    var bestCandidateId: String? = nil
                    var bestCandidateTask: SyncTask? = nil
                    var bestScore = 0

                    for (candidateId, candidateTask) in obsidianMap {
                        guard !processedObsidianIds.contains(candidateId) else { continue }

                        var score = 0

                        // Title match is required (minimum bar). Compare with the
                        // global filter removed from both sides so that turning on
                        // "strip global filter from titles" migrates existing
                        // mappings in place — otherwise every title would change at
                        // once, fail this gate, and the reminders would be deleted
                        // and recreated rather than renamed. (#89)
                        let candidateTitle = SyncConfiguration.removingGlobalFilter(candidateTask.title, filter: config.globalFilter)
                        let reminderTitle = SyncConfiguration.removingGlobalFilter(rTask.title, filter: config.globalFilter)
                        guard candidateTitle == reminderTitle else { continue }
                        // A completed reminder is history. Re-linking it to an open
                        // line with the same title (a new occurrence of a routine)
                        // would tick that line off, since completion in Reminders
                        // wins. Leave it unmatched instead.
                        if rTask.isCompleted && !candidateTask.isCompleted { continue }
                        score += 10

                        // Bonus: same target list / tag
                        if candidateTask.targetList == rTask.targetList {
                            score += 5
                        }

                        // Bonus: same file path prefix in reminders notes
                        if let notes = rTask.notes,
                           let filePath = candidateTask.obsidianSource?.filePath,
                           notes.contains(filePath) {
                            score += 3
                        }

                        // Bonus: matching recurrence rule (#57 Phase B).
                        // When two tasks share the same title but only one is
                        // the actual recurring instance, the recurrence rule
                        // is a strong signal of identity. Compare semantically
                        // so e.g. "every week" matches "🔁 every week".
                        if RecurrenceConverter.rulesAreEquivalent(
                            candidateTask.recurrenceRule,
                            rTask.recurrenceRule
                        ) && (candidateTask.recurrenceRule != nil || rTask.recurrenceRule != nil) {
                            score += 7
                        }

                        if score > bestScore {
                            bestScore = score
                            bestCandidateId = candidateId
                            bestCandidateTask = candidateTask
                        }
                    }

                    // No same-title task: the task may have been renamed (#113).
                    // Without this the reminder was deleted and a new one created,
                    // losing what the user added in Reminders (notes, subtasks,
                    // attachments, sharing).
                    if bestCandidateId == nil,
                       let renamedId = SyncEngine.renamedTaskId(
                           lastObsidianId: mapping.obsidianId,
                           lastObsidianHash: mapping.lastObsidianHash,
                           candidates: obsidianMap.filter {
                               !processedObsidianIds.contains($0.key) && !syncState.hasMapping(obsidianId: $0.key)
                           },
                           generateId: { source.generateTaskId(for: $0) }) {
                        debugLog("[SyncEngine] Rename detected for \"\(rTask.title)\" → \"\(obsidianMap[renamedId]?.title ?? "")\"")
                        bestCandidateId = renamedId
                        bestCandidateTask = obsidianMap[renamedId]
                    }

                    if let candidateId = bestCandidateId, let candidateTask = bestCandidateTask {
                        // Found a matching Obsidian task — re-link the mapping
                        debugLog("[SyncEngine] Re-linking mapping for \"\(rTask.title)\": old obsidianId changed, remapping to new ID (score=\(bestScore))")
                        if !config.dryRunMode {
                            // The ID changes because the task's title or tags changed
                            // in the source (or "strip global filter from titles" was
                            // turned on, #89). Storing the candidate's own hash would
                            // record it as already pushed, so the reminder would keep
                            // its old title/tags until some unrelated edit. When they
                            // differ, store an empty source hash so the next sync
                            // sees a source change and pushes it — the same retry
                            // signal the dedup reconnect path uses.
                            let reminderIsStale = candidateTask.title != rTask.title
                                || Set(candidateTask.tags) != Set(rTask.tags)
                            syncState.removeMapping(obsidianId: mapping.obsidianId)
                            syncState.addOrUpdateMapping(
                                obsidianId: candidateId,
                                remindersId: mapping.remindersId,
                                obsidianHash: reminderIsStale ? "" : SyncState.generateTaskHash(candidateTask),
                                remindersHash: SyncState.generateTaskHash(rTask)
                            )
                        }
                        processedObsidianIds.insert(candidateId)
                        relinkedRemindersIds.insert(mapping.remindersId)
                        relinked = true
                        result.details.append(SyncLogDetail(
                            action: .updated,
                            taskTitle: rTask.title,
                            filePath: candidateTask.obsidianSource?.filePath,
                            errorMessage: "Re-linked after ID change"
                        ))
                    }

                    if !relinked {
                        // Check if this reminder was already re-linked by a previous
                        // duplicate mapping (same remindersId, different stale obsidianId).
                        // If so, just clean up the stale mapping — don't delete the reminder.
                        if relinkedRemindersIds.contains(mapping.remindersId) {
                            debugLog("[SyncEngine] Skipping delete for \"\(rTask.title)\": already re-linked by another mapping")
                            if !config.dryRunMode {
                                syncState.removeMapping(obsidianId: mapping.obsidianId)
                            }
                        } else {
                            // Truly deleted from Obsidian — queue the destination
                            // delete. Deferred rather than done here so the whole
                            // batch can be weighed against the safety threshold
                            // below: a scan that just narrowed (a moved vault, a new
                            // folder filter) can otherwise wipe out hundreds of
                            // reminders one by one before anyone notices.
                            pendingDeletions.append((obsidianId: mapping.obsidianId,
                                                     remindersId: mapping.remindersId,
                                                     title: rTask.title))
                        }
                    }
                    remindersMap.removeValue(forKey: mapping.remindersId)

                case (.none, .none):
                    // Both deleted - clean up mapping
                    if !config.dryRunMode {
                        syncState.removeMapping(obsidianId: mapping.obsidianId)
                    }
                }
            }

            // Mass-deletion guard. Deleting reminders is the one irreversible
            // thing a sync does, and every destructive incident this project has
            // had looked the same from here: the scan narrowed for a reason nobody
            // noticed, so a pile of still-wanted tasks looked deleted at once.
            // Above the threshold we refuse the whole batch and report it, rather
            // than destroying data and explaining afterwards.
            let deletionLimit = config.maxDeletionsPerSync
            if deletionLimit > 0 && pendingDeletions.count > deletionLimit {
                let sample = pendingDeletions.prefix(5).map { $0.title }.joined(separator: ", ")
                let message = "Refused to delete \(pendingDeletions.count) items in one sync (limit \(deletionLimit)). "
                    + "This usually means the scan narrowed — a moved vault, a new folder or tag filter — rather than that you deleted \(pendingDeletions.count) tasks. "
                    + "Nothing was removed. Examples: \(sample). "
                    + "Check Sync Health, or raise the limit in Settings → Advanced if this is expected."
                debugLog("[SyncEngine] \(message)")
                result.errors.append(SyncError.massDeletionBlocked(count: pendingDeletions.count, limit: deletionLimit))
                result.details.append(SyncLogDetail(
                    action: .error,
                    taskTitle: "Mass deletion blocked",
                    filePath: nil,
                    errorMessage: message
                ))
            } else {
                for deletion in pendingDeletions {
                    do {
                        if !config.dryRunMode {
                            try await destination.deleteTask(withId: deletion.remindersId)
                            syncState.removeMapping(obsidianId: deletion.obsidianId)
                        }
                        result.deleted += 1
                        result.details.append(SyncLogDetail(
                            action: .deleted,
                            taskTitle: deletion.title,
                            filePath: nil,
                            errorMessage: nil
                        ))
                    } catch {
                        result.errors.append(error)
                        result.details.append(SyncLogDetail(
                            action: .error,
                            taskTitle: "Delete failed",
                            filePath: nil,
                            errorMessage: error.localizedDescription
                        ))
                    }
                }
            }

            // Step 5: Handle new Obsidian tasks (create in Reminders)
            // Build a title→[remindersId] index from the remaining unmatched reminders
            // so we can reconnect by title instead of creating duplicates.
            var unmatchedRemindersByTitle: [String: [(id: String, task: SyncTask)]] = [:]
            for (remId, remTask) in remindersMap {
                unmatchedRemindersByTitle[remTask.title, default: []].append((id: remId, task: remTask))
            }

            debugLog("[SyncEngine] Processed \(processedObsidianIds.count) existing mappings. New tasks to process: \(obsidianMap.count - processedObsidianIds.count). Unmatched reminders available for reconnect: \(remindersMap.count)")

            var newTasksToCreate: [(obsidianId: String, task: SyncTask, listName: String)] = []

            for (obsidianId, task) in obsidianMap {
                if processedObsidianIds.contains(obsidianId) {
                    continue
                }

                // Recurring-task next-occurrence handoff (#57 Phase A).
                // If this task has a recurrence rule AND is uncompleted AND a
                // processed sibling in the same file with the same title exists
                // (i.e. the completed copy of the previous occurrence which just
                // got its completion written back to the destination), transfer
                // that sibling's mapping here instead of creating a new
                // destination task. This prevents the duplicate accumulation
                // described in #57 scenarios 1 & 2.
                if task.recurrenceRule != nil, !task.isCompleted, let filePath = task.obsidianSource?.filePath {
                    let siblingId = processedObsidianIds.first { procId in
                        guard procId != obsidianId,
                              let procTask = obsidianMap[procId],
                              procTask.recurrenceRule != nil,
                              procTask.obsidianSource?.filePath == filePath,
                              procTask.title == task.title else { return false }
                        return true
                    }
                    if let siblingId = siblingId,
                       let siblingMapping = syncState.findMapping(obsidianId: siblingId) {
                        debugLog("[SyncEngine] Recurring next occurrence: inheriting mapping from sibling \(siblingId) → \(obsidianId) for \"\(task.title)\"")
                        if !config.dryRunMode {
                            syncState.removeMapping(obsidianId: siblingId)
                            syncState.addOrUpdateMapping(
                                obsidianId: obsidianId,
                                remindersId: siblingMapping.remindersId,
                                obsidianHash: SyncState.generateTaskHash(task),
                                remindersHash: siblingMapping.lastRemindersHash
                            )
                        }
                        processedObsidianIds.insert(obsidianId)
                        result.details.append(SyncLogDetail(
                            action: .updated,
                            taskTitle: task.title,
                            filePath: task.obsidianSource?.filePath,
                            errorMessage: "Recurring task: new occurrence inherited sibling mapping"
                        ))
                        continue
                    }
                }

                // Skip completed tasks if configured
                if task.isCompleted && !config.syncCompletedTasks {
                    result.details.append(SyncLogDetail(
                        action: .skipped,
                        taskTitle: task.title,
                        filePath: task.obsidianSource?.filePath,
                        errorMessage: "Completed task skipped"
                    ))
                    continue
                }

                // Skip tasks whose target list is not in the allowed lists
                if !config.syncedRemindersLists.isEmpty {
                    let targetList = config.resolveTargetList(for: task)
                    let allowedLists = Set(config.syncedRemindersLists.map { $0.lowercased() })
                    if !allowedLists.contains(targetList.lowercased()) {
                        result.details.append(SyncLogDetail(
                            action: .skipped,
                            taskTitle: task.title,
                            filePath: task.obsidianSource?.filePath,
                            errorMessage: "List \"\(targetList)\" not in synced lists"
                        ))
                        continue
                    }
                }

                // Skip tasks whose target list is excluded (#21)
                if !config.excludedRemindersLists.isEmpty {
                    let targetList = config.resolveTargetList(for: task)
                    let excludedLists = Set(config.excludedRemindersLists.map { $0.lowercased() })
                    if excludedLists.contains(targetList.lowercased()) {
                        result.details.append(SyncLogDetail(
                            action: .skipped,
                            taskTitle: task.title,
                            filePath: task.obsidianSource?.filePath,
                            errorMessage: "List \"\(targetList)\" is excluded"
                        ))
                        continue
                    }
                }

                // Before creating a new reminder, check if an unmatched reminder
                // with the same title already exists (prevents duplicates after
                // sync state reset or ID format migration).
                if var candidates = unmatchedRemindersByTitle[task.title],
                   let bestIndex = SyncEngine.reconnectCandidateIndex(
                       for: task,
                       targetList: config.resolveTargetList(for: task),
                       candidates: candidates.map { $0.task }) {
                    let matched = candidates.remove(at: bestIndex)
                    unmatchedRemindersByTitle[task.title] = candidates

                    debugLog("[SyncEngine] Reconnecting new task \"\(task.title)\" to existing reminder \(matched.id) (dedup)")

                    if !config.dryRunMode {
                        // Push source-of-truth content to the existing reminder.
                        // We detect failure via the `try?` optional (a `do/catch`
                        // region here trips the Release SIL ownership optimizer
                        // for this async function). On failure: surface an error
                        // and store an EMPTY obsidianHash so the next sync detects
                        // a change and retries — the old code stored the real hash
                        // regardless, silently losing the failed update.
                        let pushOK: Void? = try? await destination.updateTask(
                            withId: matched.id,
                            from: task,
                            config: config
                        )

                        if pushOK == nil {
                            result.errors.append(SyncError.reconnectUpdateFailed(task.title))
                            debugLog("[SyncEngine] Reconnect updateTask failed for \"\(task.title)\"; storing empty hash to force retry")
                        }

                        // The reminder as it is *after* the push. This used to store
                        // `matched.task` — the reminder from before the push — so the
                        // very next sync always saw a destination-side change (#99).
                        let observedReminder = pushOK == nil ? nil : await destination.currentTask(withId: matched.id)
                        syncState.addOrUpdateMapping(
                            obsidianId: obsidianId,
                            remindersId: matched.id,
                            obsidianHash: pushOK == nil ? "" : SyncState.generateTaskHash(task),
                            remindersHash: SyncState.generateTaskHash(observedReminder ?? matched.task),
                            remindersRepeat: observedReminder?.repeatKey
                        )
                    }

                    // Remove from remindersMap so Step 6 doesn't treat it as a new Reminders task
                    remindersMap.removeValue(forKey: matched.id)

                    result.updated += 1
                    result.details.append(SyncLogDetail(
                        action: .updated,
                        taskTitle: task.title,
                        filePath: task.obsidianSource?.filePath,
                        errorMessage: "Reconnected to existing reminder (dedup)"
                    ))
                    continue
                }

                // Queue for batch creation
                let listName = config.resolveTargetList(for: task)
                debugLog("[SyncEngine] Queuing: \"\(task.title)\" → list \"\(listName)\"")
                newTasksToCreate.append((obsidianId: obsidianId, task: task, listName: listName))
            }

            // Batch-create all new tasks (uses batch AppleScript for Things 3)
            if !newTasksToCreate.isEmpty {
                onProgress?("Creating \(newTasksToCreate.count) tasks in \(destination.destinationName)...")
                await createNewTasks(tasks: newTasksToCreate, config: config, result: &result)
            }

            // Step 6: New task writeback — Reminders → Obsidian Inbox
            // Any entries remaining in remindersMap were NOT matched to an Obsidian task
            // and have no existing mapping. These are new tasks created in Reminders.
            if config.enableNewTaskWriteback && !remindersMap.isEmpty {
                onProgress?("Writing back \(remindersMap.count) tasks to Obsidian...")
                debugLog("[SyncEngine] Found \(remindersMap.count) unmatched Reminders tasks for inbox writeback")

                // Build a title→obsidianId index of every task already in the vault.
                // Used to skip the inbox append for reminders whose title already
                // exists somewhere in Obsidian — this is the recurrence-history bug
                // fix described below. Cheap to compute once vs. per-iteration scans.
                //
                // Split by completion state: a reminder only attaches to a vault
                // task in the same state. An open reminder is new work; attaching
                // it to a completed line (a past occurrence of a routine) made the
                // next sync tick the reminder off, strip its repeat and move it to
                // the old line's list. A completed reminder is history; attaching
                // it to an open task made the next sync tick that task off, since
                // completion in Reminders wins.
                var openTitleIndex: [String: String] = [:]
                var completedTitleIndex: [String: String] = [:]
                for (id, task) in obsidianMap {
                    if task.isCompleted {
                        completedTitleIndex[task.title] = id
                    } else {
                        openTitleIndex[task.title] = id
                    }
                }

                // Cutoff computed once per sync — keeps filter decisions stable
                // across all reminders evaluated in the same writeback pass.
                let writebackCutoff = SyncEngine.completedTaskCutoffDate(for: config)

                // Counter for the age-filter log line below — mirrors the source-scan
                // "Filtered out N completed tasks older than N days" pattern.
                var skippedOldCount = 0

                for (remindersId, rTask) in remindersMap {
                    // Skip completed tasks unless configured to sync them
                    if rTask.isCompleted && !config.syncCompletedTasks { continue }

                    // A *completed* occurrence of a natively-recurring reminder is
                    // history, not new work. Apple gives every occurrence a fresh
                    // identifier, so without this each month's completed copy looks
                    // like a brand-new reminder and gets appended to the inbox — one
                    // line per occurrence, forever. A real vault accumulated 140 such
                    // lines (and 67 duplicate reminders) this way. The title-dedup
                    // below catches it only while a matching task still exists in the
                    // vault; this closes it structurally.
                    if rTask.isCompleted, rTask.recurrenceRule != nil {
                        debugLog("[SyncEngine] Skipping inbox writeback for completed recurring occurrence \"\(rTask.title)\"")
                        continue
                    }

                    // CRITICAL: skip reminders whose title already exists anywhere in
                    // the vault. Without this, Apple Reminders' recurring-task history
                    // (each completed occurrence has a fresh calendarItemIdentifier)
                    // gets appended to /Inbox.md on every sync, creating runaway
                    // duplicate accumulation. The reminder is already represented in
                    // Obsidian — usually as a `🔁` recurring task in some other note —
                    // and re-appending it adds noise. We attach the existing
                    // obsidianId to the reminder's mapping instead so subsequent
                    // syncs treat it as already-mapped. (regression: 2026-04-30)
                    //
                    // This block runs BEFORE the age filter below so the mapping
                    // side-effect still fires for old-and-title-matched reminders —
                    // otherwise an old recurring-task occurrence whose title matches
                    // a vault task would skip via age every sync without ever getting
                    // a syncState mapping, and the noisy "Skipped N" count would
                    // include it perpetually.
                    if let existingObsidianId = (rTask.isCompleted ? completedTitleIndex : openTitleIndex)[rTask.title] {
                        if !config.dryRunMode,
                           let matchedObsidianTask = obsidianMap[existingObsidianId] {
                            syncState.addOrUpdateMapping(
                                obsidianId: existingObsidianId,
                                remindersId: remindersId,
                                obsidianHash: SyncState.generateTaskHash(matchedObsidianTask),
                                remindersHash: SyncState.generateTaskHash(rTask)
                            )
                        }
                        debugLog("[SyncEngine] Skipping inbox writeback for \"\(rTask.title)\": title already exists in vault (mapped to existing task)")
                        continue
                    }

                    // Honor maxCompletedTaskAgeDays in both directions. Without this,
                    // old completed reminders bypass the age cutoff via the writeback
                    // path — exactly the symptom #11 was filed for. Runs AFTER the
                    // title-dedup above so the dedup's mapping side-effect is
                    // preserved for old-and-title-matched reminders.
                    if SyncEngine.isCompletedTaskTooOld(rTask, cutoff: writebackCutoff) {
                        skippedOldCount += 1
                        continue
                    }

                    do {
                        if !config.dryRunMode {
                            let newSource = try source.appendNewTask(rTask, config: config)

                            // Re-parse the actual line we just wrote so the stored
                            // obsidianId matches what the next vault scan will produce.
                            // Without this, the tag we add to the line (`#<list>`) makes
                            // the reparsed task's id differ from rTask's id, orphaning
                            // the mapping immediately. (regression: 2026-04-30)
                            let parsedTask = SyncTask.fromObsidianLine(
                                newSource.originalLine,
                                filePath: newSource.filePath,
                                lineNumber: newSource.lineNumber
                            )

                            // Use the parsed task if available; otherwise fall back to
                            // rTask + source (preserves old behavior for edge cases
                            // where parsing fails — e.g. a hypothetical title that
                            // doesn't survive the round-trip).
                            let mappedTask: SyncTask = {
                                if let parsed = parsedTask {
                                    return parsed
                                }
                                var t = rTask
                                t.obsidianSource = newSource
                                return t
                            }()

                            let obsidianId = source.generateTaskId(for: mappedTask)
                            let hash = SyncState.generateTaskHash(mappedTask)
                            syncState.addOrUpdateMapping(
                                obsidianId: obsidianId,
                                remindersId: remindersId,
                                obsidianHash: hash,
                                remindersHash: hash
                            )
                        }

                        result.metadataWrittenBack += 1
                        result.details.append(SyncLogDetail(
                            action: .metadataWriteback,
                            taskTitle: (config.dryRunMode ? "[DRY RUN] " : "") + "→ Inbox: " + rTask.title,
                            filePath: config.inboxFilePath,
                            errorMessage: nil
                        ))
                    } catch {
                        result.errors.append(error)
                        result.details.append(SyncLogDetail(
                            action: .error,
                            taskTitle: rTask.title,
                            filePath: config.inboxFilePath,
                            errorMessage: "Inbox writeback failed: \(error.localizedDescription)"
                        ))
                    }
                }

                if skippedOldCount > 0 {
                    debugLog("[SyncEngine] Skipped \(skippedOldCount) old completed reminders from inbox writeback (older than \(config.maxCompletedTaskAgeDays) days)")
                }
            }

            // Step 7: Save sync state (skip in dry run)
            if !config.dryRunMode {
                syncState.lastSyncDate = Date()
                syncState.save(location: stateLocation, vaultPath: stateVaultPath, profileKey: stateProfileKey)
            }

        } catch {
            debugLog("[SyncEngine] ERROR: \(error.localizedDescription)")
            result.errors.append(error)
            result.details.append(SyncLogDetail(
                action: .error,
                taskTitle: "Sync failed",
                filePath: nil,
                errorMessage: error.localizedDescription
            ))
        }

        debugLog("[SyncEngine] Sync complete: \(result.summary)")
        return result
    }

    // MARK: - Batch Task Creation

    /// Create multiple tasks in the destination, using batch AppleScript for Things 3.
    /// Extracted from performSync to avoid Swift compiler SIL ownership bug in Release mode.
    private func createNewTasks(
        tasks: [(obsidianId: String, task: SyncTask, listName: String)],
        config: SyncConfiguration,
        result: inout SyncResult
    ) async {
        guard !tasks.isEmpty else { return }

        if config.dryRunMode {
            for item in tasks {
                result.created += 1
                result.details.append(SyncLogDetail(
                    action: .created,
                    taskTitle: item.task.title,
                    filePath: item.task.obsidianSource?.filePath,
                    errorMessage: nil
                ))
            }
            return
        }

        // Try batch creation for Things 3
        if let things3 = destination as? Things3Destination {
            let batchSize = 20
            for batchStart in stride(from: 0, to: tasks.count, by: batchSize) {
                if isCancelled { break }
                let batchEnd = min(batchStart + batchSize, tasks.count)
                let batch = Array(tasks[batchStart..<batchEnd])
                let batchInput = batch.map { (task: $0.task, listName: $0.listName) }

                do {
                    let ids = try await things3.createTasksBatch(tasks: batchInput, config: config)
                    for (i, item) in batch.enumerated() {
                        let hash = SyncState.generateTaskHash(item.task)
                        syncState.addOrUpdateMapping(
                            obsidianId: item.obsidianId,
                            remindersId: ids[i],
                            obsidianHash: hash,
                            remindersHash: hash
                        )
                        result.created += 1
                        result.details.append(SyncLogDetail(
                            action: .created,
                            taskTitle: item.task.title,
                            filePath: item.task.obsidianSource?.filePath,
                            errorMessage: nil
                        ))
                    }
                    debugLog("[SyncEngine] Batch created \(batch.count) tasks in Things 3")
                } catch {
                    debugLog("[SyncEngine] Batch create failed, falling back to individual: \(error.localizedDescription)")
                    await createTasksSequentially(tasks: batch, config: config, result: &result)
                }
            }
        } else {
            await createTasksSequentially(tasks: tasks, config: config, result: &result)
        }
    }

    /// Create tasks one at a time (fallback for non-Things 3 destinations or batch failure).
    private func createTasksSequentially(
        tasks: [(obsidianId: String, task: SyncTask, listName: String)],
        config: SyncConfiguration,
        result: inout SyncResult
    ) async {
        for item in tasks {
            if isCancelled { break }
            do {
                let reminderId = try await destination.createTask(
                    from: item.task,
                    inList: item.listName,
                    config: config
                )
                let hash = SyncState.generateTaskHash(item.task)
                let created = item.task.repeatRule == nil ? nil : await destination.currentTask(withId: reminderId)
                syncState.addOrUpdateMapping(
                    obsidianId: item.obsidianId,
                    remindersId: reminderId,
                    obsidianHash: hash,
                    remindersHash: hash,
                    remindersRepeat: created?.repeatKey
                )
                result.created += 1
                result.details.append(SyncLogDetail(
                    action: .created,
                    taskTitle: item.task.title,
                    filePath: item.task.obsidianSource?.filePath,
                    errorMessage: nil
                ))
            } catch {
                result.errors.append(error)
                result.details.append(SyncLogDetail(
                    action: .error,
                    taskTitle: item.task.title,
                    filePath: item.task.obsidianSource?.filePath,
                    errorMessage: error.localizedDescription
                ))
            }
        }
    }

    // MARK: - Conflict Resolution (simplified - Obsidian always wins)

    func resolveConflict(_ conflict: SyncConflict, with resolution: SyncConflict.ConflictResolutionChoice, config: SyncConfiguration) async throws {
        guard let remindersId = conflict.remindersVersion.remindersId else {
            throw SyncError.missingSourceInfo
        }

        let obsidianId = source.generateTaskId(for: conflict.obsidianVersion)

        // Always use source version for destination
        try await destination.updateTask(
            withId: remindersId,
            from: conflict.obsidianVersion,
            config: config
        )
        let hash = SyncState.generateTaskHash(conflict.obsidianVersion)
        syncState.addOrUpdateMapping(
            obsidianId: obsidianId,
            remindersId: remindersId,
            obsidianHash: hash,
            remindersHash: hash
        )

        syncState.save(location: stateLocation, vaultPath: stateVaultPath, profileKey: stateProfileKey)
    }

    // MARK: - Date Comparison

    /// Compare two optional dates by day only (ignoring time components).
    /// Returns true if both are nil, or both represent the same calendar day.
    private func datesAreEqualByDay(_ a: Date?, _ b: Date?) -> Bool {
        switch (a, b) {
        case (.none, .none): return true
        case (.some, .none), (.none, .some): return false
        case (.some(let d1), .some(let d2)):
            return Calendar.current.isDate(d1, inSameDayAs: d2)
        }
    }

    // MARK: - Utilities

    func getLastSyncDate() -> Date? {
        return syncState.lastSyncDate
    }

    func resetSyncState() {
        syncState = SyncState()
        syncState.save(location: stateLocation, vaultPath: stateVaultPath, profileKey: stateProfileKey)
    }
}

// MARK: - DateFormatter Extension

extension DateFormatter {
    static let obsidianDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

// MARK: - Errors

enum SyncError: LocalizedError {
    case noVaultConfigured
    case missingSourceInfo
    case massDeletionBlocked(count: Int, limit: Int)
    case conflictNotResolved
    case syncAlreadyInProgress
    case syncCancelled
    case vaultPathNotFound(String)
    case notAnObsidianVault(String)
    case safetyAbort(String)
    case reconnectUpdateFailed(String)

    var errorDescription: String? {
        switch self {
        case .noVaultConfigured:
            return "No vault path configured"
        case .missingSourceInfo:
            return "Task is missing source information required for sync"
        case .massDeletionBlocked(let count, let limit):
            return "Refused to delete \(count) items in one sync (limit \(limit)). Nothing was removed — this usually means the scan narrowed rather than that you deleted that many tasks."
        case .conflictNotResolved:
            return "Conflict must be resolved before continuing"
        case .syncAlreadyInProgress:
            return "A sync operation is already in progress"
        case .syncCancelled:
            return "Sync was cancelled"
        case .vaultPathNotFound(let path):
            return "Vault path not found: \(path)"
        case .notAnObsidianVault(let path):
            return "Path does not appear to be an Obsidian vault (missing .obsidian directory): \(path)"
        case .safetyAbort(let message):
            return "Safety abort: \(message)"
        case .reconnectUpdateFailed(let title):
            return "Failed to update reconnected reminder \"\(title)\"; will retry on next sync"
        }
    }
}
