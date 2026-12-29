import Foundation
import SwiftUI

/// Configurable YAML field name mapping for TaskNotes (#19).
/// Lets users specify which frontmatter field names map to Remindian properties.
struct TaskNotesFieldMapping: Codable, Equatable {
    var title: String = "title"
    var status: String = "status"
    var priority: String = "priority"
    var due: String = "due"
    var scheduled: String = "scheduled"
    var completedDate: String = "completedDate"
    var tags: String = "tags"
    var project: String = "project"
    var context: String = "context"

    /// Returns all custom field names as a lookup dictionary (lowercased key → property name).
    ///
    /// Built defensively rather than as a dictionary literal: blank names are
    /// ignored, and if two fields are mapped to the same (case-insensitive) name
    /// the first one wins. A dictionary *literal* with colliding keys is a fatal
    /// runtime error (`EXC_BREAKPOINT`) — and the field names are free-text user
    /// input, so two blanked-out fields (both "") or two identical entries used to
    /// crash every launch sync and brick the app (#80). Never build this from a
    /// literal of user-entered keys.
    var fieldLookup: [String: String] {
        let entries: [(String, String)] = [
            (title, "title"),
            (status, "status"),
            (priority, "priority"),
            (due, "due"),
            (scheduled, "scheduled"),
            (completedDate, "completedDate"),
            (tags, "tags"),
            (project, "project"),
            (context, "context"),
        ]
        var lookup: [String: String] = [:]
        lookup.reserveCapacity(entries.count)
        for (rawName, property) in entries {
            let key = rawName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, lookup[key] == nil else { continue }
            lookup[key] = property
        }
        return lookup
    }
}

/// Configuration for the sync behavior
class SyncConfiguration: ObservableObject, Codable {
    @Published var vaultPath: String
    @Published var syncIntervalMinutes: Int
    @Published var enableAutoSync: Bool
    @Published var syncOnLaunch: Bool
    @Published var listMappings: [ListMapping]
    @Published var headingMappings: [HeadingMapping]
    /// Route every task of a note carrying a tag (frontmatter or body text) to a
    /// list, wherever the note lives (#96). Reuses `ListMapping`: `obsidianTag`
    /// is the note's tag.
    @Published var noteTagMappings: [ListMapping]
    /// When a task's tag has no mapping, use the tag's name as the list (creating
    /// it if needed). On by default because that is how routing has always worked;
    /// off sends such tasks to the default list instead (#103).
    @Published var unmappedTagsCreateLists: Bool
    @Published var defaultList: String
    @Published var taskFilesPattern: String
    @Published var excludedFolders: [String]
    @Published var includedFolders: [String]  // Whitelist: if non-empty, ONLY scan these folders
    /// Only scan notes carrying one of these tags (frontmatter `tags:` or an
    /// inline `#tag`). Empty = every note. Like the folder whitelist this narrows
    /// the synced set, so tasks in notes that stop matching are treated as removed
    /// and their reminders are deleted — see the note on `includedFolders`.
    @Published var includedNoteTags: [String]
    @Published var syncCompletedTasks: Bool
    @Published var deleteCompletedAfterDays: Int?
    @Published var conflictResolution: ConflictResolution
    @Published var includeDueTime: Bool
    /// Add an alarm to synced Apple Reminders so they actually notify (#6).
    /// Off by default — existing installs are unchanged. When on, a reminder
    /// with a due date gets an alarm at its time (if any), else at `reminderAlarmHour`.
    @Published var addReminderAlarm: Bool
    /// Hour of day (0–23) for alarms on all-day (date-only) due dates. Default 9.
    @Published var reminderAlarmHour: Int
    @Published var hideDockIcon: Bool
    @Published var forceDarkIcon: Bool
    /// Show a count of due/overdue tasks on the menu-bar icon. (menu-bar badge)
    @Published var showMenuBarTaskCount: Bool
    @Published var dryRunMode: Bool
    @Published var enableCompletionWriteback: Bool
    @Published var enableDueDateWriteback: Bool
    @Published var enableStartDateWriteback: Bool
    @Published var enablePriorityWriteback: Bool
    @Published var enableNewTaskWriteback: Bool
    @Published var enableTagWriteback: Bool
    @Published var inboxFilePath: String
    @Published var enableFileWatcher: Bool
    @Published var enableNotifications: Bool
    @Published var globalHotKeyEnabled: Bool
    @Published var globalHotKeyCode: UInt32
    @Published var globalHotKeyModifiers: UInt32

    // MARK: - Source & Destination Selection
    @Published var taskSourceType: TaskSourceType
    @Published var taskDestinationType: TaskDestinationType
    @Published var things3AuthToken: String
    @Published var taskNotesFolder: String  // Relative path within vault (e.g., "tasks")
    @Published var taskNotesIntegrationMode: String  // "cli", "file", or "http"
    @Published var taskNotesMtnPath: String  // User-configured path to mtn binary
    @Published var taskNotesApiUrl: String  // HTTP API base URL (e.g., http://localhost:8080)
    /// Bearer token for the TaskNotes HTTP API — mandatory since TaskNotes 4.13 (#101).
    @Published var taskNotesApiToken: String
    @Published var launchAtLogin: Bool
    @Published var maxCompletedTaskAgeDays: Int  // 0 = no limit, >0 = skip completed tasks older than N days
    /// How indented sub-tasks are handled. Defaults to the historic behaviour
    /// (each becomes its own reminder). See `SubtaskHandling`.
    @Published var subtaskHandling: SubtaskHandling

    /// Refuse a sync that would delete more than this many destination items at
    /// once. `0` = no limit. Deleting is the only irreversible thing a sync does,
    /// and a large batch almost always means the scan narrowed (moved vault, new
    /// filter) rather than that the user really deleted that many tasks.
    @Published var maxDeletionsPerSync: Int

    /// Only sync tasks due within this many days. `0` = no horizon (sync everything).
    /// Tasks with **no** due date are always synced — a horizon is about how far
    /// ahead you want to look, not a way to drop undated work. Note that raising
    /// then lowering the horizon removes the now-out-of-range reminders, because
    /// the destination mirrors whatever is in scope.
    @Published var maxDueDateHorizonDays: Int
    @Published var syncedRemindersLists: [String]  // Empty = sync all lists, non-empty = only these lists
    @Published var excludedRemindersLists: [String]  // Lists to always exclude from sync (e.g., Groceries)
    /// Also skip reminders in excluded lists that were synced before the list
    /// was excluded. Off by default: those keep syncing (so completions still
    /// write back), which also means Remindian keeps updating and re-routing
    /// them. Turn on to leave excluded lists, e.g. shared ones, untouched.
    @Published var ignoreExcludedListsCompletely: Bool
    @Published var addTaskLinkToReminders: Bool  // Add obsidian:// link to Reminders URL field
    // Whether to ALSO append the obsidian:// URL into the reminder's notes
    // body. Pre-v5.10 always did this as a "fallback for clients that don't
    // show the URL field" — but Apple Reminders on macOS/iOS displays the URL
    // field as a clean clickable Obsidian icon, and the long percent-encoded
    // URL in notes was just visual clutter (#69). Defaults to `false`, so
    // existing users get the cleaner display on their next sync; users who
    // still want the notes-side fallback (e.g. for older clients) can re-enable.
    @Published var appendTaskLinkToNotes: Bool

    /// Write a `Tags: #a #b` line into each reminder's notes. On by default — Apple
    /// exposes no API for Reminders' native tags, so the notes are the only place
    /// tags can be shown. Turning it off also turns off tag writeback, which reads
    /// tags *from* that line and would otherwise conclude every tag was removed.
    @Published var writeTagsToReminderNotes: Bool

    /// Where the sync-state mapping table is stored. (#15) See `SyncStateLocation`.
    @Published var syncStateLocation: SyncStateLocation

    /// Token dialect for the Generic Markdown source (#27). See `GenericMarkdownSettings`.
    @Published var genericMarkdown: GenericMarkdownSettings

