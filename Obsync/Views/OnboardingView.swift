import SwiftUI
import Combine

/// Onboarding wizard shown on first launch to guide users through setup.
struct OnboardingView: View {
    @EnvironmentObject var syncManager: SyncManager
    @Binding var isPresented: Bool
    @State private var currentStep = 0
    @State private var isRequestingAccess = false
    @State private var isSyncing = false

    @State private var newMappingTag = ""
    @State private var newMappingList = ""

    private let totalSteps = 6

    var body: some View {
        VStack(spacing: 0) {
            // Progress indicator
            HStack(spacing: 8) {
                ForEach(0..<totalSteps, id: \.self) { step in
                    Circle()
                        .fill(step <= currentStep ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
            }
            .padding(.top, 20)

            // Content area
            Group {
                switch currentStep {
                case 0: welcomeStep
                case 1: sourceDestinationStep
                case 2: vaultStep
                case 3: remindersStep
                case 4: configureStep
                case 5: finishStep
                default: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Navigation buttons
            HStack {
                if currentStep > 0 {
                    Button("Back") {
                        withAnimation { currentStep -= 1 }
                    }
                }

                Spacer()

                if currentStep < totalSteps - 1 {
                    Button("Next") {
                        withAnimation { currentStep += 1 }
                    }
                    .keyboardShortcut(.return, modifiers: [])
                    .disabled(!canAdvance)
                } else {
                    Button("Get Started") {
                        completeOnboarding()
                    }
                    .keyboardShortcut(.return, modifiers: [])
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
        }
        .frame(width: 500, height: 400)
        .onReceive(OAuthCallbackHandler.shared.$tickTickAuthCode.compactMap { $0 }) { _ in
            // When TickTick OAuth completes, the token exchange happens in SyncManager.
            // Re-check access after a short delay to let the token exchange finish.
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await syncManager.requestDestinationAccess()
            }
        }
    }

    // MARK: - Steps

    private var welcomeStep: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(.accentColor)

            Text("Welcome to Remindian")
                .font(.title)
                .fontWeight(.bold)

            Text("Sync your Obsidian Tasks with Apple Reminders.\nLet's get you set up in a few quick steps.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal, 40)

            Spacer()
        }
    }

    private var sourceDestinationStep: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 48))
                .foregroundColor(.accentColor)

            Text("Choose Your Setup")
                .font(.title2)
                .fontWeight(.semibold)

            VStack(alignment: .leading, spacing: 12) {
                GroupBox("Task Source") {
                    Picker("Read tasks from:", selection: $syncManager.config.taskSourceType) {
                        ForEach(SyncConfiguration.TaskSourceType.allCases, id: \.self) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(4)

                    Text(syncManager.config.taskSourceType == .obsidianTasks
                         ? "Reads inline tasks (- [ ] Task 📅 2026-01-01) from your vault"
                         : "Reads TaskNotes files with YAML frontmatter from your vault")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 4)

                    if syncManager.config.taskSourceType == .taskNotes {
                        HStack {
                            Text("Folder:")
                                .font(.caption)
                            TextField("TaskNotes/Tasks", text: $syncManager.config.taskNotesFolder)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                        .padding(.horizontal, 4)
                    }
                }

                GroupBox("Sync To") {
                    Picker("Sync tasks to:", selection: $syncManager.config.taskDestinationType) {
                        ForEach(SyncConfiguration.TaskDestinationType.allCases.filter(Self.isOfferedDestination), id: \.self) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .padding(4)

                    Text(destinationDescription)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 4)

                    if syncManager.config.taskDestinationType == .things3 {
                        HStack {
                            Text("Auth Token:")
                                .font(.caption)
                            SecureField("From Things Settings", text: $syncManager.config.things3AuthToken)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                        .padding(.horizontal, 4)
                    }

                    if syncManager.config.taskDestinationType == .todoist {
                        HStack {
                            Text("API Token:")
                                .font(.caption)
                            SecureField("From Todoist Settings", text: $syncManager.config.todoistApiToken)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                        .padding(.horizontal, 4)
                    }

                    if syncManager.config.taskDestinationType == .asana {
                        HStack {
                            Text("API Token:")
                                .font(.caption)
                            SecureField("Personal Access Token", text: $syncManager.config.asanaApiToken)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                        .padding(.horizontal, 4)
                    }

                    if syncManager.config.taskDestinationType == .linear {
                        HStack {
                            Text("API Key:")
                                .font(.caption)
                            SecureField("Personal API Key", text: $syncManager.config.linearApiKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                        .padding(.horizontal, 4)
                    }

                    if syncManager.config.taskDestinationType == .calendarFeed {
                        HStack {
                            Text("Output path:")
                                .font(.caption)
                            TextField("~/Documents/tasks.ics", text: $syncManager.config.calendarFeedOutputPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                        .padding(.horizontal, 4)
                    }
                }
            }
            .padding(.horizontal, 30)
            .onChange(of: syncManager.config.taskSourceType) { _ in
                syncManager.updateSourceAndDestination()
            }
            .onChange(of: syncManager.config.taskDestinationType) { _ in
                syncManager.updateSourceAndDestination()
            }

            Spacer()
        }
    }

    private var vaultStep: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "folder.fill")
                .font(.system(size: 48))
                .foregroundColor(.accentColor)

            Text("Select Your Vault")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Choose the Obsidian vault folder that contains your tasks.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal, 40)

            if !syncManager.config.vaultPath.isEmpty {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(syncManager.config.vaultPath)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                .padding(.horizontal, 40)
            }

            Button("Browse...") {
                syncManager.selectVaultPath()
            }
            .buttonStyle(.borderedProminent)

            Spacer()
        }
    }

    private var remindersStep: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "checklist")
                .font(.system(size: 48))
                .foregroundColor(.accentColor)

            Text("\(syncManager.config.taskDestinationType.displayName) Access")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Remindian needs permission to access \(syncManager.config.taskDestinationType.displayName) to sync your tasks.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal, 40)

            if syncManager.hasDestinationAccess {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("Access granted")
                }
            } else if syncManager.config.taskDestinationType == .tickTick {
                if syncManager.config.tickTickAccessToken.isEmpty {
                    Button("Connect TickTick") {
                        syncManager.connectTickTick()
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("Connected to TickTick")
                    }
                }
            } else if syncManager.config.taskDestinationType == .things3 {
                VStack(spacing: 8) {
                    Button(isRequestingAccess ? "Requesting..." : "Grant Access") {
                        isRequestingAccess = true
                        Task {
                            await syncManager.requestDestinationAccess()
                            isRequestingAccess = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRequestingAccess)

                    Button("Open System Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    }
                    .font(.caption)
                }
            } else {
                Button(isRequestingAccess ? "Requesting..." : "Grant Access") {
                    isRequestingAccess = true
                    Task {
                        await syncManager.requestDestinationAccess()
                        isRequestingAccess = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRequestingAccess)
            }

            Spacer()
        }
    }

    private var configureStep: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 48))
                    .foregroundColor(.accentColor)
                    .padding(.top, 10)

