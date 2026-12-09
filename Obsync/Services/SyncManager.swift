import Foundation
import SwiftUI
import Combine
import ServiceManagement

/// Where everything is persisted while the test suite runs: a throwaway folder,
/// never the real one.
///
/// The tests are hosted in the app, so they share its sandbox container — and
/// anything a test persisted landed in the developer's *live* data. An engine
/// test that ran one sync replaced the real `sync_state.json` with its single
/// mock mapping, so the installed app came back from every test run having
/// forgotten every task it had synced. The hosted app instance also started up
/// on the real configuration. Redirecting at the one function all persistence
/// goes through makes that impossible however a test is written.
let remindianTestDataDir: URL? = {
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil else { return nil }
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("RemindianTestData-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}()

/// Safe application support directory — returns nil instead of crashing.
/// All persistence code should use this instead of force-unwrapping `.first!`.
func remindianAppSupportDir() -> URL? {
    if let remindianTestDataDir { return remindianTestDataDir }
    guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
    let dir = appSupport.appendingPathComponent("Remindian", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // Files written by earlier versions are sitting at the umask default (0644),
    // i.e. readable by every account on the machine — including the ones holding
    // API tokens. Fix them once per launch rather than waiting for a save (H2).
    SecureFile.hardenLegacyFilesOnce(in: dir)
    return dir
}

/// Keeps `debug.log` from growing without bound.
///
/// The log had no ceiling at all. A sync that re-logged the same line on every
/// run took one user's file to 327 MB in a month (#99). Same scheme as the audit
/// log: past the cap, the current file becomes `debug.old.log` (replacing the
/// previous one) and a fresh file starts — so at most two caps' worth on disk.
enum DebugLogRotation {
    static let maxBytes: UInt64 = 5 * 1024 * 1024
    /// Checking the size costs a `stat`; do it once every this many lines.
    static let checkEvery = 200
    private static var linesSinceCheck = checkEvery   // check on the first line of a launch
    private static let lock = NSLock()

    /// Rotate `logFile` when it exceeds `maxBytes`. Returns true when it rotated.
    @discardableResult
    static func rotateIfNeeded(_ logFile: URL, maxBytes: UInt64 = maxBytes) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: logFile.path),
              let size = attrs[.size] as? UInt64, size > maxBytes else { return false }
        let old = logFile.deletingPathExtension().appendingPathExtension("old.log")
        try? FileManager.default.removeItem(at: old)
        return (try? FileManager.default.moveItem(at: logFile, to: old)) != nil
    }

    fileprivate static func tick(_ logFile: URL) {
        lock.lock(); defer { lock.unlock() }
        linesSinceCheck += 1
        guard linesSinceCheck >= checkEvery else { return }
        linesSinceCheck = 0
        rotateIfNeeded(logFile)
    }
}

/// Write diagnostic logs to a file (since print/NSLog may not be visible from sandboxed GUI apps)
func debugLog(_ message: String) {
    guard let appDir = remindianAppSupportDir() else { return }
    let logFile = appDir.appendingPathComponent("debug.log")
    DebugLogRotation.tick(logFile)
    let timestamp = ISO8601DateFormatter().string(from: Date())
    let line = "[\(timestamp)] \(message)\n"
    if let data = line.data(using: .utf8) {
        if FileManager.default.fileExists(atPath: logFile.path) {
            if let handle = try? FileHandle(forWritingTo: logFile) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            }
        } else {
            // Owner-only from creation: the log records sync diagnostics and sits
            // beside the config, and users paste it into bug reports (H2).
            try? data.write(to: logFile)
            SecureFile.restrictToOwner(at: logFile)
        }
    }
}

/// Main coordinator that manages sync operations and exposes state to UI
@MainActor
class SyncManager: ObservableObject {
    static let shared = SyncManager()

    // MARK: - Published State

    /// The ACTIVE profile's configuration. All existing Settings bindings edit
    /// this object, so the single-profile UI works unchanged — it just edits
    /// whichever profile is selected. (multi-profile)
    @Published var config: SyncConfiguration
    /// All sync profiles + which one is active. The active profile's `config` is
    /// mirrored into `config` above. Persisted to profiles.json.
    @Published var profileStore: ProfileStore
    @Published var isSyncing = false {
        didSet { if isSyncing != oldValue { updateSyncSpin() } }
    }

    /// Rotation of the arrows in the menu bar mark, in degrees. It only moves
    /// while a sync is running; at rest nothing is published and nothing redraws.
    @Published private(set) var syncSpinAngle: CGFloat = 0
    private var syncSpinTimer: Timer?

    private func updateSyncSpin() {
        syncSpinTimer?.invalidate()
        syncSpinTimer = nil
        guard isSyncing else { syncSpinAngle = 0; return }
        // People who asked the system for less motion get the arrows, still.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let timer = Timer(timeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isSyncing else { return }
                self.syncSpinAngle = (self.syncSpinAngle - 12).truncatingRemainder(dividingBy: 360)   // one turn in 2 s
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        syncSpinTimer = timer
    }
    /// Diff-preview state: a forced dry-run result the user can review before
    /// applying. (Diff preview + Undo)
    @Published var isPreviewing = false
    @Published var previewResult: SyncEngine.SyncResult?
    /// Latest pre-flight health report, and whether one is running. (sync health)
    @Published var healthReport: SyncHealth.Report?
    @Published var isCheckingHealth = false
    /// Number of vault files restorable via "Undo last sync" (0 = nothing to undo).
    @Published var lastSyncUndoCount: Int = 0
    /// Open tasks due today or earlier, for the menu-bar "Today" glance. (Today list)
    @Published var agenda: [SyncTask] = []
    /// All open tasks from the active profile's source, for the floating
    /// pinned-tasks window (grouped by date/priority/tag/recurrence). Populated
    /// by the same scan that feeds `agenda`. (Pinned tasks window)
    @Published var allOpenTasks: [SyncTask] = []
    @Published var isLoadingAgenda = false
    @Published var lastSyncResult: SyncEngine.SyncResult?
    @Published var lastSyncDate: Date?
    @Published var hasDestinationAccess = false
    @Published var pendingConflicts: [SyncEngine.SyncConflict] = []
    @Published var availableLists: [String] = []
    @Published var statusMessage: String = "Ready"
    @Published var showError: Bool = false
    @Published var errorMessage: String = ""
    @Published var syncLog: SyncLog

    /// Mirrors `SafeMode.isActive` for SwiftUI. Set explicitly from the app
    /// delegate after `SafeMode.registerLaunchAttempt()` so the menu reflects it
    /// regardless of when this singleton was first created, and flipped to false
    /// by `resumeFromSafeMode()`. (#80)
    @Published var isInSafeMode: Bool = SafeMode.isActive

    // MARK: - Private

    private var syncEngine: SyncEngine
    private var syncTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    /// Subscription to the *active* config's per-property changes. Re-created on
    /// every profile switch so edits to the newly-active profile are observed.
    private var activeConfigCancellable: AnyCancellable?
    private var isFirstSync = true
    private var appearanceObservation: NSKeyValueObservation?
    private var currentSyncTask: Task<Void, Never>?
    /// Per-(last)-sync undo manifest: one earliest pre-sync backup per file.
    private var lastSyncUndoManifest: [FileBackupService.BackupRecord] = []
    /// When each profile last ran on the timer. In memory only: after a relaunch
    /// every profile is simply due again, which is the behaviour people expect.
    private var lastAutoSyncByProfile: [String: Date] = [:]
    /// Throttle for the Today-agenda refresh (menu `.task` can fire often).
    private var lastAgendaRefresh: Date?

    // Protocol-based source and destination
    private(set) var taskSource: TaskSource
    private(set) var taskDestination: TaskDestination

    // MARK: - Initialization

