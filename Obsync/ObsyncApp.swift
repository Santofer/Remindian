import SwiftUI
import EventKit
import ServiceManagement

@main
struct RemindianApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var syncManager = SyncManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(syncManager)
                .onOpenURL { url in
                    OAuthCallbackHandler.shared.handle(url: url)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)

        Settings {
            SettingsView()
                .environmentObject(syncManager)
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(syncManager)
                .onOpenURL { url in
                    OAuthCallbackHandler.shared.handle(url: url)
                }
        } label: {
            let count = syncManager.config.showMenuBarTaskCount ? syncManager.agenda.count : 0
            Image(nsImage: RemindianApp.menuBarImage(count: count, syncing: syncManager.isSyncing, spin: syncManager.syncSpinAngle))
        }
        // Render the menu as a real SwiftUI panel. The default `.menu` style
        // is a native NSMenu that flattens multi-element rows (the Today list,
        // quick-add field, etc.) into separate stacked items — `.window` lays
        // them out exactly as designed (one row = one line).
        .menuBarExtraStyle(.window)
    }

    /// Remindian's mark for small sizes: the crystal of the app icon with the
    /// check cut out of it, as a template image the system tints.
    ///
    /// Drawn in code from the icon's own geometry (the 1024-point canvas of
    /// `Remindian Icon/gem-6-silhouette.svg`), so it stays sharp at any scale and
    /// cannot drift from the icon.
    static func crystalGlyph(height: CGFloat, syncAngle: CGFloat? = nil) -> NSImage {
        // (x, y, corner radius), y pointing down as in the SVG.
        let corners: [(CGFloat, CGFloat, CGFloat)] = [
            (476, 140, 58), (772, 338, 64), (806, 648, 70), (566, 890, 66), (262, 764, 70), (224, 410, 60),
        ]
        let minX: CGFloat = 224, maxX: CGFloat = 806, minY: CGFloat = 140, maxY: CGFloat = 890
        let scale = height / (maxY - minY)
        let size = NSSize(width: ceil((maxX - minX) * scale), height: height)
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: (x - minX) * scale, y: (maxY - y) * scale) }

        let image = NSImage(size: size, flipped: false) { _ in
            let crystal = NSBezierPath()
            let count = corners.count
            crystal.move(to: point((corners[count - 1].0 + corners[0].0) / 2, (corners[count - 1].1 + corners[0].1) / 2))
            for i in 0..<count {
                let next = corners[(i + 1) % count]
                crystal.appendArc(from: point(corners[i].0, corners[i].1),
                                  to: point((corners[i].0 + next.0) / 2, (corners[i].1 + next.1) / 2),
                                  radius: corners[i].2 * scale)
            }
            crystal.close()
            NSColor.black.setFill()
            crystal.fill()

            // The inner sign is removed from the crystal, not drawn on it: a
            // template image has one colour, so the only way to show it is as a gap.
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSColor.black.setStroke()
            NSColor.black.setFill()
            if let angle = syncAngle {
                // Two clockwise arrows around the crystal's centre, turned by `angle`.
                let centre = point(514, 532), radius = 150 * scale, width = 66 * scale
                for half in 0..<2 {
                    let start = angle + CGFloat(half) * 180
                    let arc = NSBezierPath()
                    arc.appendArc(withCenter: centre, radius: radius, startAngle: start, endAngle: start - 118, clockwise: true)
                    arc.lineWidth = width
                    arc.lineCapStyle = .round
                    arc.stroke()
                    let end = (start - 118) * .pi / 180
                    let head = NSBezierPath()
                    head.move(to: NSPoint(x: centre.x + radius * cos(end - 0.42), y: centre.y + radius * sin(end - 0.42)))
                    head.line(to: NSPoint(x: centre.x + (radius + width * 1.05) * cos(end), y: centre.y + (radius + width * 1.05) * sin(end)))
                    head.line(to: NSPoint(x: centre.x + (radius - width * 1.05) * cos(end), y: centre.y + (radius - width * 1.05) * sin(end)))
                    head.close()
                    head.fill()
                }
            } else {
                let check = NSBezierPath()
                check.move(to: point(372, 548))
                check.line(to: point(470, 646))
                check.line(to: point(662, 454))
                check.lineWidth = 104 * scale
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                check.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Compose the menu-bar status icon, optionally with a due/overdue count
    /// drawn beside it. Returns a template image so the menu bar tints it for
    /// light/dark automatically. (menu-bar badge)
    static func menuBarImage(count: Int, syncing: Bool, spin: CGFloat = 0) -> NSImage {
        // One mark for every state: the crystal. At rest the check is cut out of
        // it; while a sync runs, two arrows turn inside it instead.
        let symbol = crystalGlyph(height: 16, syncAngle: syncing ? spin : nil)
        symbol.accessibilityDescription = syncing ? "Remindian, syncing" : "Remindian"

        guard count > 0, !syncing else {
            symbol.isTemplate = true
            return symbol
        }

        let text = "\(count)" as NSString
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let textSize = text.size(withAttributes: attrs)
        let gap: CGFloat = 2
        let h = max(symbol.size.height, textSize.height)
        let w = symbol.size.width + gap + textSize.width

        let img = NSImage(size: NSSize(width: w, height: h))
        img.lockFocus()
        symbol.draw(in: NSRect(x: 0, y: (h - symbol.size.height) / 2,
                               width: symbol.size.width, height: symbol.size.height))
        text.draw(at: NSPoint(x: symbol.size.width + gap, y: (h - textSize.height) / 2),
                  withAttributes: attrs)
        img.unlockFocus()
        img.isTemplate = true   // alpha mask → menu bar tints it light/dark
        return img
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard NSClassFromString("XCTestCase") == nil else { return }
        // Crash-loop breaker: record this launch attempt before ANY automatic
        // work is scheduled. If the previous launch crashed during startup, this
        // latches Safe Mode on so the launch sync / watcher / scan are skipped and
        // the app can open. Runs in willFinishLaunching so `SafeMode.isActive` is
        // correct by the time `SyncManager` first reads it. (#80)
        SafeMode.registerLaunchAttempt()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Skip all app initialization when running under a test host.
        // Tests should not trigger permission prompts, syncs, or side effects.
        guard NSClassFromString("XCTestCase") == nil else { return }

        // Mirror Safe Mode onto the (now-created) SyncManager so the menu reflects
        // it, independent of when the singleton was first instantiated. (#80)
        SyncManager.shared.isInSafeMode = SafeMode.isActive
        if SafeMode.isActive {
            debugLog("[AppDelegate] Launched in Safe Mode after a previous startup crash — automatic sync suppressed")
        }
        // The app reached the run loop and is wiring up subsystems; if it survives
        // the next several seconds it didn't crash during startup. Clear the
        // pending flag as a backstop (clean termination clears it too). 12s gives
        // comfortable margin over the ~5s window the reported crash struck in.
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            SafeMode.markHealthy()
        }

        // Each step is isolated so one failure doesn't crash the whole app.
        // Subsystem failures are logged but non-fatal.

        safeInit("Dock icon visibility") { updateDockIconVisibility() }
        safeInit("App icon") { SyncManager.shared.updateAppIcon() }
        safeInit("Notification permission") { NotificationService.shared.requestPermission() }
        safeInit("Vault bookmark") { _ = SyncManager.shared.resolveVaultBookmark() }
        safeInit("MTN bookmark") { _ = TaskNotesSource.resolveMtnBookmark() }
        safeInit("Global hotkey") { SyncManager.shared.updateHotKey() }
        safeInit("File watcher") { SyncManager.shared.updateFileWatcher() }
        #if !APPSTORE
        safeInit("Auto-updater") { _ = UpdaterService.shared }
        #endif

        // Request destination access on launch + auto-sync if configured.
        // performLaunchSyncIfReady combines both so runtime config changes
        // (which call requestDestinationAccess() directly) don't trigger
        // a sync as a side effect. See #62.5.
        Task {
            await SyncManager.shared.performLaunchSyncIfReady()
            // Populate the Today agenda so the menu-bar count badge shows on
            // launch even if sync-on-launch is off. Non-force: the 10s throttle
            // dedups it when the launch sync already refreshed. (menu-bar badge)
            await SyncManager.shared.refreshAgenda()
        }

        // Reopen the floating pinned-tasks window if it was open at last quit —
        // but not in Safe Mode (its .task triggers an agenda scan, and we're
        // minimizing startup surface after a crash). (#80)
        safeInit("Pinned tasks window") {
            DispatchQueue.main.async {
                guard !SafeMode.isActive else { return }
                PinnedTasksWindowController.shared.restoreIfPreviouslyOpen()
            }
        }

        // Keep the main SwiftUI window alive when closed (hide instead of release)
        // so we can reshow it from the menu bar without losing the Liquid Glass layout.
        // Tag it with an identifier so openMainWindow() can find it reliably
        // regardless of window level or visibility state.
        safeInit("Window lifecycle") {
            DispatchQueue.main.async {
                for window in NSApp.windows where window.level == .normal {
                    window.isReleasedWhenClosed = false
                    if window.identifier == nil {
                        window.identifier = NSUserInterfaceItemIdentifier("main-window")
                    }
                }
            }
        }

        // macOS 26+ (Tahoe): Configure main window for Liquid Glass.
        // Exclude the floating Pinned Tasks window — it manages its own titlebar
        // (a *visible*, centered title + a right toolbar accessory); the blanket
        // titleVisibility=.hidden here would otherwise wipe its title. (pinned window toolbar)
        if #available(macOS 26, *) {
            safeInit("Liquid Glass window") {
                DispatchQueue.main.async {
                    for window in NSApp.windows where window.identifier?.rawValue != "pinned-tasks-window" {
                        window.titlebarAppearsTransparent = true
                        window.titleVisibility = .hidden
                        window.styleMask.insert(.fullSizeContentView)
                    }
                }
            }
        }
    }

    /// Run an initialization step safely. If the block crashes the process, at least the
    /// debug log will show which step was attempted last.
    private func safeInit(_ label: String, _ block: () -> Void) {
        debugLog("[AppDelegate] Starting: \(label)")
        block()
        debugLog("[AppDelegate] Completed: \(label)")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false // Keep running in menu bar
    }

    func applicationWillTerminate(_ notification: Notification) {
        // A clean quit (Cmd-Q, menu Quit, auto-updater relaunch) is not a crash —
        // clear the pending flag so the next launch isn't mistaken for a crash
        // recovery. Only an actual crash/kill leaves the flag set. (#80)
        SafeMode.markHealthy()
    }

    func updateDockIconVisibility() {
        let config = SyncConfiguration.load()
        if config.hideDockIcon {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
        }
    }
}