                Text("Configure Sync")
                    .font(.title2)
                    .fontWeight(.semibold)

                Text("Optional — you can always change these in Settings.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                // Folder filtering
                GroupBox("Folder Filtering") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Only scan these folders (whitelist)")
                            .font(.caption).fontWeight(.medium)
                        TextField("e.g. Work, Personal", text: Binding(
                            get: { syncManager.config.includedFolders.joined(separator: ", ") },
                            set: { syncManager.config.includedFolders = $0.split(separator: ",").map { String($0.trimmingCharacters(in: .whitespaces)) } }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))

                        Text("Leave empty to scan the entire vault. Only the listed folders are scanned (the inbox file is always included); add \"/\" to also scan notes at the vault root.")
                            .font(.caption2).foregroundColor(.secondary)

                        Divider()

                        Text("Excluded folders")
                            .font(.caption).fontWeight(.medium)
                        TextField(".obsidian, .git, .trash", text: Binding(
                            get: { syncManager.config.excludedFolders.joined(separator: ", ") },
                            set: { syncManager.config.excludedFolders = $0.split(separator: ",").map { String($0.trimmingCharacters(in: .whitespaces)) } }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                    }
                    .padding(4)
                }

                // Tag → List mappings
                GroupBox("Tag → Reminders List Mappings") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Map Obsidian #tags to specific Reminders lists. Unmapped tags auto-capitalize (e.g. #work → Work).")
                            .font(.caption2).foregroundColor(.secondary)

                        ForEach(syncManager.config.listMappings.indices, id: \.self) { index in
                            HStack {
                                Text("#\(syncManager.config.listMappings[index].obsidianTag)")
                                    .font(.system(size: 12, design: .monospaced))
                                Image(systemName: "arrow.right")
                                    .font(.caption2).foregroundColor(.secondary)
                                Text(syncManager.config.listMappings[index].remindersList)
                                    .font(.system(size: 12))
                                Spacer()
                                Button(action: { syncManager.config.listMappings.remove(at: index) }) {
                                    Image(systemName: "minus.circle.fill").foregroundColor(.red)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: 4) {
                            TextField("#tag", text: $newMappingTag)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                            Image(systemName: "arrow.right")
                                .font(.caption2).foregroundColor(.secondary)
                            TextField("List Name", text: $newMappingList)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                            Button(action: {
                                let tag = newMappingTag.hasPrefix("#") ? String(newMappingTag.dropFirst()) : newMappingTag
                                guard !tag.isEmpty, !newMappingList.isEmpty else { return }
                                syncManager.config.listMappings.append(
                                    SyncConfiguration.ListMapping(obsidianTag: tag, remindersList: newMappingList)
                                )
                                newMappingTag = ""
                                newMappingList = ""
                            }) {
                                Image(systemName: "plus.circle.fill").foregroundColor(.green)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                }
            }
            .padding(.horizontal, 30)
        }
    }

    private var finishStep: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "sparkles")
                .font(.system(size: 48))
                .foregroundColor(.accentColor)