    private init() {
        // Per-step instrumentation so if we ever crash during init again we'll see
        // exactly which step failed in the debug log (see #58). Each step is
        // self-contained — if one does something unexpected on a user's machine,
        // the previous debugLog will still have been flushed.
        debugLog("[SyncManager.init] start")

        // Load profiles (migrates the legacy config.json into a Default profile
        // on first run). The active profile's config drives the UI + active engine.
        let store = ProfileStore.load()
        self.profileStore = store
        let activeProfile = store.activeProfile ?? store.profiles[0]
        let loadedConfig = activeProfile.config
        debugLog("[SyncManager.init] profiles loaded: \(store.profiles.count), active='\(activeProfile.name)', source=\(loadedConfig.taskSourceType), destination=\(loadedConfig.taskDestinationType), vaultPath='\(loadedConfig.vaultPath)'")
        self.config = loadedConfig

        self.syncLog = SyncLog.load()
        debugLog("[SyncManager.init] sync log loaded")

        // Initialize source and destination from the active profile's config
        let src = SyncManager.createSource(for: loadedConfig.taskSourceType, config: loadedConfig)
        let dst = SyncManager.createDestination(for: loadedConfig.taskDestinationType, config: loadedConfig)
        self.taskSource = src
        self.taskDestination = dst
        self.syncEngine = SyncEngine(source: src, destination: dst,
                                     stateLocation: loadedConfig.syncStateLocation,
                                     vaultPath: loadedConfig.vaultPath,
                                     profileKey: activeProfile.stateKey)
        debugLog("[SyncManager.init] engine ready")

        setupAutoSync()
        debugLog("[SyncManager.init] auto-sync configured")

        setupConfigObserver()
        debugLog("[SyncManager.init] config observer attached")

        setupAppearanceObserver()
        debugLog("[SyncManager.init] appearance observer attached")

        setupOAuthObserver()
        debugLog("[SyncManager.init] OAuth observer attached — init complete")
    }

    // MARK: - Source/Destination Factory

    nonisolated static func createSource(for type: SyncConfiguration.TaskSourceType, config: SyncConfiguration? = nil) -> TaskSource {
        switch type {
        case .obsidianTasks:
            return ObsidianTasksSource()
        case .taskNotes:
            let source = TaskNotesSource()
            if let config = config {
                #if APPSTORE
                // A stored "cli" (the old default) behaves as file mode; the saved config is left untouched.
                source.integrationMode = TaskNotesSource.IntegrationMode(rawValue: config.taskNotesIntegrationMode).flatMap { $0 == .cli ? .fileBased : $0 } ?? .fileBased
                #else
                source.integrationMode = TaskNotesSource.IntegrationMode(rawValue: config.taskNotesIntegrationMode) ?? .cli
                #endif
                source.mtnPath = config.taskNotesMtnPath
                if !config.taskNotesApiUrl.isEmpty {
                    source.apiBaseUrl = config.taskNotesApiUrl
                }
                source.apiToken = config.taskNotesApiToken
                // Custom status mapping (#10)
                source.completedStatuses = config.taskNotesCompletedStatuses
                source.openStatus = config.taskNotesOpenStatus
                source.doneStatus = config.taskNotesDoneStatus
                // Field mapping (#19) and list field (#20)
                source.fieldMapping = config.taskNotesFieldMapping
                source.listField = config.taskNotesListField
                source.defaultTag = config.taskNotesDefaultTag
            }
            return source
        case .genericMarkdown:
            return GenericMarkdownSource()
        }
    }

    static func createDestination(for type: SyncConfiguration.TaskDestinationType, config: SyncConfiguration) -> TaskDestination {
        switch type {
        case .appleReminders:
            return RemindersDestination()
        case .things3:
            let destination = Things3Destination()
            destination.authToken = config.things3AuthToken
            return destination
        case .todoist:
            let destination = TodoistDestination()
            destination.apiToken = config.todoistApiToken
            return destination
        case .tickTick:
            let destination = TickTickDestination()
            destination.accessToken = config.tickTickAccessToken
            destination.refreshToken = config.tickTickRefreshToken
            destination.tokenExpiry = config.tickTickTokenExpiry
            return destination
        case .asana:
            let destination = AsanaDestination()
            destination.apiToken = config.asanaApiToken
            return destination
        case .linear:
            let destination = LinearDestination()
            destination.apiKey = config.linearApiKey
            return destination
        case .calendarFeed:
            let destination = CalendarFeedDestination()
            destination.outputPath = config.calendarFeedOutputPath
            destination.calendarName = config.calendarFeedName
            return destination
        }
    }

    /// Recreate source and destination when the user changes the type in settings.
    func updateSourceAndDestination() {
        taskSource = SyncManager.createSource(for: config.taskSourceType, config: config)
        taskDestination = SyncManager.createDestination(for: config.taskDestinationType, config: config)
        syncEngine = SyncEngine(source: taskSource, destination: taskDestination,
                                stateLocation: config.syncStateLocation,
                                vaultPath: config.vaultPath,
                                profileKey: profileStore.activeProfile?.stateKey ?? "")
        debugLog("[SyncManager] Updated source=\(taskSource.sourceName), destination=\(taskDestination.destinationName)")

        // Re-request access for the new destination
        Task {
            await requestDestinationAccess()
        }
    }

    private func setupConfigObserver() {
        // Observe the config object being replaced (e.g. on profile switch).
        $config
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.persistAndApplyConfigChange()
            }
            .store(in: &cancellables)