    // MARK: - TaskNotes Custom Status Mapping (#10)
    @Published var taskNotesCompletedStatuses: [String]  // Statuses that mean "completed" (e.g., ["done", "completed", "cancelled"])
    @Published var taskNotesOpenStatus: String  // Status to write when marking incomplete (default: "open")
    @Published var taskNotesDoneStatus: String  // Status to write when marking complete (default: "done")

    // MARK: - Obsidian Tasks Custom Status Markers (#63)
    //
    // Single-character markers inside the checkbox brackets that classify a
    // task as "open" or "completed". Mirrors the TaskNotes status mapping above.
    //
    // Default `[" "]` open / `["x", "X"]` completed matches the v5.8.x
    // behavior exactly — existing users see no change. Users with the
    // Obsidian Task-Board plugin can add `/`, `?`, `<` for "in progress",
    // "waiting", "ready", and `-` for "cancelled" (typically mapped to
    // completed). Each entry must be a single character.
    @Published var obsidianTasksOpenMarkers: [String]
    @Published var obsidianTasksCompletedMarkers: [String]
    // Markers that mean "this isn't a task at all — ignore the entire line".
    // Used by plugin patterns like `[i]` for informational entries that look
    // like checkbox lines but shouldn't sync as reminders (#70). Default empty
    // — backwards-compatible. If a marker appears in both this list and one
    // of the open/completed lists, ignored wins (safer default — see the
    // tests in V5_10_1_IgnoredMarkersTests).
    @Published var obsidianTasksIgnoredMarkers: [String]

    // MARK: - TaskNotes Field Mapping (#19)
    @Published var taskNotesFieldMapping: TaskNotesFieldMapping  // Map YAML field names to Remindian properties

    // MARK: - TaskNotes List Field (#20)
    @Published var taskNotesListField: String  // Which field determines Reminders list ("tags", "project", "context", or custom)
    /// A tag automatically added to every note Remindian creates in TaskNotes from
    /// a reminder (e.g. "task"). Empty = none. (#78)
    @Published var taskNotesDefaultTag: String

    // MARK: - File Path Mappings (#37)
    @Published var filePathMappings: [FileMapping]  // Map specific files to specific destination lists

    // MARK: - Folder Path Mappings (#40)
    @Published var folderPathMappings: [FolderMapping]  // Map entire folders to specific destination lists

    // MARK: - Dataview Inline Fields (#41)
    @Published var enableDataviewFormat: Bool  // Also parse [key::value] inline fields from tasks

    // MARK: - Tag Exclusion (#47)
    @Published var excludedTags: [String]  // Tags to exclude from sync (e.g., ["Routine", "SomeDay"])

    // MARK: - Global Filter (#36)
    @Published var globalFilter: String  // Text that must appear in the file/section for tasks to be synced (e.g., "#task" for Obsidian Tasks global filter)
    /// Remove the global-filter text from the title sent to the destination (#89).
    /// A non-tag filter like `TODO` otherwise shows up in every reminder title.
    /// (Tag filters such as `#task` are already stripped, since tags never
    /// appear in titles.) Off by default so existing titles don't change unless
    /// asked. The source Markdown line is never modified.
    @Published var stripGlobalFilterFromTitle: Bool

    // MARK: - Todoist
    @Published var todoistApiToken: String

    // MARK: - TickTick (OAuth)
    @Published var tickTickAccessToken: String
    @Published var tickTickRefreshToken: String
    @Published var tickTickTokenExpiry: Date?

    // MARK: - Asana
    @Published var asanaApiToken: String

    // MARK: - Linear
    @Published var linearApiKey: String

    // MARK: - Calendar Feed (.ics)
    @Published var calendarFeedOutputPath: String
    @Published var calendarFeedName: String

    enum TaskSourceType: String, Codable, CaseIterable {
        case obsidianTasks = "obsidianTasks"
        case taskNotes = "taskNotes"
        case genericMarkdown = "genericMarkdown"

        var displayName: String {
            switch self {
            case .obsidianTasks: return "Obsidian Tasks"
            case .taskNotes: return "TaskNotes"
            case .genericMarkdown: return "Generic Markdown (NotePlan, etc.)"
            }
        }
    }

    /// Configurable token dialect for the Generic Markdown source (#27).
    ///
    /// Lets Remindian read plain-markdown task tools that aren't Obsidian Tasks
    /// — NotePlan, and any tool that puts dates/priority on the task line with a
    /// configurable prefix. Defaults match NotePlan: due `>2025-01-20`, done
    /// `@done(2025-01-20)`, priority `!`, `!!`, `!!!`. Empty token = that field
    /// is disabled (not parsed, not written).
    ///
    /// Date tokens accept both bare (`>2025-01-20`) and parenthesized
    /// (`@done(2025-01-20)`) forms, so one model covers both styles.
    ///
    /// This is intentionally separate from the Obsidian-Tasks emoji parser: the
    /// proven Obsidian path is untouched, so adding dialect support carries no
    /// regression risk for existing users. Recurrence is not parsed in this
    /// dialect (varies too much between tools); completion, dates, priority and
    /// new-task writeback are supported.
    struct GenericMarkdownSettings: Codable, Equatable {
        var fileExtensions: [String]
        var openMarkers: [String]
        var completedMarkers: [String]
        var dueToken: String
        var startToken: String
        var scheduledToken: String
        var doneToken: String
        var priorityHighToken: String
        var priorityMediumToken: String
        var priorityLowToken: String

        init(
            fileExtensions: [String] = ["md", "txt"],
            openMarkers: [String] = [" "],
            completedMarkers: [String] = ["x", "X"],
            dueToken: String = ">",
            startToken: String = "",
            scheduledToken: String = "",
            doneToken: String = "@done",
            priorityHighToken: String = "!!!",
            priorityMediumToken: String = "!!",
            priorityLowToken: String = "!"
        ) {
            self.fileExtensions = fileExtensions
            self.openMarkers = openMarkers
            self.completedMarkers = completedMarkers
            self.dueToken = dueToken
            self.startToken = startToken
            self.scheduledToken = scheduledToken
            self.doneToken = doneToken
            self.priorityHighToken = priorityHighToken
            self.priorityMediumToken = priorityMediumToken
            self.priorityLowToken = priorityLowToken
        }
    }

    enum TaskDestinationType: String, Codable, CaseIterable {
        case appleReminders = "appleReminders"
        case things3 = "things3"
        case todoist = "todoist"
        case tickTick = "tickTick"
        case asana = "asana"
        case linear = "linear"
        case calendarFeed = "calendarFeed"

        var displayName: String {
            switch self {
            case .appleReminders: return "Apple Reminders"
            case .things3: return "Things 3"
            case .todoist: return "Todoist"
            case .tickTick: return "TickTick"
            case .asana: return "Asana"
            case .linear: return "Linear"
            case .calendarFeed: return "Calendar Feed (.ics)"
            }
        }
    }

    /// What to do with indented sub-tasks under a parent task.
    ///
    /// Real parent/child nesting at the destination is **not possible** for the
    /// two main targets: EventKit exposes no parent/child API for reminders, and
    /// Things 3 checklist items aren't reachable over AppleScript. So the choice
    /// is between three honest compromises rather than true nesting.
    enum SubtaskHandling: String, Codable, CaseIterable {
        /// Each indented task becomes its own independent reminder (historic behaviour).
        case separate
        /// Indented tasks are not synced at all — only top-level tasks become reminders.
        case skip
        /// Indented tasks are folded into the parent reminder's notes as a checklist.
        /// One-way: ticking an item in the notes can't be read back.
        case inNotes

        var displayName: String {
            switch self {
            case .separate: return "Sync as separate reminders"
            case .skip:     return "Don't sync subtasks"
            case .inNotes:  return "Show in the parent's notes"
            }
        }
    }

    struct ListMapping: Codable, Identifiable, Equatable {
        var id = UUID()
        var obsidianTag: String
        var remindersList: String
    }

