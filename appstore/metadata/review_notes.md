# App Review notes — Remindian

## What the app does
Remindian is a menu-bar app that keeps task lines written in Markdown files (for example `- [ ] Call the plumber 📅 2026-12-15 #home`) in step with Apple Reminders, in both directions. Completions, due dates, priorities and tags travel back to the matching line of the Markdown file. Optional destinations (Todoist, TickTick, Asana, Linear, Things 3, an .ics calendar feed) exist for users who already have those services. No demo account is needed: the default destination is Apple Reminders, on the reviewer's own Mac.

## How to test without Obsidian
Remindian only needs a folder of Markdown files.

1. Create a folder, e.g. `~/Desktop/TestVault`, and put one file in it named `Week.md` with these 6 lines:

```
# This week
- [ ] Prepare the board deck 📅 2026-12-10 #work
- [ ] Call the accountant 📅 2026-12-09 #work
- [ ] Renew passport #home
- [x] Pay invoice ✅ 2026-12-04 #work
- [ ] Water the plants 🔁 every week 📅 2026-12-11 #home
```

2. Launch Remindian (menu bar icon). In the setup assistant choose "Obsidian Tasks" as source, "Apple Reminders" as destination, select `TestVault` as the vault folder, and allow Reminders access.
3. Choose Sync Now from the menu bar. The tasks appear in Apple Reminders (lists "work" and "home" or the default list, depending on the mapping).
4. Tick "Call the accountant" in Reminders and sync again: the line in `Week.md` becomes `- [x] ... ✅ <date>`. With "Write new Reminders to Obsidian" enabled and an inbox file set, a reminder added in Reminders is written as a new line in that file.
5. Settings → Advanced → Dry run previews changes without touching anything; the menu bar offers "Undo last sync".

## Why each permission is requested (see `Obsync/Remindian.entitlements`)
- **App Sandbox** (`com.apple.security.app-sandbox`): the app is fully sandboxed.
- **Reminders** (`com.apple.security.personal-information.calendars`, `NSRemindersUsageDescription`): the core function is to create, update and read reminders through EventKit.
- **User-selected folder, read/write** (`files.user-selected.read-write`) with **app-scope security-scoped bookmark** (`files.bookmarks.app-scope`): the user picks their notes folder in an open panel; the bookmark lets the app read and edit task lines in it again on later launches and during background syncs. No other folders are accessed (the optional calendar-feed destination writes one .ics file to a location the user picks).
- **Outgoing network** (`network.client`): only for the optional integrations the user enables (Todoist, TickTick, Asana, Linear), and for the optional TaskNotes HTTP mode, which talks to a URL the user enters (normally localhost). With Apple Reminders as destination, and no optional integration, the app makes no network connection to anything.
- **Incoming loopback** (`network.server`): while the user signs in to TickTick, the app listens on `127.0.0.1:23847` only, to receive the OAuth redirect from the system browser. It is opened when sign-in starts and closed when it ends. It never listens on other interfaces and does not run otherwise.
- **Apple Events to Things 3** (`automation.apple-events` plus a temporary exception limited to `com.culturedcode.ThingsMac`): used only when the user selects Things 3 as destination; macOS shows its standard consent prompt before anything is sent. Nothing is sent to any other app.

## Other notes
- No account, no sign-in to any service of ours, no analytics, no ads. Optional tip-jar in-app purchases (three consumables) are in the About window (menu bar icon, then "About Remindian" or "Leave a Tip…"); they unlock nothing and no feature depends on them.
- Interface languages: English, French, Simplified Chinese.