        // And observe per-property edits within the *active* config object.
        subscribeToActiveConfig()
    }

    /// (Re)subscribe to the active config's `objectWillChange`. Called on init
    /// and on every profile switch so settings edits to the newly-active profile
    /// are observed (the old subscription is dropped).
    private func subscribeToActiveConfig() {
        activeConfigCancellable = config.objectWillChange
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.persistAndApplyConfigChange()
            }
    }

    /// Persist a config change: keep global singleton settings identical across
    /// all profiles, save the whole profile store (and the active config.json as
    /// a back-compat backstop), then re-apply app-wide side effects.
    private func persistAndApplyConfigChange() {
        profileStore.propagateGlobalSettings()
        profileStore.save()
        config.save() // backstop: keeps config.json roughly current for the active profile
        setupAutoSync()
        updateHotKey()
        updateFileWatcher()
    }

    // MARK: - Profile management (multi-profile)

    /// Switch the active profile. Re-points `config` at the chosen profile's
    /// configuration (the UI rebinds automatically), rebuilds the active engine,
    /// and restarts the file watcher on the new vault.
    func switchProfile(to id: String) {
        guard let profile = profileStore.profiles.first(where: { $0.id == id }) else { return }
        profileStore.activeProfileId = id
        config = profile.config            // @Published → UI rebinds to this profile
        subscribeToActiveConfig()          // observe the newly-active config's edits
        updateSourceAndDestination()       // rebuild engine/source/destination for it
        updateFileWatcher()
        profileStore.save()
        debugLog("[SyncManager] Switched to profile '\(profile.name)'")
    }

    /// Add a new profile, seeded from a deep copy of the current active config
    /// (so tokens/vault carry over as a starting point), then switch to it.
    @discardableResult
    func addProfile(name: String) -> String {
        let newConfig = config.deepCopy()
        let profile = SyncProfile(name: name.isEmpty ? "New Profile" : name, enabled: true, isDefault: false, config: newConfig)
        profileStore.profiles.append(profile)
        profileStore.propagateGlobalSettings()
        profileStore.save()
        switchProfile(to: profile.id)
        return profile.id
    }

    func renameProfile(id: String, to name: String) {
        guard let idx = profileStore.profiles.firstIndex(where: { $0.id == id }) else { return }
        profileStore.profiles[idx].name = name
        profileStore.save()
    }

    func setProfileEnabled(id: String, enabled: Bool) {
        guard let idx = profileStore.profiles.firstIndex(where: { $0.id == id }) else { return }
        profileStore.profiles[idx].enabled = enabled
        profileStore.save()
    }

    /// Delete a profile. The default profile and the last remaining profile
    /// cannot be deleted. Also removes that profile's sync-state file. If the
    /// active profile is deleted, switches to the default.
    func deleteProfile(id: String) {
        guard profileStore.profiles.count > 1,
              let profile = profileStore.profiles.first(where: { $0.id == id }),
              !profile.isDefault else {
            debugLog("[SyncManager] Refusing to delete profile (default or last remaining).")
            return
        }
        // Remove its per-profile state file (best-effort; never the default's).
        if let url = SyncState.stateURL(location: profile.config.syncStateLocation,
                                        vaultPath: profile.config.vaultPath,
                                        profileKey: profile.stateKey) {
            try? FileManager.default.removeItem(at: url)
        }
        profileStore.profiles.removeAll { $0.id == id }
        if profileStore.activeProfileId == id {
            let fallback = profileStore.profiles.first(where: { $0.isDefault }) ?? profileStore.profiles[0]
            switchProfile(to: fallback.id)
        } else {
            profileStore.save()
        }
    }

    private func setupOAuthObserver() {
        OAuthCallbackHandler.shared.$tickTickAuthCode
            .compactMap { $0 }
            .sink { [weak self] code in
                self?.handleTickTickOAuthCode(code)
            }
            .store(in: &cancellables)
    }

    private func setupAppearanceObserver() {
        // Observe system appearance changes to update the dock icon.
        // Defer the KVO attachment to the next run loop: during initial launch,
        // SwiftUI can resolve the @StateObject very early in the app lifecycle,
        // and attaching KVO observers to NSApp before the delegate finishes
        // initializing has caused SIGTRAPs on some systems (#58).
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
                Task { @MainActor in
                    self?.refreshDockIcon()
                }
            }
        }
    }

    // MARK: - Access Request

    /// Check destination access and refresh available lists. Pure: never
    /// triggers a sync as a side effect. The launch-time auto-sync trigger
    /// lives in `performLaunchSyncIfReady()` and is invoked explicitly by
    /// the AppDelegate, NOT from this method. This separation prevents
    /// runtime config changes (e.g. switching TaskNotes integration mode)
    /// from accidentally firing a sync — see #62.5.
    func requestDestinationAccess() async {
        do {
            debugLog("[SyncManager] Requesting \(taskDestination.destinationName) access...")
            hasDestinationAccess = try await taskDestination.requestAccess()
            debugLog("[SyncManager] \(taskDestination.destinationName) access: \(hasDestinationAccess)")
            if hasDestinationAccess {
                refreshLists()
                debugLog("[SyncManager] Available lists: \(availableLists)")
            }
        } catch {
            hasDestinationAccess = false
            debugLog("[SyncManager] \(taskDestination.destinationName) access failed: \(error.localizedDescription)")
            // Don't show scary error for token-based destinations that just need configuration
            let isTokenBased = config.taskDestinationType == .todoist || config.taskDestinationType == .tickTick
            if !isTokenBased {
                showErrorMessage("Failed to get \(taskDestination.destinationName) access: \(error.localizedDescription)")
            }
        }
    }

    /// Launch-time auto-sync: requests destination access, then if everything
    /// is configured (onboarded + valid vault + `syncOnLaunch` enabled),
    /// triggers a sync. Called once from `AppDelegate.applicationDidFinishLaunching`.
    /// (#62.5)
    func performLaunchSyncIfReady() async {
        // Safe Mode (after a startup crash) suppresses the launch sync so the app
        // can always open. The user resumes from the menu bar. (#80)
        guard !SafeMode.isActive else {
            debugLog("[SyncManager] Sync on launch skipped: Safe Mode active after a previous crash")
            return
        }
        await requestDestinationAccess()

        guard hasDestinationAccess else { return }

        // Don't auto-sync before onboarding is complete (#25)
        let hasOnboarded = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
        guard hasOnboarded else {
            debugLog("[SyncManager] Sync on launch skipped: onboarding not completed yet")
            return
        }

        guard config.syncOnLaunch, !config.vaultPath.isEmpty else {
            debugLog("[SyncManager] Sync on launch skipped: syncOnLaunch=\(config.syncOnLaunch), vaultPath='\(config.vaultPath)'")
            return
        }

        debugLog("[SyncManager] Sync on launch triggered")
        await performSync()
    }

    // MARK: - Sync Operations

    /// Profile-scoped pre-sync failures (vault/destination access, config).
    private enum ProfileSyncIssue: LocalizedError {
        case notConfigured(String)
        case vaultAccess(String, String)
        case destinationAccess(String, String)
        var errorDescription: String? {
            switch self {
            case .notConfigured(let name):
                return "Profile “\(name)”: no vault path configured."
            case .vaultAccess(let name, let path):
                return "Profile “\(name)”: can't read its vault (\(path)). Select this profile in Settings and re-choose its vault to grant access."
            case .destinationAccess(let name, let dest):
                return "Profile “\(name)”: no access to \(dest). Check its configuration in Settings."
            }
        }
    }

    /// Sync all enabled profiles (sequentially). The single-profile case is a
    /// loop of one and behaves exactly as before. (multi-profile)
    /// `interactive` controls whether a missing vault may pop a modal file
    /// picker. User-initiated syncs (menu "Sync Now", quick-add, complete,
    /// preview) pass true; unattended triggers (auto-sync timer, file watcher,
    /// hotkey, Shortcuts) pass false so they never steal focus with a dialog. (audit #14)
    /// - Parameter onlyProfileIds: restrict this run to specific profiles. Used by
    ///   the timer so each profile keeps its own cadence; `nil` (the default, and
    ///   what "Sync Now" passes) syncs every enabled profile.
    func performSync(interactive: Bool = true, onlyProfileIds: Set<String>? = nil) async {
        // Suppress *automatic* syncs (timer / file watcher / hotkey) in Safe Mode.
        // A user-initiated "Sync Now" (interactive) is always allowed so they can
        // push pending work or test a fix. (#80)
        if !interactive && SafeMode.isActive {
            debugLog("[SyncManager] Automatic sync suppressed: Safe Mode")
            return
        }
        guard !isSyncing else {
            debugLog("[SyncManager] Skipped: already syncing")
            return
        }
        // Keep the active engine/source/destination current for the active
        // profile (also used by list pickers, reset, conflict resolution).
        updateSourceAndDestination()

        var enabled = profileStore.enabledProfiles
        guard !enabled.isEmpty else {
            showErrorMessage("No sync profiles are enabled. Enable a profile in Settings.")
            return
        }
        if let onlyProfileIds {
            enabled = enabled.filter { onlyProfileIds.contains($0.id) }
            guard !enabled.isEmpty else { return }   // nothing due — stay quiet
        }

        let activeId = profileStore.activeProfileId
        // Preserve the interactive vault re-selection flow for the active
        // profile (the common single-profile experience) — only when interactive.
        if interactive, enabled.contains(where: { $0.id == activeId }) {
            _ = ensureActiveVaultAccess()
        }

        isSyncing = true
        statusMessage = config.dryRunMode ? "Dry run..." : "Syncing..."
        let wasFirstSync = isFirstSync
        let multi = enabled.count > 1
        let syncStart = Date()

        var aggregate = SyncEngine.SyncResult()
        aggregate.isDryRun = config.dryRunMode
        for (index, profile) in enabled.enumerated() {
            if multi { statusMessage = "Syncing “\(profile.name)” (\(index + 1)/\(enabled.count))…" }
            let result = await syncSingleProfile(profile, isActive: profile.id == activeId)
            aggregate = SyncManager.mergeResults(aggregate, result)
            debugLog("[SyncManager] Profile '\(profile.name)' result: \(result.summary)")
        }

        // Build the undo manifest from backups taken during this sync (skip in
        // dry run — nothing was written). One earliest (pre-sync) backup per file.
        if !aggregate.isDryRun {
            captureUndoManifest(since: syncStart)
        }

        finalizeSyncResult(aggregate, wasFirstSync: wasFirstSync)
        isSyncing = false

        // Refresh the Today agenda so the menu list and the menu-bar count badge
        // reflect the post-sync state even while the menu is closed. (menu-bar badge)
        await refreshAgenda(force: true)
    }

    /// Snapshot the vault backups made during the last sync into an undo
    /// manifest (earliest pre-sync copy per file).
    private func captureUndoManifest(since: Date) {
        let recent = FileBackupService.shared.sessionBackups(since: since)
        var earliestByPath: [String: FileBackupService.BackupRecord] = [:]
        for record in recent {
            if let existing = earliestByPath[record.originalPath] {
                if record.date < existing.date { earliestByPath[record.originalPath] = record }
            } else {
                earliestByPath[record.originalPath] = record
            }
        }
        lastSyncUndoManifest = Array(earliestByPath.values)
        lastSyncUndoCount = lastSyncUndoManifest.count
    }

    /// Restore the vault files changed by the last sync to their pre-sync
    /// content. Each restore backs up the current content first, so this is
    /// itself reversible. Returns the number of files restored. (Undo)
    @discardableResult
    func undoLastSyncVaultChanges() -> Int {
        guard !lastSyncUndoManifest.isEmpty else { return 0 }
        var restored = 0
        for record in lastSyncUndoManifest {
            do {
                try FileBackupService.shared.restoreFile(from: record.backupURL, to: record.originalPath)
                restored += 1
            } catch {
                debugLog("[SyncManager] Undo failed for \(record.originalPath): \(error.localizedDescription)")
            }
        }
        lastSyncUndoManifest = []
        lastSyncUndoCount = 0
        statusMessage = "Restored \(restored) vault file\(restored == 1 ? "" : "s") from before the last sync"
        debugLog("[SyncManager] Undo restored \(restored) vault file(s)")
        return restored
    }

    // MARK: - Quick add (Shortcuts + menu-bar capture)

    /// Parse a free-text quick-add string and append it to the active profile's
    /// source inbox (Obsidian is the source of truth), then optionally sync so
    /// it reaches the destination. Returns true on success. (Shortcuts + quick-add)
    @discardableResult
    func quickAddTask(_ text: String, triggerSync: Bool = true, interactive: Bool = true) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard !config.vaultPath.isEmpty else {
            showErrorMessage("Set your Obsidian vault path in Settings before adding tasks.")
            return false
        }
        if !FileManager.default.isReadableFile(atPath: config.vaultPath) {
            // Never pop a modal picker from a Shortcut/background invocation. (audit #4)
            if !ensureActiveVaultAccess(interactive: interactive) {
                showErrorMessage("Vault access expired — open Remindian to re-select your vault.")
                return false
            }
        }

        // Append off the main actor — file I/O on @MainActor janks the UI. (audit #5)
        let task = QuickAddParser.parse(trimmed)
        let cfg = config.deepCopy()
        let type = cfg.taskSourceType
        let ok: Bool = await Task.detached(priority: .userInitiated) {
            let source = SyncManager.createSource(for: type, config: cfg)
            do { _ = try source.appendNewTask(task, config: cfg); return true }
            catch { return false }
        }.value
        guard ok else {
            showErrorMessage("Couldn't add task to your inbox.")
            return false
        }
        debugLog("[SyncManager] Quick-added task '\(task.title)'")

        if triggerSync {
            await syncActiveProfileOnly()
        }
        return true
    }

    /// Sync ONLY the active profile (used by single-task flows like quick-add and
    /// agenda-complete). Avoids a full all-profiles sweep + engine rebuild for one
    /// task, and reuses the warm active source/engine. (audit #9, #11)
    func syncActiveProfileOnly() async {
        guard !isSyncing else { return }
        guard let active = profileStore.activeProfile else { await performSync(interactive: false); return }
        updateSourceAndDestination()
        isSyncing = true
        statusMessage = config.dryRunMode ? "Dry run..." : "Syncing..."
        let wasFirstSync = isFirstSync
        let syncStart = Date()
        let result = await syncSingleProfile(active, isActive: true)
        if !result.isDryRun { captureUndoManifest(since: syncStart) }
        finalizeSyncResult(result, wasFirstSync: wasFirstSync)
        isSyncing = false
    }

    // MARK: - Today agenda (menu-bar glance)

    /// Scan the active profile's source and populate `agenda` with open tasks
    /// due today or earlier. (Today list)
    ///
    /// CRITICAL: the vault scan runs on a **background task**, never on the main
    /// actor — a full scan on `@MainActor` froze the whole app/menu on real
    /// vaults. Re-entrancy-guarded and throttled so the menu's `.task` can fire
    /// freely without ever stacking scans.
    func refreshAgenda(force: Bool = false) async {
        // The launch-time agenda scan runs on the same background queue as the
        // crashing sync; if we're in Safe Mode after a startup crash, skip the
        // scan entirely (the menu shows a Safe Mode banner instead). (#80)
        guard !SafeMode.isActive else {
            agenda = []
            allOpenTasks = []
            return
        }
        guard !isLoadingAgenda else { return }
        if !force, let last = lastAgendaRefresh, Date().timeIntervalSince(last) < 10 { return }
        guard !config.vaultPath.isEmpty,
              FileManager.default.isReadableFile(atPath: config.vaultPath) else {
            agenda = []
            allOpenTasks = []
            return
        }
        isLoadingAgenda = true
        defer { isLoadingAgenda = false }

        // Snapshot config on the main actor, then scan off-main so the UI never
        // blocks. A fresh source is built inside the background task (createSource
        // is pure), so we never touch the main-actor `taskSource` from off-main.
        let cfg = config.deepCopy()
        let type = cfg.taskSourceType
        let scanned: [SyncTask] = await Task.detached(priority: .utility) {
            let source = SyncManager.createSource(for: type, config: cfg)
            return (try? source.scanTasks(config: cfg)) ?? []
        }.value
        agenda = AgendaBuilder.build(from: scanned, now: Date())
        // Feed the floating pinned-tasks window from the same scan. (Pinned tasks window)
        allOpenTasks = scanned.filter { !$0.isCompleted }
        lastAgendaRefresh = Date()
    }

    /// Mark an agenda task complete in the source (Obsidian = source of truth),
    /// drop it from the list immediately, then sync so the destination follows.
    /// The file mutation runs off the main actor so the menu never freezes. (audit #1)
    func completeAgendaItem(_ task: SyncTask) async {
        let cfg = config.deepCopy()
        let type = cfg.taskSourceType
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            let source = SyncManager.createSource(for: type, config: cfg)
            do { _ = try source.markTaskComplete(task: task, completionDate: Date(), config: cfg); return .success(()) }
            catch { return .failure(error) }
        }.value
        switch result {
        case .success:
            agenda.removeAll { $0.id == task.id }        // optimistic UI on main
            allOpenTasks.removeAll { $0.id == task.id }  // pinned window follows too
        case .failure(let error):
            showErrorMessage("Couldn't complete “\(task.title)”: \(error.localizedDescription)")
            return
        }
        await syncActiveProfileOnly()
        // The sync just rewrote vault lines, so every other Today row now holds a
        // stale line index. Force a re-scan so the next completion acts on fresh
        // positions (the content-relocation guard tolerates drift, but this keeps
        // the list itself accurate — e.g. tasks completed elsewhere disappear).
        await refreshAgenda(force: true)
    }

    // MARK: - Diff preview (forced dry-run)

    /// Run a forced dry-run across all enabled profiles and stash the aggregated
    /// result in `previewResult` for the UI to display. Mutates nothing on disk
    /// (dry-run skips every write and state save). (Diff preview)
    func startPreview() async {
        guard !isSyncing, !isPreviewing else { return }
        updateSourceAndDestination()
        let enabled = profileStore.enabledProfiles
        guard !enabled.isEmpty else {
            showErrorMessage("No sync profiles are enabled. Enable a profile in Settings.")
            return
        }
        if enabled.contains(where: { $0.id == profileStore.activeProfileId }) {
            _ = ensureActiveVaultAccess()
        }

        isPreviewing = true
        previewResult = nil
        statusMessage = "Previewing changes…"

        var aggregate = SyncEngine.SyncResult()
        aggregate.isDryRun = true
        for profile in enabled {
            let result = await previewSingleProfile(profile)
            aggregate = SyncManager.mergeResults(aggregate, result)
        }

        previewResult = aggregate
        isPreviewing = false
        statusMessage = "Preview ready: \(aggregate.summary)"
    }

    // MARK: - Sync health (pre-flight check)

    /// Gather the facts a health check needs, then hand them to the pure
    /// evaluator. Runs a dry run under the hood, so it never writes anything.
    func runHealthCheck() async {
        guard !isSyncing, !isPreviewing, !isCheckingHealth else { return }
        updateSourceAndDestination()
        isCheckingHealth = true
        statusMessage = "Checking sync health…"
        defer {
            isCheckingHealth = false
        }

        let cfg = config
        let fileManager = FileManager.default
        let vaultExists = !cfg.vaultPath.isEmpty && fileManager.fileExists(atPath: cfg.vaultPath)

        // Whitelisted folders that aren't on disk — the usual cause of "nothing syncs".
        var missingFolders: [String] = []
        if vaultExists {
            let vaultURL = URL(fileURLWithPath: cfg.vaultPath)
            for entry in cfg.includedFolders {
                let trimmed = entry.trimmingCharacters(in: CharacterSet(charactersIn: "/ ."))
                guard !trimmed.isEmpty else { continue }   // "/" root sentinel
                if !fileManager.fileExists(atPath: vaultURL.appendingPathComponent(trimmed).path) {
                    missingFolders.append(entry)
                }
            }
        }

        // Scan once with the filter off to tell "no tasks at all" apart from
        // "tasks exist but the filter excludes them" — different problems.
        var scanned = 0
        var eligible = 0
        if vaultExists {
            let unfiltered = cfg.deepCopy()
            unfiltered.globalFilter = ""
            scanned = (try? taskSource.scanTasks(config: unfiltered))?.count ?? 0
            eligible = cfg.globalFilter.trimmingCharacters(in: .whitespaces).isEmpty
                ? scanned
                : ((try? taskSource.scanTasks(config: cfg))?.count ?? 0)
        }

        // A dry run tells us what a real sync would delete.
        var pendingDeletions: [String] = []
        for profile in profileStore.enabledProfiles {
            let result = await previewSingleProfile(profile)
            pendingDeletions += result.details
                .filter { $0.action == .deleted }
                .map(\.taskTitle)
        }

        // Is the inbox inside the whitelist? Remindian force-includes it either
        // way (#81), but saying so explains an otherwise surprising scan scope.
        let inbox = cfg.inboxFilePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let whitelist = cfg.includedFolders
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/ .")) }
            .filter { !$0.isEmpty }
        let rootOptedIn = cfg.includedFolders.contains {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return t == "/" || t == "." || t == "./"
        }
        let inboxOutside = !whitelist.isEmpty && !inbox.isEmpty && !rootOptedIn
            && !whitelist.contains { inbox == $0 || inbox.hasPrefix($0 + "/") }

        let input = SyncHealth.Input(
            vaultPathExists: vaultExists,
            vaultPath: cfg.vaultPath,
            missingWhitelistFolders: missingFolders,
            scannedTaskCount: scanned,
            eligibleTaskCount: eligible,
            globalFilter: cfg.globalFilter,
            pendingDeletionTitles: pendingDeletions,
            unresolvedConflictCount: pendingConflicts.count,
            lastSyncErrorCount: lastSyncResult?.errors.count ?? 0,
            mappingCount: cfg.listMappings.count + cfg.filePathMappings.count + cfg.folderPathMappings.count,
            destinationAuthorized: hasDestinationAccess,
            destinationName: taskDestination.destinationName,
            inboxRelativePath: cfg.inboxFilePath,
            inboxOutsideWhitelist: inboxOutside,
            isDryRun: cfg.dryRunMode,
            duplicateReminderCount: await previewDuplicateReminders(ignoreDueDate: true).count
        )

        let report = SyncHealth.evaluate(input)
        healthReport = report
        statusMessage = report.isHealthy
            ? "Sync health: no problems found"
            : "Sync health: \(report.criticalCount) critical, \(report.warningCount) warning"
    }

    private func previewSingleProfile(_ profile: SyncProfile) async -> SyncEngine.SyncResult {
        let cfg = profile.config.deepCopy()
        cfg.dryRunMode = true
        var pre = SyncEngine.SyncResult()
        pre.isDryRun = true

        guard !cfg.vaultPath.isEmpty else {
            pre.errors.append(ProfileSyncIssue.notConfigured(profile.name)); return pre
        }
        if !FileManager.default.isReadableFile(atPath: cfg.vaultPath),
           !resolveVaultBookmark(forPath: cfg.vaultPath),
           !FileManager.default.isReadableFile(atPath: cfg.vaultPath) {
            pre.errors.append(ProfileSyncIssue.vaultAccess(profile.name, cfg.vaultPath)); return pre
        }
        let source = SyncManager.createSource(for: cfg.taskSourceType, config: cfg)
        let destination = SyncManager.createDestination(for: cfg.taskDestinationType, config: cfg)
        let access = (try? await destination.requestAccess()) ?? false
        guard access else {
            pre.errors.append(ProfileSyncIssue.destinationAccess(profile.name, destination.destinationName)); return pre
        }
        // Dry-run engine — never writes mappings or files (Step 7 + edits are
        // gated on !dryRunMode), so this is purely read-only.
        let engine = SyncEngine(source: source, destination: destination,
                                stateLocation: cfg.syncStateLocation, vaultPath: cfg.vaultPath,
                                profileKey: profile.stateKey)
        return await engine.performSync(config: cfg) { [weak self] message in
            Task { @MainActor in self?.statusMessage = "Preview: \(message)" }
        }
    }

    /// Ensure the active profile's vault is readable. When `interactive`, falls
    /// back to a modal vault-picker; otherwise resolves the bookmark silently
    /// and returns false on failure (never pops a dialog). (audit #14)
    @discardableResult
    private func ensureActiveVaultAccess(interactive: Bool = true) -> Bool {
        guard !config.vaultPath.isEmpty else { return false }
        if FileManager.default.isReadableFile(atPath: config.vaultPath) { return true }
        debugLog("[SyncManager] Active vault not readable, attempting to resolve bookmark...")
        if resolveVaultBookmark() { return true }
        guard interactive else {
            debugLog("[SyncManager] Vault not readable (non-interactive) — skipping picker.")
            return false
        }
        debugLog("[SyncManager] Bookmark resolution failed, auto-prompting vault re-selection")
        selectVaultPath()
        return !config.vaultPath.isEmpty && FileManager.default.isReadableFile(atPath: config.vaultPath)
    }

    /// Sync one profile, building (or reusing, for the active profile) its
    /// engine and verifying vault + destination access first.
    private func syncSingleProfile(_ profile: SyncProfile, isActive: Bool) async -> SyncEngine.SyncResult {
        let cfg = profile.config
        var pre = SyncEngine.SyncResult()
        pre.isDryRun = cfg.dryRunMode

        guard !cfg.vaultPath.isEmpty else {
            pre.errors.append(ProfileSyncIssue.notConfigured(profile.name)); return pre
        }
        if !FileManager.default.isReadableFile(atPath: cfg.vaultPath),
           !resolveVaultBookmark(forPath: cfg.vaultPath),
           !FileManager.default.isReadableFile(atPath: cfg.vaultPath) {
            pre.errors.append(ProfileSyncIssue.vaultAccess(profile.name, cfg.vaultPath)); return pre
        }

        let source = isActive ? taskSource : SyncManager.createSource(for: cfg.taskSourceType, config: cfg)
        let destination = isActive ? taskDestination : SyncManager.createDestination(for: cfg.taskDestinationType, config: cfg)

        let access = (try? await destination.requestAccess()) ?? false
        if isActive { hasDestinationAccess = access }
        guard access else {
            pre.errors.append(ProfileSyncIssue.destinationAccess(profile.name, destination.destinationName)); return pre
        }

        let engine = isActive
            ? syncEngine
            : SyncEngine(source: source, destination: destination,
                         stateLocation: cfg.syncStateLocation, vaultPath: cfg.vaultPath,
                         profileKey: profile.stateKey)
        return await engine.performSync(config: cfg) { [weak self] message in
            Task { @MainActor in self?.statusMessage = message }
        }
    }

    /// Combine two sync results into one aggregate (counts summed, lists concatenated).
    private static func mergeResults(_ a: SyncEngine.SyncResult, _ b: SyncEngine.SyncResult) -> SyncEngine.SyncResult {
        var r = SyncEngine.SyncResult()
        r.created = a.created + b.created
        r.updated = a.updated + b.updated
        r.deleted = a.deleted + b.deleted
        r.completionsWrittenBack = a.completionsWrittenBack + b.completionsWrittenBack
        r.metadataWrittenBack = a.metadataWrittenBack + b.metadataWrittenBack
        r.conflicts = a.conflicts + b.conflicts
        r.errors = a.errors + b.errors
        r.details = a.details + b.details
        r.isDryRun = a.isDryRun || b.isDryRun
        r.duration = a.duration + b.duration
        return r
    }

    /// Apply the aggregated result to published state, logging, and notifications.
    private func finalizeSyncResult(_ result: SyncEngine.SyncResult, wasFirstSync: Bool) {
        debugLog("[SyncManager] Sync complete: \(result.summary), errors: \(result.errors.count), details: \(result.details.count)")
        lastSyncResult = result
        lastSyncDate = Date()
        pendingConflicts = result.conflicts
        isFirstSync = false
        syncLog.addEntry(from: result)

        if config.enableNotifications {
            if !result.errors.isEmpty {
                NotificationService.shared.sendNotification(
                    title: "Sync Error",
                    body: "\(result.errors.count) error(s) during sync. \(result.summary)",
                    category: .syncError
                )
            } else if wasFirstSync {
                NotificationService.shared.sendNotification(
                    title: "First Sync Complete",
                    body: result.summary,
                    category: .syncComplete
                )
            }
        }

        if result.errors.isEmpty {
            statusMessage = result.summary
        } else {
            var seen = Set<String>()
            var uniqueMessages: [String] = []
            for error in result.errors {
                let msg = error.localizedDescription
                if seen.insert(msg).inserted { uniqueMessages.append(msg) }
            }
            let errorSummary = uniqueMessages.joined(separator: "\n")
            let countNote = result.errors.count > uniqueMessages.count ? " (\(result.errors.count) total)" : ""
            showErrorMessage("Sync completed with errors\(countNote):\n\(errorSummary)")
            statusMessage = "Sync completed with \(result.errors.count) error\(result.errors.count == 1 ? "" : "s")"
        }
    }

    /// Cancel a running sync operation (#26)
    func cancelSync() {
        guard isSyncing else { return }
        currentSyncTask?.cancel()
        syncEngine.requestCancellation()
        isSyncing = false
        statusMessage = "Sync cancelled"
        debugLog("[SyncManager] Sync cancelled by user")
    }

    // MARK: - Conflict Resolution

    func resolveConflict(_ conflict: SyncEngine.SyncConflict, choice: SyncEngine.SyncConflict.ConflictResolutionChoice) {
        Task {
            do {
                try await syncEngine.resolveConflict(conflict, with: choice, config: config)
                pendingConflicts.removeAll { $0.task.id == conflict.task.id }
            } catch {
                showErrorMessage("Failed to resolve conflict: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Auto Sync

    private func setupAutoSync() {
        syncTimer?.invalidate()
        syncTimer = nil

        // Don't arm the interval timer in Safe Mode. (#80)
        guard !SafeMode.isActive else { return }

        // Auto-sync is per profile, so a work pipeline can run every 5 minutes
        // while a personal one runs hourly. The timer ticks at the shortest
        // enabled interval and each tick syncs only the profiles that are due.
        let schedules = profileStore.enabledProfiles
            .filter { $0.config.enableAutoSync }
            .map { SyncManager.clampedIntervalMinutes($0.config.syncIntervalMinutes) }
        guard let tickMinutes = schedules.min() else { return }

        let interval = TimeInterval(tickMinutes * 60)
        syncTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.runDueProfiles()
            }
        }

    }

    /// Clamp a configured interval to a sane range.
    ///
    /// The low clamp stops a corrupt config scheduling a continuously-firing
    /// timer; the high clamp stops `minutes * 60` overflowing `Int` (#80 class).
    static func clampedIntervalMinutes(_ minutes: Int) -> Int {
        min(max(1, minutes), 24 * 60)
    }

    /// Profiles whose own interval has elapsed since they last ran on the timer.
    static func profilesDue(
        _ profiles: [SyncProfile],
        lastRun: [String: Date],
        now: Date
    ) -> [SyncProfile] {
        profiles.filter { profile in
            guard profile.config.enableAutoSync else { return false }
            guard let last = lastRun[profile.id] else { return true }   // never run → due
            let minutes = clampedIntervalMinutes(profile.config.syncIntervalMinutes)
            return now.timeIntervalSince(last) >= TimeInterval(minutes * 60)
        }
    }

    /// Timer tick: sync only the profiles that are actually due right now.
    private func runDueProfiles() async {
        let due = SyncManager.profilesDue(
            profileStore.enabledProfiles,
            lastRun: lastAutoSyncByProfile,
            now: Date()
        )
        guard !due.isEmpty else { return }
        let now = Date()
        for profile in due { lastAutoSyncByProfile[profile.id] = now }
        await performSync(interactive: false, onlyProfileIds: Set(due.map(\.id)))
    }

    /// Leave Safe Mode at the user's request: clear the sticky flag, re-arm the
    /// automatic triggers, and refresh the agenda. Does NOT auto-sync — the user
    /// can hit "Sync Now" when ready. (#80)
    func resumeFromSafeMode() {
        SafeMode.resume()
        isInSafeMode = false
        statusMessage = "Sync resumed"
        setupAutoSync()
        updateFileWatcher()
        Task { await refreshAgenda(force: true) }
    }

    // MARK: - Global Hotkey

    func updateHotKey() {
        if config.globalHotKeyEnabled {
            HotKeyService.shared.register(
                keyCode: config.globalHotKeyCode,
                modifiers: config.globalHotKeyModifiers
            ) { [weak self] in
                Task { @MainActor in
                    await self?.performSync(interactive: false)
                }
            }
        } else {
            HotKeyService.shared.unregister()
        }
    }

    // MARK: - File Watcher

    func updateFileWatcher() {
        // The file watcher triggers automatic syncs on every vault change — the
        // exact loop that bricked the app. Keep it off in Safe Mode. (#80)
        if config.enableFileWatcher && !config.vaultPath.isEmpty && !SafeMode.isActive {
            FileWatcherService.shared.startWatching(path: config.vaultPath) { [weak self] in
                Task { @MainActor in
                    debugLog("[SyncManager] File watcher triggered sync")
                    await self?.performSync(interactive: false)
                }
            }
        } else {
            FileWatcherService.shared.stopWatching()
        }
    }

    // MARK: - List Management

    func refreshLists() {
        Task {
            availableLists = await taskDestination.getAvailableLists()
            debugLog("[SyncManager] Refreshed lists: \(availableLists)")
        }
    }

    // MARK: - Configuration

    func selectVaultPath() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.message = "Select your Obsidian vault folder"
        panel.prompt = "Select Vault"

        if panel.runModal() == .OK, let url = panel.url {
            config.vaultPath = url.path

            // Save security-scoped bookmark for sandbox persistence
            do {
                let bookmark = try url.bookmarkData(
                    options: .withSecurityScope,
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                )
                UserDefaults.standard.set(bookmark, forKey: "vaultBookmark")
                // Also store keyed by path so other profiles pointing at this
                // same vault can resolve access without re-prompting. (multi-profile)
                UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey(forPath: url.path))
                debugLog("[SyncManager] Saved vault bookmark for: \(url.path)")

                // Start accessing immediately
                if url.startAccessingSecurityScopedResource() {
                    debugLog("[SyncManager] Security-scoped access started for: \(url.path)")
                } else {
                    debugLog("[SyncManager] Warning: startAccessingSecurityScopedResource returned false")
                }
            } catch {
                debugLog("[SyncManager] Failed to save bookmark: \(error)")
                // Even without bookmark, NSOpenPanel grants temporary access
                // so the current session will work
            }

            // Trigger an initial sync after vault selection
            debugLog("[SyncManager] Vault selected, triggering initial sync...")
            Task {
                await performSync()
            }
        }
    }

    /// UserDefaults key for a per-vault-path security-scoped bookmark.
    static func bookmarkKey(forPath path: String) -> String { "vaultBookmark::\(path)" }

    /// Resolve a security-scoped bookmark for a specific vault path (non-active
    /// profiles). Best-effort, no prompting. Returns true if access started.
    @discardableResult
    func resolveVaultBookmark(forPath path: String) -> Bool {
        let data = UserDefaults.standard.data(forKey: Self.bookmarkKey(forPath: path))
            ?? (path == config.vaultPath ? UserDefaults.standard.data(forKey: "vaultBookmark") : nil)
        guard let data = data else { return false }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale),
              !isStale else { return false }
        return url.startAccessingSecurityScopedResource()
    }

    /// Resolve the saved bookmark on app launch to restore file access.
    func resolveVaultBookmark() -> Bool {
        guard let data = UserDefaults.standard.data(forKey: "vaultBookmark") else {
            debugLog("[SyncManager] No vault bookmark saved in UserDefaults")
            return false
        }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            debugLog("[SyncManager] Failed to resolve vault bookmark")
            return false
        }

        if isStale {
            debugLog("[SyncManager] Vault bookmark is stale")
            showErrorMessage("Vault access has expired. Please re-select your Obsidian vault in Settings.")
            return false
        }

        guard url.startAccessingSecurityScopedResource() else {
            debugLog("[SyncManager] Failed to start accessing security-scoped resource for: \(url.path)")
            return false
        }
        debugLog("[SyncManager] Security-scoped access granted for: \(url.path)")

        // Ensure config.vaultPath is set from the resolved bookmark
        if config.vaultPath.isEmpty || config.vaultPath != url.path {
            debugLog("[SyncManager] Updating vaultPath from bookmark: \(url.path)")
            config.vaultPath = url.path
        }

        return true
    }

    func addListMapping(obsidianTag: String, remindersList: String) {
        let mapping = SyncConfiguration.ListMapping(
            obsidianTag: obsidianTag,
            remindersList: remindersList
        )
        config.listMappings.append(mapping)
    }

    func removeListMapping(at index: Int) {
        guard index < config.listMappings.count else { return }
        config.listMappings.remove(at: index)
    }

    /// Remove by stable id. Preferred over `removeListMapping(at:)` because it
    /// pairs with a `ForEach(syncManager.config.listMappings)` (no enumerated
    /// snapshot), which lets SwiftUI observe the underlying @Published array
    /// and redraw immediately. See #62.3.
    func removeListMapping(id: UUID) {
        config.listMappings.removeAll { $0.id == id }
    }

    func addNoteTagMapping(tag: String, remindersList: String) {
        let cleaned = tag.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard !cleaned.isEmpty else { return }
        config.noteTagMappings.append(.init(obsidianTag: cleaned, remindersList: remindersList))
    }

    func removeNoteTagMapping(id: UUID) {
        config.noteTagMappings.removeAll { $0.id == id }
    }

    func addHeadingMapping(heading: String, remindersList: String) {
        let normalized = SyncConfiguration.normalizedHeading(heading)
        guard !normalized.isEmpty else { return }
        config.headingMappings.append(.init(heading: normalized, remindersList: remindersList))
    }

    func removeHeadingMapping(id: UUID) {
        config.headingMappings.removeAll { $0.id == id }
    }

    func removeHeadingMapping(at index: Int) {
        guard config.headingMappings.indices.contains(index) else { return }
        config.headingMappings.remove(at: index)
    }

    func addFileMapping(filePath: String, remindersList: String) {
        let mapping = SyncConfiguration.FileMapping(
            filePath: filePath,
            remindersList: remindersList
        )
        config.filePathMappings.append(mapping)
    }

    func removeFileMapping(at index: Int) {
        guard index < config.filePathMappings.count else { return }
        config.filePathMappings.remove(at: index)
    }

    func removeFileMapping(id: UUID) {
        config.filePathMappings.removeAll { $0.id == id }
    }

    func addFolderMapping(folderPath: String, remindersList: String) {
        let mapping = SyncConfiguration.FolderMapping(
            folderPath: folderPath,
            remindersList: remindersList
        )
        config.folderPathMappings.append(mapping)
    }

    func removeFolderMapping(at index: Int) {
        guard index < config.folderPathMappings.count else { return }
        config.folderPathMappings.remove(at: index)
    }

    func removeFolderMapping(id: UUID) {
        config.folderPathMappings.removeAll { $0.id == id }
    }

    func updateDockIconVisibility() {
        if config.hideDockIcon {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
        }
    }

    func updateAppIcon() {
        if config.forceDarkIcon {
            // Force the entire app into dark mode appearance.
            // This gives a dark UI and the asset catalog automatically resolves
            // the dark variant of the app icon.
            NSApp.appearance = NSAppearance(named: .darkAqua)
        } else {
            // Reset so the system picks light/dark automatically
            NSApp.appearance = nil
        }
        // Also refresh the dock icon to match the current appearance
        refreshDockIcon()
    }

    /// Set the dock icon to match the current effective appearance (light/dark).
    /// In dark mode, we explicitly set the dark variant since AppIcon luminosity
    /// appearances in the asset catalog are not reliably resolved at runtime.
    /// In light mode, we reset to nil so macOS uses the default AppIcon natively.
    func refreshDockIcon() {
        // From macOS 26 the system renders the Icon Composer icon itself —
        // light, dark, tinted, with live glass. Replacing it with a flat PNG
        // would throw that away, so the override below is for older systems.
        if #available(macOS 26, *) {
            NSApp.applicationIconImage = nil
            return
        }
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if isDark {
            if let icon = NSImage(named: "AppIconDark") {
                NSApp.applicationIconImage = paddedIcon(icon)
            }
        } else {
            // Let macOS handle it natively from the asset catalog
            NSApp.applicationIconImage = nil
        }
    }

    /// Add transparent padding around an icon image to match the standard macOS
    /// dock icon sizing. Without this, programmatically set icons appear larger
    /// than native asset catalog icons.
    private func paddedIcon(_ source: NSImage) -> NSImage {
        let canvasSize = NSSize(width: 1024, height: 1024)
        // macOS dock icons have ~10% inset on each side to match native sizing
        let inset: CGFloat = 100
        let iconRect = NSRect(
            x: inset, y: inset,
            width: canvasSize.width - inset * 2,
            height: canvasSize.height - inset * 2
        )
        let padded = NSImage(size: canvasSize)
        padded.lockFocus()
        source.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        padded.unlockFocus()
        return padded
    }

    // MARK: - mtn Binary Selection (Sandbox)

    #if !APPSTORE
    func selectMtnBinary() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.canCreateDirectories = false
        panel.message = "Select the mtn binary (run 'which mtn' in Terminal to find it)"
        panel.prompt = "Select"
        panel.directoryURL = URL(fileURLWithPath: "/opt/homebrew/bin")
        panel.showsHiddenFiles = true

        if panel.runModal() == .OK, let url = panel.url {
            config.taskNotesMtnPath = url.path

            // Save security-scoped bookmark for persistent sandbox access
            TaskNotesSource.saveMtnBookmark(for: url)

            // Rebuild source with new path
            updateSourceAndDestination()

            debugLog("[SyncManager] Selected mtn binary: \(url.path)")
        }
    }
    #endif

    // MARK: - Launch at Login

    func updateLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                    debugLog("[SyncManager] Registered launch at login")
                } else {
                    try SMAppService.mainApp.unregister()
                    debugLog("[SyncManager] Unregistered launch at login")
                }
            } catch {
                debugLog("[SyncManager] Launch at login failed: \(error)")
            }
        }
    }

    // MARK: - TickTick OAuth

    /// Initiate the TickTick OAuth flow by opening the browser.
    func connectTickTick() {
        guard let destination = taskDestination as? TickTickDestination else {
            // Create a temporary destination to start the flow
            let tmp = TickTickDestination()
            tmp.startOAuthFlow()
            return
        }
        destination.startOAuthFlow()
    }

    /// Exchange a TickTick OAuth authorization code for tokens.
    func handleTickTickOAuthCode(_ code: String) {
        Task {
            do {
                let destination: TickTickDestination
                if let existing = taskDestination as? TickTickDestination {
                    destination = existing
                } else {
                    destination = TickTickDestination()
                }
                try await destination.exchangeCodeForToken(code)

                // Store tokens in config
                config.tickTickAccessToken = destination.accessToken
                config.tickTickRefreshToken = destination.refreshToken
                config.tickTickTokenExpiry = destination.tokenExpiry
                persistAndApplyConfigChange() // writes profiles.json, not just the legacy config.json (audit #16)

                // Recreate destination with new tokens
                updateSourceAndDestination()
                refreshLists()

                debugLog("[SyncManager] TickTick connected successfully")
            } catch {
                showErrorMessage("TickTick connection failed: \(error.localizedDescription)")
                debugLog("[SyncManager] TickTick OAuth error: \(error)")
            }
        }
    }

    /// Disconnect TickTick by clearing stored tokens.
    func disconnectTickTick() {
        config.tickTickAccessToken = ""
        config.tickTickRefreshToken = ""
        config.tickTickTokenExpiry = nil
        persistAndApplyConfigChange() // persist to profiles.json (audit #16)
        updateSourceAndDestination()
        debugLog("[SyncManager] TickTick disconnected")
    }

    func resetSyncState() {
        syncEngine.resetSyncState()
        lastSyncResult = nil
        lastSyncDate = nil
        pendingConflicts = []
        isFirstSync = true
        syncLog.clear()
        statusMessage = "Sync state reset — all mappings and history cleared"
        debugLog("[SyncManager] Full sync state reset: mappings, log, and history cleared")

        // Also clear the debug log to remove any stale references (#30)
        let logURL = remindianAppSupportDir()?.appendingPathComponent("debug.log")
        if let logURL = logURL {
            try? "".write(to: logURL, atomically: true, encoding: .utf8)
        }
    }

    func clearSyncLog() {
        syncLog.clear()
    }

    // MARK: - Maintenance: remove duplicate reminders (Apple Reminders only)

    /// Count duplicate reminders that "Remove Duplicate Reminders" would delete
    /// (a dry run). Returns 0 if the active destination isn't Apple Reminders.
    /// Titles that a duplicate cleanup would remove. See `removeDuplicateReminders`
    /// for what `ignoreDueDate` widens.
    func previewDuplicateReminders(ignoreDueDate: Bool = false) async -> [String] {
        updateSourceAndDestination()
        guard let dest = taskDestination as? RemindersDestination else { return [] }
        return (try? await dest.removeDuplicateReminders(dryRun: true, ignoreDueDate: ignoreDueDate, mappedIds: allMappedReminderIds())) ?? []
    }

    /// Every reminder some profile has tied to a vault task. A duplicate cleanup
    /// never deletes these, and only looks at groups that contain one (or an
    /// Obsidian-linked reminder).
    private func allMappedReminderIds() -> Set<String> {
        var ids = Set<String>()
        for profile in profileStore.profiles {
            // The active profile's live settings, not its last saved copy.
            let cfg = profile.id == profileStore.activeProfileId ? config : profile.config
            let state = SyncState.load(location: cfg.syncStateLocation,
                                       vaultPath: cfg.vaultPath,
                                       seedFromAppSupportIfMissing: false,
                                       profileKey: profile.stateKey)
            ids.formUnion(state.mappings.map { $0.remindersId })
        }
        return ids
    }

    /// Delete duplicate reminders. Returns the number removed.
    @discardableResult
    func removeDuplicateReminders(ignoreDueDate: Bool = false) async -> Int {
        guard let dest = taskDestination as? RemindersDestination else { return 0 }
        let removed = ((try? await dest.removeDuplicateReminders(dryRun: false, ignoreDueDate: ignoreDueDate, mappedIds: allMappedReminderIds())) ?? []).count
        statusMessage = "Removed \(removed) duplicate reminder\(removed == 1 ? "" : "s")"
        debugLog("[SyncManager] Removed \(removed) duplicate reminders (ignoreDueDate=\(ignoreDueDate))")
        return removed
    }

    // MARK: - Vault cleanup (duplicate task lines)

    /// Duplicate task lines in the vault, as "file — title" strings for preview.
    /// Scans the same files a sync would, so it can't report lines the sync
    /// doesn't consider tasks.
    func previewVaultDuplicates() async -> [String] {
        await vaultDuplicates(apply: false).summaries
    }

    /// Remove duplicate task lines, keeping the first copy of each. Every touched
    /// file is backed up first — this edits the user's notes, so it must be undoable.
    @discardableResult
    func removeVaultDuplicates() async -> Int {
        let result = await vaultDuplicates(apply: true)
        statusMessage = "Removed \(result.count) duplicate line\(result.count == 1 ? "" : "s") from the vault"
        debugLog("[SyncManager] Vault cleanup removed \(result.count) duplicate task lines")
        return result.count
    }

    private func vaultDuplicates(apply: Bool) async -> (count: Int, summaries: [String]) {
        let vaultPath = config.vaultPath
        guard !vaultPath.isEmpty,
              FileManager.default.fileExists(atPath: vaultPath) else { return (0, []) }

        // Resolved: an enumerator does not descend into a vault that is a symlink.
        let vaultURL = URL(fileURLWithPath: vaultPath).resolvingSymlinksInPath()
        guard let enumerator = FileManager.default.enumerator(
            at: vaultURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return (0, []) }

        var summaries: [String] = []
        var removed = 0

        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension.lowercased() == "md",
                  let content = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }

            let duplicates = VaultCleanup.duplicateTaskLines(in: content)
            guard !duplicates.isEmpty else { continue }

            let name = fileURL.lastPathComponent
            summaries += duplicates.map { "\(name): \($0.title)" }

            if apply {
                _ = try? FileBackupService.shared.backupFile(at: fileURL)
                let cleaned = VaultCleanup.removingLines(duplicates.map(\.lineIndex), from: content)
                if (try? cleaned.write(to: fileURL, atomically: true, encoding: .utf8)) != nil {
                    removed += duplicates.count
                }
            }
        }
        return (apply ? removed : summaries.count, summaries)
    }

    // MARK: - Error Handling

    private func showErrorMessage(_ message: String) {
        errorMessage = message
        showError = true
    }
}