            Text("You're All Set!")
                .font(.title2)
                .fontWeight(.semibold)

            VStack(alignment: .leading, spacing: 8) {
                Label(syncManager.config.vaultPath.isEmpty ? "No vault selected" : "Vault: \(URL(fileURLWithPath: syncManager.config.vaultPath).lastPathComponent)",
                      systemImage: syncManager.config.vaultPath.isEmpty ? "xmark.circle" : "checkmark.circle.fill")
                    .foregroundColor(syncManager.config.vaultPath.isEmpty ? .red : .green)
                    .font(.caption)

                Label(syncManager.hasDestinationAccess ? "\(syncManager.config.taskDestinationType.displayName) access granted" : "\(syncManager.config.taskDestinationType.displayName) access needed",
                      systemImage: syncManager.hasDestinationAccess ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundColor(syncManager.hasDestinationAccess ? .green : .red)
                    .font(.caption)

                Label("Auto-sync every \(syncManager.config.syncIntervalMinutes) minutes",
                      systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Label(syncManager.config.enableCompletionWriteback ? "Completion writeback enabled" : "Completion writeback disabled",
                      systemImage: syncManager.config.enableCompletionWriteback ? "checkmark.circle.fill" : "circle")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 60)

            Text("You can change these settings anytime from the menu bar icon.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Spacer()
        }
    }

    // MARK: - Helpers

    /// The Calendar Feed writes to a typed path with no sandbox bookmark, so App Store builds don't offer it.
    private static func isOfferedDestination(_ type: SyncConfiguration.TaskDestinationType) -> Bool {
        #if APPSTORE
        return type != .calendarFeed
        #else
        return true
        #endif
    }

    private var destinationDescription: String {
        switch syncManager.config.taskDestinationType {
        case .appleReminders: return "Syncs to Apple Reminders via EventKit"
        case .things3: return "Syncs to Things 3 via AppleScript + URL scheme"
        case .todoist: return "Syncs to Todoist via the REST API"
        case .tickTick: return "Syncs to TickTick via OAuth + REST API"
        case .asana: return "Syncs to Asana tasks via the REST API"
        case .linear: return "Syncs to Linear issues via the GraphQL API"
        case .calendarFeed: return "Generates a subscribable .ics calendar file"
        }
    }

    private var canAdvance: Bool {
        switch currentStep {
        case 2: return !syncManager.config.vaultPath.isEmpty
        case 3: return syncManager.hasDestinationAccess
        default: return true
        }
    }

    private func completeOnboarding() {
        // Mark onboarding as complete
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        syncManager.config.save()

        // Don't auto-sync on first launch — let the user review settings first.
        // A large vault could create hundreds of tasks in the destination unexpectedly.
        // The user can trigger sync manually or it will run on the next auto-sync interval.

        isPresented = false
    }
}