    /// Route tasks under a Markdown heading (for example, `## Work`) to a list.
    struct HeadingMapping: Codable, Identifiable, Equatable {
        var id = UUID()
        var heading: String
        var remindersList: String
    }

    /// Normalize either a heading's displayed text (`Work`) or Markdown form
    /// (`## Work`) for comparisons and storage.
    static func normalizedHeading(_ value: String) -> String {
        var result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        result = result.replacingOccurrences(of: "^#{1,6}\\s+", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\s+#+\\s*$", with: "", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct FileMapping: Codable, Identifiable, Equatable {
        var id = UUID()
        var filePath: String        // Relative path within vault (e.g., "Projects/Work.md")
        var remindersList: String
    }

    struct FolderMapping: Codable, Identifiable, Equatable {
        var id = UUID()
        var folderPath: String      // Relative folder path within vault (e.g., "Projects/Work")
        var remindersList: String
    }

    enum ConflictResolution: String, Codable, CaseIterable {
        case obsidianWins = "obsidian"

        var displayName: String {
            switch self {
            case .obsidianWins: return "Obsidian is source of truth"
            }
        }
    }

    /// Where `sync_state.json` (the Obsidian↔destination mapping table) is
    /// stored. (#15)
    ///
    /// - `.applicationSupport` (default): `~/Library/Application Support/Remindian`.
    ///   Per-machine — each Mac keeps its own mappings. The original behavior.
    /// - `.vault`: `<vault>/.remindian/sync_state.json`. Because the state file
    ///   lives inside the vault, whatever the user already uses to sync the
    ///   vault across machines (Obsidian Sync, iCloud Drive, Dropbox, git…)
    ///   also carries the mappings — so a second Mac reuses the existing
    ///   reminders instead of recreating duplicates. Requires no extra
    ///   entitlement: the app already writes task files into the vault.
    ///
    /// iCloud-container storage is intentionally NOT offered: it needs a paid
    /// Apple Developer membership and a provisioned ubiquity container, which
    /// can't be tested/shipped reliably right now. The `.vault` option achieves
    /// the same multi-device outcome through the user's existing vault sync.
    enum SyncStateLocation: String, Codable, CaseIterable {
        case applicationSupport = "appSupport"
        case vault

        var displayName: String {
            switch self {
            case .applicationSupport: return "Application Support (this Mac only)"
            case .vault: return "Inside vault (.remindian — shared across devices)"
            }
        }
    }

    enum CodingKeys: String, CodingKey {
        case vaultPath, syncIntervalMinutes, enableAutoSync, syncOnLaunch
        case listMappings, headingMappings, noteTagMappings, unmappedTagsCreateLists, defaultList, taskFilesPattern, excludedFolders, includedFolders, includedNoteTags
        case syncCompletedTasks, deleteCompletedAfterDays, conflictResolution
        case includeDueTime, addReminderAlarm, reminderAlarmHour, hideDockIcon, forceDarkIcon, showMenuBarTaskCount, dryRunMode, enableCompletionWriteback
        case enableDueDateWriteback, enableStartDateWriteback, enablePriorityWriteback
        case enableNewTaskWriteback, enableTagWriteback, inboxFilePath, enableFileWatcher
        case enableNotifications, globalHotKeyEnabled, globalHotKeyCode, globalHotKeyModifiers
        case taskSourceType, taskDestinationType, things3AuthToken, taskNotesFolder, taskNotesIntegrationMode
        case taskNotesMtnPath, taskNotesApiUrl, taskNotesApiToken
        case launchAtLogin, maxCompletedTaskAgeDays, maxDueDateHorizonDays, subtaskHandling, maxDeletionsPerSync, syncedRemindersLists, excludedRemindersLists, addTaskLinkToReminders, appendTaskLinkToNotes, writeTagsToReminderNotes
        case ignoreExcludedListsCompletely
        case syncStateLocation, genericMarkdown
        case taskNotesCompletedStatuses, taskNotesOpenStatus, taskNotesDoneStatus
        case obsidianTasksOpenMarkers, obsidianTasksCompletedMarkers, obsidianTasksIgnoredMarkers
        case taskNotesFieldMapping, taskNotesListField, taskNotesDefaultTag
        case filePathMappings
        case folderPathMappings
        case enableDataviewFormat
        case excludedTags
        case globalFilter, stripGlobalFilterFromTitle
        case todoistApiToken
        case tickTickAccessToken, tickTickRefreshToken, tickTickTokenExpiry
        case asanaApiToken
        case linearApiKey
        case calendarFeedOutputPath, calendarFeedName
    }

    init(
        vaultPath: String = "",
        syncIntervalMinutes: Int = 5,
        // Default OFF so a fresh install doesn't start mass-creating destination
        // tasks before the user has reviewed mappings (#62.4). Existing users
        // keep whatever they had persisted in their config — only fresh installs
        // (or the in-memory default before first save) pick up the new default.
        enableAutoSync: Bool = false,
        syncOnLaunch: Bool = true,
        listMappings: [ListMapping] = [],
        headingMappings: [HeadingMapping] = [],
        noteTagMappings: [ListMapping] = [],
        unmappedTagsCreateLists: Bool = true,
        defaultList: String = "Reminders",
        taskFilesPattern: String = "**/*.md",
        excludedFolders: [String] = [".obsidian", ".git", ".trash"],
        includedFolders: [String] = [],
        includedNoteTags: [String] = [],
        syncCompletedTasks: Bool = true,
        deleteCompletedAfterDays: Int? = nil,
        conflictResolution: ConflictResolution = .obsidianWins,
        includeDueTime: Bool = false,
        addReminderAlarm: Bool = false,
        reminderAlarmHour: Int = 9,
        hideDockIcon: Bool = false,
        showMenuBarTaskCount: Bool = true,
        dryRunMode: Bool = false,
        enableCompletionWriteback: Bool = true,
        enableDueDateWriteback: Bool = false,
        enableStartDateWriteback: Bool = false,
        enablePriorityWriteback: Bool = false,
        enableNewTaskWriteback: Bool = false,
        enableTagWriteback: Bool = false,
        inboxFilePath: String = "Inbox.md",
        enableFileWatcher: Bool = false,
        enableNotifications: Bool = true,
        forceDarkIcon: Bool = false,
        globalHotKeyEnabled: Bool = false,
        globalHotKeyCode: UInt32 = 1, // kVK_ANSI_S
        globalHotKeyModifiers: UInt32 = 0x0D00, // cmd + shift + option
        taskSourceType: TaskSourceType = .obsidianTasks,
        taskDestinationType: TaskDestinationType = .appleReminders,
        things3AuthToken: String = "",
        taskNotesFolder: String = "",
        taskNotesIntegrationMode: String = "cli",
        taskNotesMtnPath: String = "",
        taskNotesApiUrl: String = "http://localhost:8080",
        taskNotesApiToken: String = "",
        launchAtLogin: Bool = false,
        maxCompletedTaskAgeDays: Int = 0,
        maxDueDateHorizonDays: Int = 0,
        maxDeletionsPerSync: Int = 25,
        subtaskHandling: SubtaskHandling = .separate,
        syncedRemindersLists: [String] = [],
        excludedRemindersLists: [String] = [],
        ignoreExcludedListsCompletely: Bool = false,
        excludedTags: [String] = [],
        addTaskLinkToReminders: Bool = true,
        appendTaskLinkToNotes: Bool = false,
        writeTagsToReminderNotes: Bool = true,
        syncStateLocation: SyncStateLocation = .applicationSupport,
        genericMarkdown: GenericMarkdownSettings = GenericMarkdownSettings(),
        taskNotesCompletedStatuses: [String] = ["done", "completed", "cancelled"],
        taskNotesOpenStatus: String = "open",
        taskNotesDoneStatus: String = "done",
        obsidianTasksOpenMarkers: [String] = [" "],
        obsidianTasksCompletedMarkers: [String] = ["x", "X"],
        obsidianTasksIgnoredMarkers: [String] = [],
        taskNotesFieldMapping: TaskNotesFieldMapping = TaskNotesFieldMapping(),
        taskNotesListField: String = "tags",
        taskNotesDefaultTag: String = "",
        filePathMappings: [FileMapping] = [],
        folderPathMappings: [FolderMapping] = [],
        enableDataviewFormat: Bool = false,
        globalFilter: String = "",
        stripGlobalFilterFromTitle: Bool = false,
        todoistApiToken: String = "",
        tickTickAccessToken: String = "",
        tickTickRefreshToken: String = "",
        tickTickTokenExpiry: Date? = nil,
        asanaApiToken: String = "",
        linearApiKey: String = "",
        calendarFeedOutputPath: String = "",
        calendarFeedName: String = "Remindian Tasks"
    ) {
        self.vaultPath = vaultPath
        self.syncIntervalMinutes = syncIntervalMinutes
        self.enableAutoSync = enableAutoSync
        self.syncOnLaunch = syncOnLaunch
        self.listMappings = listMappings
        self.headingMappings = headingMappings
        self.noteTagMappings = noteTagMappings
        self.unmappedTagsCreateLists = unmappedTagsCreateLists
        self.defaultList = defaultList
        self.taskFilesPattern = taskFilesPattern
        self.excludedFolders = excludedFolders
        self.includedFolders = includedFolders
        self.includedNoteTags = includedNoteTags
        self.syncCompletedTasks = syncCompletedTasks
        self.deleteCompletedAfterDays = deleteCompletedAfterDays
        self.conflictResolution = conflictResolution
        self.includeDueTime = includeDueTime
        self.addReminderAlarm = addReminderAlarm
        self.reminderAlarmHour = reminderAlarmHour
        self.hideDockIcon = hideDockIcon
        self.forceDarkIcon = forceDarkIcon
        self.showMenuBarTaskCount = showMenuBarTaskCount
        self.dryRunMode = dryRunMode
        self.enableCompletionWriteback = enableCompletionWriteback
        self.enableDueDateWriteback = enableDueDateWriteback
        self.enableStartDateWriteback = enableStartDateWriteback
        self.enablePriorityWriteback = enablePriorityWriteback
        self.enableNewTaskWriteback = enableNewTaskWriteback
        self.enableTagWriteback = enableTagWriteback
        self.inboxFilePath = inboxFilePath
        self.enableFileWatcher = enableFileWatcher
        self.enableNotifications = enableNotifications
        self.globalHotKeyEnabled = globalHotKeyEnabled
        self.globalHotKeyCode = globalHotKeyCode
        self.globalHotKeyModifiers = globalHotKeyModifiers
        self.taskSourceType = taskSourceType
        self.taskDestinationType = taskDestinationType
        self.things3AuthToken = things3AuthToken
        self.taskNotesFolder = taskNotesFolder
        self.taskNotesIntegrationMode = taskNotesIntegrationMode
        self.taskNotesMtnPath = taskNotesMtnPath
        self.taskNotesApiUrl = taskNotesApiUrl
        self.taskNotesApiToken = taskNotesApiToken
        self.launchAtLogin = launchAtLogin
        self.maxCompletedTaskAgeDays = maxCompletedTaskAgeDays
        self.maxDueDateHorizonDays = maxDueDateHorizonDays
        self.maxDeletionsPerSync = maxDeletionsPerSync
        self.subtaskHandling = subtaskHandling
        self.syncedRemindersLists = syncedRemindersLists
        self.excludedRemindersLists = excludedRemindersLists
        self.ignoreExcludedListsCompletely = ignoreExcludedListsCompletely
        self.excludedTags = excludedTags
        self.addTaskLinkToReminders = addTaskLinkToReminders
        self.appendTaskLinkToNotes = appendTaskLinkToNotes
        self.writeTagsToReminderNotes = writeTagsToReminderNotes
        self.syncStateLocation = syncStateLocation
        self.genericMarkdown = genericMarkdown
        self.taskNotesCompletedStatuses = taskNotesCompletedStatuses
        self.taskNotesOpenStatus = taskNotesOpenStatus
        self.taskNotesDoneStatus = taskNotesDoneStatus
        self.obsidianTasksOpenMarkers = obsidianTasksOpenMarkers
        self.obsidianTasksCompletedMarkers = obsidianTasksCompletedMarkers
        self.obsidianTasksIgnoredMarkers = obsidianTasksIgnoredMarkers
        self.taskNotesFieldMapping = taskNotesFieldMapping
        self.taskNotesListField = taskNotesListField
        self.taskNotesDefaultTag = taskNotesDefaultTag
        self.filePathMappings = filePathMappings
        self.folderPathMappings = folderPathMappings
        self.enableDataviewFormat = enableDataviewFormat
        self.globalFilter = globalFilter
        self.stripGlobalFilterFromTitle = stripGlobalFilterFromTitle
        self.todoistApiToken = todoistApiToken
        self.tickTickAccessToken = tickTickAccessToken
        self.tickTickRefreshToken = tickTickRefreshToken
        self.tickTickTokenExpiry = tickTickTokenExpiry
        self.asanaApiToken = asanaApiToken
        self.linearApiKey = linearApiKey
        self.calendarFeedOutputPath = calendarFeedOutputPath
        self.calendarFeedName = calendarFeedName
    }

    required init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        vaultPath = try container.decode(String.self, forKey: .vaultPath)
        // Clamp on decode so a corrupt/hand-edited profiles.json can't carry an
        // absurd value that later overflows `minutes * 60` (#80 crash class). The UI
        // only offers 1–60, so a 1-minute floor / 1-day ceiling is invisible in practice.
        syncIntervalMinutes = min(max(1, try container.decode(Int.self, forKey: .syncIntervalMinutes)), 24 * 60)
        enableAutoSync = try container.decode(Bool.self, forKey: .enableAutoSync)
        syncOnLaunch = try container.decode(Bool.self, forKey: .syncOnLaunch)
        listMappings = try container.decode([ListMapping].self, forKey: .listMappings)
        headingMappings = try container.decodeIfPresent([HeadingMapping].self, forKey: .headingMappings) ?? []
        noteTagMappings = try container.decodeIfPresent([ListMapping].self, forKey: .noteTagMappings) ?? []
        unmappedTagsCreateLists = try container.decodeIfPresent(Bool.self, forKey: .unmappedTagsCreateLists) ?? true
        defaultList = try container.decode(String.self, forKey: .defaultList)
        taskFilesPattern = try container.decode(String.self, forKey: .taskFilesPattern)
        excludedFolders = try container.decode([String].self, forKey: .excludedFolders)
        includedFolders = try container.decodeIfPresent([String].self, forKey: .includedFolders) ?? []
        includedNoteTags = try container.decodeIfPresent([String].self, forKey: .includedNoteTags) ?? []
        syncCompletedTasks = try container.decode(Bool.self, forKey: .syncCompletedTasks)
        deleteCompletedAfterDays = try container.decodeIfPresent(Int.self, forKey: .deleteCompletedAfterDays)
        conflictResolution = try container.decode(ConflictResolution.self, forKey: .conflictResolution)
        includeDueTime = try container.decodeIfPresent(Bool.self, forKey: .includeDueTime) ?? false
        addReminderAlarm = try container.decodeIfPresent(Bool.self, forKey: .addReminderAlarm) ?? false
        reminderAlarmHour = try container.decodeIfPresent(Int.self, forKey: .reminderAlarmHour) ?? 9
        hideDockIcon = try container.decodeIfPresent(Bool.self, forKey: .hideDockIcon) ?? false
        forceDarkIcon = try container.decodeIfPresent(Bool.self, forKey: .forceDarkIcon) ?? false
        showMenuBarTaskCount = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarTaskCount) ?? true
        dryRunMode = try container.decodeIfPresent(Bool.self, forKey: .dryRunMode) ?? false
        enableCompletionWriteback = try container.decodeIfPresent(Bool.self, forKey: .enableCompletionWriteback) ?? true
        enableDueDateWriteback = try container.decodeIfPresent(Bool.self, forKey: .enableDueDateWriteback) ?? false
        enableStartDateWriteback = try container.decodeIfPresent(Bool.self, forKey: .enableStartDateWriteback) ?? false
        enablePriorityWriteback = try container.decodeIfPresent(Bool.self, forKey: .enablePriorityWriteback) ?? false
        enableNewTaskWriteback = try container.decodeIfPresent(Bool.self, forKey: .enableNewTaskWriteback) ?? false
        enableTagWriteback = try container.decodeIfPresent(Bool.self, forKey: .enableTagWriteback) ?? false
        inboxFilePath = try container.decodeIfPresent(String.self, forKey: .inboxFilePath) ?? "Inbox.md"
        enableFileWatcher = try container.decodeIfPresent(Bool.self, forKey: .enableFileWatcher) ?? false
        enableNotifications = try container.decodeIfPresent(Bool.self, forKey: .enableNotifications) ?? true
        globalHotKeyEnabled = try container.decodeIfPresent(Bool.self, forKey: .globalHotKeyEnabled) ?? false
        globalHotKeyCode = try container.decodeIfPresent(UInt32.self, forKey: .globalHotKeyCode) ?? 1
        globalHotKeyModifiers = try container.decodeIfPresent(UInt32.self, forKey: .globalHotKeyModifiers) ?? 0x0D00
        taskSourceType = try container.decodeIfPresent(TaskSourceType.self, forKey: .taskSourceType) ?? .obsidianTasks
        taskDestinationType = try container.decodeIfPresent(TaskDestinationType.self, forKey: .taskDestinationType) ?? .appleReminders
        things3AuthToken = try container.decodeIfPresent(String.self, forKey: .things3AuthToken) ?? ""
        taskNotesFolder = try container.decodeIfPresent(String.self, forKey: .taskNotesFolder) ?? ""
        taskNotesIntegrationMode = try container.decodeIfPresent(String.self, forKey: .taskNotesIntegrationMode) ?? "cli"
        taskNotesMtnPath = try container.decodeIfPresent(String.self, forKey: .taskNotesMtnPath) ?? ""
        taskNotesApiUrl = try container.decodeIfPresent(String.self, forKey: .taskNotesApiUrl) ?? "http://localhost:8080"
        taskNotesApiToken = try container.decodeIfPresent(String.self, forKey: .taskNotesApiToken) ?? ""
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        maxCompletedTaskAgeDays = try container.decodeIfPresent(Int.self, forKey: .maxCompletedTaskAgeDays) ?? 0
        maxDueDateHorizonDays = max(0, try container.decodeIfPresent(Int.self, forKey: .maxDueDateHorizonDays) ?? 0)
        maxDeletionsPerSync = max(0, try container.decodeIfPresent(Int.self, forKey: .maxDeletionsPerSync) ?? 25)
        subtaskHandling = try container.decodeIfPresent(SubtaskHandling.self, forKey: .subtaskHandling) ?? .separate
        syncedRemindersLists = try container.decodeIfPresent([String].self, forKey: .syncedRemindersLists) ?? []
        excludedRemindersLists = try container.decodeIfPresent([String].self, forKey: .excludedRemindersLists) ?? []
        ignoreExcludedListsCompletely = try container.decodeIfPresent(Bool.self, forKey: .ignoreExcludedListsCompletely) ?? false
        excludedTags = try container.decodeIfPresent([String].self, forKey: .excludedTags) ?? []
        addTaskLinkToReminders = try container.decodeIfPresent(Bool.self, forKey: .addTaskLinkToReminders) ?? true
        syncStateLocation = try container.decodeIfPresent(SyncStateLocation.self, forKey: .syncStateLocation) ?? .applicationSupport
        genericMarkdown = try container.decodeIfPresent(GenericMarkdownSettings.self, forKey: .genericMarkdown) ?? GenericMarkdownSettings()
        // Defaults to `false` for both fresh installs AND existing users
        // upgrading from v5.9.x — the whole point of #69 is that the noisy
        // URL-in-notes is opt-in going forward. Users who want it can toggle
        // back on; otherwise the next sync rewrites notes without it. (#69)
        appendTaskLinkToNotes = try container.decodeIfPresent(Bool.self, forKey: .appendTaskLinkToNotes) ?? false
        writeTagsToReminderNotes = try container.decodeIfPresent(Bool.self, forKey: .writeTagsToReminderNotes) ?? true
        taskNotesCompletedStatuses = try container.decodeIfPresent([String].self, forKey: .taskNotesCompletedStatuses) ?? ["done", "completed", "cancelled"]
        taskNotesOpenStatus = try container.decodeIfPresent(String.self, forKey: .taskNotesOpenStatus) ?? "open"
        taskNotesDoneStatus = try container.decodeIfPresent(String.self, forKey: .taskNotesDoneStatus) ?? "done"
        // Pre-v5.9.0 configs don't have these keys; default to the historical
        // hardcoded behavior so existing users see zero behavior change. (#63)
        obsidianTasksOpenMarkers = try container.decodeIfPresent([String].self, forKey: .obsidianTasksOpenMarkers) ?? [" "]
        obsidianTasksCompletedMarkers = try container.decodeIfPresent([String].self, forKey: .obsidianTasksCompletedMarkers) ?? ["x", "X"]
        // Pre-v5.10.1 configs don't have this key; default to empty so they
        // continue parsing every checkbox marker as a task (back-compat).
        obsidianTasksIgnoredMarkers = try container.decodeIfPresent([String].self, forKey: .obsidianTasksIgnoredMarkers) ?? []
        taskNotesFieldMapping = try container.decodeIfPresent(TaskNotesFieldMapping.self, forKey: .taskNotesFieldMapping) ?? TaskNotesFieldMapping()
        taskNotesListField = try container.decodeIfPresent(String.self, forKey: .taskNotesListField) ?? "tags"
        taskNotesDefaultTag = try container.decodeIfPresent(String.self, forKey: .taskNotesDefaultTag) ?? ""
        filePathMappings = try container.decodeIfPresent([FileMapping].self, forKey: .filePathMappings) ?? []
        folderPathMappings = try container.decodeIfPresent([FolderMapping].self, forKey: .folderPathMappings) ?? []
        enableDataviewFormat = try container.decodeIfPresent(Bool.self, forKey: .enableDataviewFormat) ?? false
        globalFilter = try container.decodeIfPresent(String.self, forKey: .globalFilter) ?? ""
        stripGlobalFilterFromTitle = try container.decodeIfPresent(Bool.self, forKey: .stripGlobalFilterFromTitle) ?? false
        todoistApiToken = try container.decodeIfPresent(String.self, forKey: .todoistApiToken) ?? ""
        tickTickAccessToken = try container.decodeIfPresent(String.self, forKey: .tickTickAccessToken) ?? ""
        tickTickRefreshToken = try container.decodeIfPresent(String.self, forKey: .tickTickRefreshToken) ?? ""
        tickTickTokenExpiry = try container.decodeIfPresent(Date.self, forKey: .tickTickTokenExpiry)
        asanaApiToken = try container.decodeIfPresent(String.self, forKey: .asanaApiToken) ?? ""
        linearApiKey = try container.decodeIfPresent(String.self, forKey: .linearApiKey) ?? ""
        calendarFeedOutputPath = try container.decodeIfPresent(String.self, forKey: .calendarFeedOutputPath) ?? ""
        calendarFeedName = try container.decodeIfPresent(String.self, forKey: .calendarFeedName) ?? "Remindian Tasks"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(vaultPath, forKey: .vaultPath)
        try container.encode(syncIntervalMinutes, forKey: .syncIntervalMinutes)
        try container.encode(enableAutoSync, forKey: .enableAutoSync)
        try container.encode(syncOnLaunch, forKey: .syncOnLaunch)
        try container.encode(listMappings, forKey: .listMappings)
        try container.encode(headingMappings, forKey: .headingMappings)
        try container.encode(noteTagMappings, forKey: .noteTagMappings)
        try container.encode(unmappedTagsCreateLists, forKey: .unmappedTagsCreateLists)
        try container.encode(defaultList, forKey: .defaultList)
        try container.encode(taskFilesPattern, forKey: .taskFilesPattern)
        try container.encode(excludedFolders, forKey: .excludedFolders)
        try container.encode(includedFolders, forKey: .includedFolders)
        try container.encode(includedNoteTags, forKey: .includedNoteTags)
        try container.encode(syncCompletedTasks, forKey: .syncCompletedTasks)
        try container.encode(deleteCompletedAfterDays, forKey: .deleteCompletedAfterDays)
        try container.encode(conflictResolution, forKey: .conflictResolution)
        try container.encode(includeDueTime, forKey: .includeDueTime)
        try container.encode(addReminderAlarm, forKey: .addReminderAlarm)
        try container.encode(reminderAlarmHour, forKey: .reminderAlarmHour)
        try container.encode(hideDockIcon, forKey: .hideDockIcon)
        try container.encode(forceDarkIcon, forKey: .forceDarkIcon)
        try container.encode(showMenuBarTaskCount, forKey: .showMenuBarTaskCount)
        try container.encode(dryRunMode, forKey: .dryRunMode)
        try container.encode(enableCompletionWriteback, forKey: .enableCompletionWriteback)
        try container.encode(enableDueDateWriteback, forKey: .enableDueDateWriteback)
        try container.encode(enableStartDateWriteback, forKey: .enableStartDateWriteback)
        try container.encode(enablePriorityWriteback, forKey: .enablePriorityWriteback)
        try container.encode(enableNewTaskWriteback, forKey: .enableNewTaskWriteback)
        try container.encode(enableTagWriteback, forKey: .enableTagWriteback)
        try container.encode(inboxFilePath, forKey: .inboxFilePath)
        try container.encode(enableFileWatcher, forKey: .enableFileWatcher)
        try container.encode(enableNotifications, forKey: .enableNotifications)
        try container.encode(globalHotKeyEnabled, forKey: .globalHotKeyEnabled)
        try container.encode(globalHotKeyCode, forKey: .globalHotKeyCode)
        try container.encode(globalHotKeyModifiers, forKey: .globalHotKeyModifiers)
        try container.encode(taskSourceType, forKey: .taskSourceType)
        try container.encode(taskDestinationType, forKey: .taskDestinationType)
        try container.encode(things3AuthToken, forKey: .things3AuthToken)
        try container.encode(taskNotesFolder, forKey: .taskNotesFolder)
        try container.encode(taskNotesIntegrationMode, forKey: .taskNotesIntegrationMode)
        try container.encode(taskNotesMtnPath, forKey: .taskNotesMtnPath)
        try container.encode(taskNotesApiUrl, forKey: .taskNotesApiUrl)
        try container.encode(taskNotesApiToken, forKey: .taskNotesApiToken)
        try container.encode(launchAtLogin, forKey: .launchAtLogin)
        try container.encode(maxCompletedTaskAgeDays, forKey: .maxCompletedTaskAgeDays)
        try container.encode(maxDueDateHorizonDays, forKey: .maxDueDateHorizonDays)
        try container.encode(maxDeletionsPerSync, forKey: .maxDeletionsPerSync)
        try container.encode(subtaskHandling, forKey: .subtaskHandling)
        try container.encode(syncedRemindersLists, forKey: .syncedRemindersLists)
        try container.encode(excludedRemindersLists, forKey: .excludedRemindersLists)
        try container.encode(ignoreExcludedListsCompletely, forKey: .ignoreExcludedListsCompletely)
        try container.encode(excludedTags, forKey: .excludedTags)
        try container.encode(addTaskLinkToReminders, forKey: .addTaskLinkToReminders)
        try container.encode(appendTaskLinkToNotes, forKey: .appendTaskLinkToNotes)
        try container.encode(writeTagsToReminderNotes, forKey: .writeTagsToReminderNotes)
        try container.encode(syncStateLocation, forKey: .syncStateLocation)
        try container.encode(genericMarkdown, forKey: .genericMarkdown)
        try container.encode(taskNotesCompletedStatuses, forKey: .taskNotesCompletedStatuses)
        try container.encode(taskNotesOpenStatus, forKey: .taskNotesOpenStatus)
        try container.encode(taskNotesDoneStatus, forKey: .taskNotesDoneStatus)
        try container.encode(obsidianTasksOpenMarkers, forKey: .obsidianTasksOpenMarkers)
        try container.encode(obsidianTasksCompletedMarkers, forKey: .obsidianTasksCompletedMarkers)
        try container.encode(obsidianTasksIgnoredMarkers, forKey: .obsidianTasksIgnoredMarkers)
        try container.encode(taskNotesFieldMapping, forKey: .taskNotesFieldMapping)
        try container.encode(taskNotesListField, forKey: .taskNotesListField)
        try container.encode(taskNotesDefaultTag, forKey: .taskNotesDefaultTag)
        try container.encode(filePathMappings, forKey: .filePathMappings)
        try container.encode(folderPathMappings, forKey: .folderPathMappings)
        try container.encode(enableDataviewFormat, forKey: .enableDataviewFormat)
        try container.encode(globalFilter, forKey: .globalFilter)
        try container.encode(stripGlobalFilterFromTitle, forKey: .stripGlobalFilterFromTitle)
        try container.encode(todoistApiToken, forKey: .todoistApiToken)
        try container.encode(tickTickAccessToken, forKey: .tickTickAccessToken)
        try container.encode(tickTickRefreshToken, forKey: .tickTickRefreshToken)
        try container.encodeIfPresent(tickTickTokenExpiry, forKey: .tickTickTokenExpiry)
        try container.encode(asanaApiToken, forKey: .asanaApiToken)
        try container.encode(linearApiKey, forKey: .linearApiKey)
        try container.encode(calendarFeedOutputPath, forKey: .calendarFeedOutputPath)
        try container.encode(calendarFeedName, forKey: .calendarFeedName)
    }

    // MARK: - Persistence

    private static var configURL: URL? {
        guard let appFolder = remindianAppSupportDir() else { return nil }
        return appFolder.appendingPathComponent("config.json")
    }

    func save() {
        guard let url = Self.configURL else { return }
        do {
            let data = try JSONEncoder().encode(self)
            try SecureFile.write(data, to: url)
        } catch {
            print("Failed to save configuration: \(error)")
        }
    }

    static func load() -> SyncConfiguration {
        guard let url = configURL else { return SyncConfiguration() }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(SyncConfiguration.self, from: data)
        } catch {
            return SyncConfiguration()
        }
    }

    // MARK: - Multi-profile support

    /// A value-semantics copy of this configuration. `SyncConfiguration` is a
    /// reference type, so duplicating a profile needs a genuine deep copy —
    /// done via a Codable round-trip so every nested struct/array is cloned.
    func deepCopy() -> SyncConfiguration {
        if let data = try? JSONEncoder().encode(self),
           let copy = try? JSONDecoder().decode(SyncConfiguration.self, from: data) {
            return copy
        }
        return SyncConfiguration()
    }

    /// Settings that are genuinely app-wide singletons (one OS hotkey, one login
    /// item, one notification preference, one auto-sync timer, one dock/appearance).
    /// With multiple profiles these must stay identical across profiles, so they
    /// are propagated from the active profile to all others on save. Everything
    /// NOT in this list is per-profile (source/destination, vault, mappings,
    /// filters, writeback, tokens, state location, etc.).
    /// Note: `enableAutoSync` and `syncIntervalMinutes` are deliberately **not**
    /// here — each profile schedules itself, so you can sync a work pipeline every
    /// 5 minutes and a personal one hourly. They used to be forced identical
    /// across profiles; existing installs already hold the same value everywhere,
    /// so dropping the propagation changes nothing until the user edits one.
    func applyGlobalSettings(from other: SyncConfiguration) {
        syncOnLaunch = other.syncOnLaunch
        enableNotifications = other.enableNotifications
        globalHotKeyEnabled = other.globalHotKeyEnabled
        globalHotKeyCode = other.globalHotKeyCode
        globalHotKeyModifiers = other.globalHotKeyModifiers
        launchAtLogin = other.launchAtLogin
        hideDockIcon = other.hideDockIcon
        forceDarkIcon = other.forceDarkIcon
        showMenuBarTaskCount = other.showMenuBarTaskCount
    }

    // MARK: - Helpers

    /// Map an Obsidian tag to a Reminders list name.
    /// Priority: 1) Explicit mapping from settings, 2) Auto-map by capitalizing the tag name.
    /// Falls back to defaultList only if the tag is empty.
    /// Supports both # and + prefixes (e.g., #work, +Project).
    func remindersListForTag(_ tag: String) -> String {
        let cleanTag = (tag.hasPrefix("#") || tag.hasPrefix("+")) ? String(tag.dropFirst()) : tag
        guard !cleanTag.isEmpty else { return defaultList }

        // 1. Check explicit mappings first (compare without prefix)
        if let mapping = listMappings.first(where: {
            let mappingTag = ($0.obsidianTag.hasPrefix("#") || $0.obsidianTag.hasPrefix("+"))
                ? String($0.obsidianTag.dropFirst())
                : $0.obsidianTag
            return mappingTag.lowercased() == cleanTag.lowercased()
        }) {
            return mapping.remindersList
        }

        // 2. Auto-map: capitalize first letter (e.g., "work" → "Work", "family" → "Family")
        return cleanTag.prefix(1).uppercased() + cleanTag.dropFirst()
    }

    /// Resolve the destination list for a task, checking all mapping sources in priority order:
    /// 1. Explicit tag mapping (ListMapping) — tries the full hierarchical path
    ///    first (e.g. `task/work`), then progressively trims back toward the
    ///    root segment so a config for `task` still catches `#task/work` (#64).
    /// 2. Heading mapping (HeadingMapping)
    /// 3. File path mapping (FileMapping, #37)
    /// 4. Folder path mapping (FolderMapping, #40)
    /// 5. Unmapped tag naming a configured list, ignoring spaces
    ///    (`#MentalHealth` → "Mental Health")
    /// 6. Auto-capitalize tag name
    /// 7. Default list
    ///
    /// - Parameters:
    ///   - tag: The first-segment tag from a task (e.g. `task` for `#task/work`).
    ///     This is what existing callers have historically passed. Used as the
    ///     fallback after `tags` matching.
    ///   - filePath: Vault-relative path of the source file.
    ///   - tags: The task's full `tags` array (e.g. `["#task/work", "#urgent"]`).
    ///     Used to try the most-specific hierarchical path first. Defaults to
    ///     empty for callers that don't have access — the old `tag`-only path
    ///     still works in that case. (#64)
    /// The title to send to the destination, honouring `stripGlobalFilterFromTitle` (#89).
    func titleForDestination(_ title: String) -> String {
        guard stripGlobalFilterFromTitle else { return title }
        return SyncConfiguration.removingGlobalFilter(title, filter: globalFilter)
    }

    /// Remove the global-filter text from a title and tidy the leftover whitespace.
    ///
    /// Also used when re-linking existing mappings: the sync identity includes the
    /// title, so turning the option on changes every affected task's id. Comparing
    /// filter-stripped titles lets those mappings migrate in place instead of the
    /// engine deleting and recreating every reminder. (#89)
    static func removingGlobalFilter(_ title: String, filter: String) -> String {
        let needle = filter.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return title }
        var result = title.replacingOccurrences(of: needle, with: "")
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    /// The destination list for a task, plus a plain-English reason for the choice.
    ///
    /// Routing is a four-level cascade and it is genuinely hard to predict from the
    /// outside — #88 was a bug precisely because the winning rule wasn't visible.
    /// This is the single source of truth; `resolveTargetList` is a thin wrapper,
    /// so the explanation can never drift from the actual decision.
    func explainTargetList(tag: String?, filePath: String?, tags: [String] = [], heading: String? = nil, noteTags: [String] = [], contexts: [String] = []) -> (list: String, reason: String) {
        let cleanTag = {
            guard let tag = tag else { return "" }
            return (tag.hasPrefix("#") || tag.hasPrefix("+")) ? String(tag.dropFirst()) : tag
        }()

        // The global filter marks which tasks are *eligible* to sync — it is not a
        // category. When it's a tag (e.g. `#task`), every synced task carries it,
        // so letting it drive list routing sends everything to one list and
        // overrides the user's path/folder mappings. Worse, an unmapped filter tag
        // used to be auto-capitalised into a list name ("task" → "Task"), which
        // silently skipped tasks when a synced-lists whitelist was configured (#88).
        // Exclude the filter tag from every tag-derived routing step below. More
        // specific sub-tags (`#task/work`) still route normally — only the bare
        // filter tag is ignored.
        let filterTagName: String = {
            let raw = globalFilter.trimmingCharacters(in: .whitespaces)
            guard raw.hasPrefix("#") || raw.hasPrefix("+") else { return "" }
            return String(raw.dropFirst()).lowercased()
        }()
        func isFilterTag(_ candidate: String) -> Bool {
            !filterTagName.isEmpty && candidate.lowercased() == filterTagName
        }

        // 1a. Try most-specific hierarchical match across all of the task's
        // tags. For each tag we walk from the full path down to the root,
        // trimming `/<segment>` at a time. First mapping hit wins. (#64)
        //
        // Example: task with `tags = ["#task/work", "#urgent"]`
        //   Try in order:
        //     "task/work" → no match
        //     "task"      → matches → use that mapping
        //
        // Example: task with `tags = ["#work/clients/somfy"]` and a mapping
        // for `work/clients` → that exact mapping wins over the bare `work`.
        for fullTag in tags {
            let stripped = (fullTag.hasPrefix("#") || fullTag.hasPrefix("+"))
                ? String(fullTag.dropFirst())
                : fullTag
            var candidate = stripped
            while !candidate.isEmpty {
                // Skip the bare global-filter tag; keep walking so a more
                // specific sub-tag (e.g. `task/work`) can still match. (#88)
                if isFilterTag(candidate) {
                    if let slashIndex = candidate.lastIndex(of: "/") {
                        candidate = String(candidate[..<slashIndex])
                        continue
                    }
                    break
                }
                if let mapping = listMappings.first(where: {
                    let mappingTag = ($0.obsidianTag.hasPrefix("#") || $0.obsidianTag.hasPrefix("+"))
                        ? String($0.obsidianTag.dropFirst())
                        : $0.obsidianTag
                    return mappingTag.lowercased() == candidate.lowercased()
                }) {
                    return (mapping.remindersList, "tag mapping “\(candidate)”")
                }
                // Trim the trailing `/segment`. If there's no `/`, exit so
                // we don't infinite-loop on a single-segment tag (which is
                // already handled by step 1b's exact-match fallback below).
                if let slashIndex = candidate.lastIndex(of: "/") {
                    candidate = String(candidate[..<slashIndex])
                } else {
                    break
                }
            }
        }

        // 1a′. `@context` mappings (TaskNotes). The `@` keeps them apart from tags,
        // so a task can carry both and an explicit tag mapping still wins.
        for context in contexts {
            if let mapping = listMappings.first(where: { $0.obsidianTag.lowercased() == "@" + context.lowercased() }) {
                return (mapping.remindersList, "context mapping “@\(context)”")
            }
        }

        // 1b. Fall back to the legacy `tag`-only check. Catches callers that
        // didn't pass `tags` (test fixtures, edge paths) AND the case where
        // the task's first-segment targetList differs from any entry in its
        // tags array (shouldn't happen in practice, but defensive).
        if !cleanTag.isEmpty && !isFilterTag(cleanTag) {
            if let mapping = listMappings.first(where: {
                let mappingTag = ($0.obsidianTag.hasPrefix("#") || $0.obsidianTag.hasPrefix("+"))
                    ? String($0.obsidianTag.dropFirst())
                    : $0.obsidianTag
                return mappingTag.lowercased() == cleanTag.lowercased()
            }) {
                return (mapping.remindersList, "tag mapping “\(cleanTag)”")
            }
        }

        // 2. A task inherits the nearest preceding Markdown heading. Heading
        // mappings are deliberately below explicit tag mappings, so a task can
        // still opt out of its section with a tag, but above broad file/folder
        // rules so headings can split one todo file into several lists.
        let normalizedHeading = heading.map { Self.normalizedHeading($0) } ?? ""
        if !normalizedHeading.isEmpty,
           let mapping = headingMappings.first(where: {
               Self.normalizedHeading($0.heading)
                   .caseInsensitiveCompare(normalizedHeading) == .orderedSame
           }) {
            return (mapping.remindersList, "heading mapping “\(normalizedHeading)”")
        }

        // 3. Check file path mappings (#37)
        if let filePath = filePath, !filePath.isEmpty {
            if let mapping = filePathMappings.first(where: {
                filePath.lowercased() == $0.filePath.lowercased()
                || filePath.lowercased().hasSuffix("/\($0.filePath.lowercased())")
            }) {
                return (mapping.remindersList, "file mapping “\(mapping.filePath)”")
            }
        }

        // 3b. Note-tag mappings (#96): the note itself carries the tag, so its
        // tasks follow it into any folder. Below an explicit file mapping (which
        // names this exact file), above folder mappings (which are broader). A
        // mapped tag also covers its nested children, like the note-tag filter.
        if !noteTags.isEmpty {
            let normalized = noteTags.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased() }
            if let mapping = noteTagMappings.first(where: { mapping in
                let want = mapping.obsidianTag.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
                return !want.isEmpty && normalized.contains { $0 == want || $0.hasPrefix(want + "/") }
            }) {
                return (mapping.remindersList, "note tagged “#\(mapping.obsidianTag.trimmingCharacters(in: CharacterSet(charactersIn: "# ")))”")
            }
        }

        // 4. Check folder path mappings (#40) — most specific folder wins
        if let filePath = filePath, !filePath.isEmpty {
            let normalizedPath = filePath.lowercased()
            // Sort by path length descending so more specific folders match first
            let sortedMappings = folderPathMappings.sorted { $0.folderPath.count > $1.folderPath.count }
            for mapping in sortedMappings {
                var folderPrefix = mapping.folderPath.lowercased()
                if !folderPrefix.hasSuffix("/") { folderPrefix += "/" }
                if normalizedPath.hasPrefix(folderPrefix) || normalizedPath.hasPrefix("/\(folderPrefix)") {
                    return (mapping.remindersList, "folder mapping “\(mapping.folderPath)”")
                }
            }
        }

        // 5. An unmapped tag that names a configured list once spaces are
        //    ignored routes there. A tag can't contain spaces, so this is how a
        //    reminder from "Mental Health" round-trips: writeback writes
        //    `#MentalHealth` (see `obsidianTagForWriteback`), not `#Mental Health`,
        //    which would parse as `#Mental` and invent a "Mental" list.
        if !cleanTag.isEmpty && !isFilterTag(cleanTag),
           let list = configuredListNames.first(where: {
               $0.contains(" ") && Self.spaceless($0).caseInsensitiveCompare(cleanTag) == .orderedSame
           }) {
            return (list, "tag “\(cleanTag)” matches the list “\(list)”")
        }

        // 6. Auto-capitalize tag — but never the global-filter tag, which would
        //    invent a list ("task" → "Task") that the user never asked for (#88).
        //    Opt-out (#103): with `unmappedTagsCreateLists` off, a tag that isn't
        //    mapped is just a tag and the task falls through to the default list.
        if !cleanTag.isEmpty && !isFilterTag(cleanTag) {
            if unmappedTagsCreateLists {
                let auto = cleanTag.prefix(1).uppercased() + cleanTag.dropFirst()
                return (auto, "tag “\(cleanTag)” with no mapping (name used as-is)")
            }
            return (defaultList, "default list (tag “\(cleanTag)” has no mapping)")
        }

        // 7. Default list
        let filterNote = isFilterTag(cleanTag) && !cleanTag.isEmpty
            ? " (the global filter tag is not used for routing)"
            : ""
        return (defaultList, "default list\(filterNote)")
    }

    /// The destination list for a task. See `explainTargetList` for the reasoning.
    func resolveTargetList(tag: String?, filePath: String?, tags: [String] = [], heading: String? = nil, noteTags: [String] = [], contexts: [String] = []) -> String {
        explainTargetList(tag: tag, filePath: filePath, tags: tags, heading: heading, noteTags: noteTags, contexts: contexts).list
    }

    /// The destination list for a scanned task — every routing input comes from
    /// the task itself, so a caller cannot forget one.
    func resolveTargetList(for task: SyncTask) -> String {
        // With several values ("quick, errands"), the one that names a list decides.
        let named = task.listCandidates?.first { candidate in
            listMappings.contains {
                $0.obsidianTag.trimmingCharacters(in: CharacterSet(charactersIn: "#+@")).caseInsensitiveCompare(candidate) == .orderedSame
            } || configuredListNames.contains { Self.spaceless($0).caseInsensitiveCompare(Self.spaceless(candidate)) == .orderedSame }
        }
        return resolveTargetList(tag: named ?? task.targetList,
                                 filePath: task.obsidianSource?.filePath,
                                 tags: task.tags,
                                 heading: task.obsidianSource?.sectionHeading,
                                 noteTags: task.obsidianSource?.noteTags ?? [],
                                 contexts: task.contexts ?? [])
    }

    /// The context that an `@context` mapping gives `listName`, without the `@`.
    func contextForList(_ listName: String) -> String? {
        listMappings.first {
            $0.obsidianTag.hasPrefix("@") && $0.obsidianTag.count > 1 && $0.remindersList.lowercased() == listName.lowercased()
        }.map { String($0.obsidianTag.dropFirst()) }
    }

    func obsidianTagForList(_ listName: String) -> String? {
        return listMappings.first { !$0.obsidianTag.hasPrefix("@") && $0.remindersList.lowercased() == listName.lowercased() }?.obsidianTag
    }

    /// The tag (without `#`) to write on a vault line for a reminder that lives
    /// in `listName`, so the task routes back to the same list.
    ///
    /// - The list's tag mapping wins when its tag is usable (`Job Leads` with a
    ///   `JobSearch` mapping → `JobSearch`).
    /// - Otherwise the list name with spaces removed (`Mental Health` →
    ///   `MentalHealth`), which `explainTargetList` maps back to the list.
    ///   Writing `#Mental Health` would parse as the tag `#Mental` plus the
    ///   word "Health" in the title, and route the task to a new "Mental" list.
    func obsidianTagForWriteback(list listName: String) -> String {
        if let mapped = obsidianTagForList(listName) {
            let tag = (mapped.hasPrefix("#") || mapped.hasPrefix("+")) ? String(mapped.dropFirst()) : mapped
            if !tag.isEmpty, !tag.contains(where: { $0.isWhitespace }) { return tag }
        }
        return Self.spaceless(listName)
    }

    /// Every destination list named somewhere in the configuration.
    var configuredListNames: [String] {
        listMappings.map(\.remindersList)
            + headingMappings.map(\.remindersList)
            + filePathMappings.map(\.remindersList)
            + noteTagMappings.map(\.remindersList)
            + folderPathMappings.map(\.remindersList)
            + [defaultList]
    }

    static func spaceless(_ name: String) -> String {
        name.filter { !$0.isWhitespace }
    }

    /// Check if a TaskNotes status value represents a completed task.
    func isTaskNotesStatusCompleted(_ status: String) -> Bool {
        return taskNotesCompletedStatuses.contains { $0.lowercased() == status.lowercased() }
    }
}
