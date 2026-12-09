# Changelog

All notable changes to Remindian (formerly Obsync) are documented here.

---

## v5.37.1 (December 2026)

Signed and notarized.

### Changed

- **Remindian is now signed with a Developer ID and notarized by Apple.** It opens with a normal double-click: no more right-click → Open, no more "Open Anyway" in System Settings. Nothing else changes in this version.
- Because the signature changed, macOS may ask once more for access to Reminders (or to control Things 3) after this update. If the app can no longer read your vault, pick the folder again in Settings.

---

## v5.37.0 (December 2026)

The crystal now shows you a sync is running.

### New

- **An animated menu bar mark while syncing.** The menu bar used to switch to a generic system symbol during a sync. It now keeps Remindian's crystal, with two arrows turning inside it in place of the check. The animation runs only while a sync is in progress, and stays still if you have asked macOS to reduce motion.

---

## v5.36.0 (December 2026)

A new icon, and a menu bar that speaks your language.

### New

- **A new app icon.** A violet glass crystal with a check, built with Apple's Icon Composer: on macOS 26 and later the system renders it itself, with Liquid Glass and its own light, dark and tinted variants. Earlier systems get matching images.
- **Remindian's own mark in the menu bar.** The crystal replaces the generic system symbol. It is still followed by your due count, and still turns into the sync arrows while a sync is running.

### Bug fixes

- **The menu bar menu is translated.** Its rows were never looked up in the translations, so they stayed in English in the French and Simplified Chinese interface added in 5.35.0. 21 strings added in both languages.
- **The Dock icon is no longer replaced by a flat image in dark mode** on macOS 26 and later, where that would have thrown away the system's own rendering.

---

## v5.35.0 (December 2026)

Remindian speaks Simplified Chinese and French, renames keep their reminder, and large vaults sync much faster.

### New

- **Simplified Chinese and French (#119).** The interface is now translated into 简体中文 and français. Remindian follows your Mac's language; to choose one for this app only, use **System Settings → General → Language & Region → Applications**. Status messages and error texts are still in English for now. Corrections are welcome — the strings live in one file, `Obsync/Localizable.xcstrings`. The stock Reminders list keeps appearing as "Reminders" in Remindian whatever the language, because that is the name your settings refer to.
- **TaskNotes: new notes follow the plugin's own settings (#118).** When TaskNotes identifies tasks by a property (for example `type: task`), notes created from Reminders get that property. With "Store title in filename" on, the note is named after the title — `Send offer to client.md`, not `send-offer-to-client.md` — and carries no separate title property. Both are read from the plugin's settings in your vault; nothing to configure.

### Bug fixes

- **Renaming a task keeps its reminder (#113, #116).** A task's identity included its title, so a rename looked like one task deleted and another created: the reminder went to Recently Deleted and a new one appeared, without the notes, sub-tasks or attachments you had added in Reminders. A rename is now recognised when nothing but the title changed, and the same reminder is retitled. A rename made together with another change (a new date, a new tag) is still treated as a new task. Contributed by **@TomBunting1243**.
- **Completed history is never linked to open work by title (#115).** Routines leave many completed lines and reminders with the same title. A new open task could be paired with one of them and then be ticked off on the next sync, or reopen an old reminder. Matching by title now requires the same completion state everywhere it happens. Contributed by **@TomBunting1243**.
- **The vault scan cache finally survives between syncs (#114).** It lived on an object that was rebuilt for every sync, so it was always empty and every sync re-read the whole vault. On a 10,500-file vault a scan drops from about 5 seconds to 1–2, and memory no longer climbs with each sync. Contributed by **@TomBunting1243**.
- **Things 3 in other languages: the Logbook is read again (#117).** Built-in lists were addressed by their English names; a Chinese Things has no "Logbook" (it is 日志簿), so that fetch failed on every sync. Built-in lists are now addressed by Things' own language-independent identifiers.

---

## v5.34.1 (November 2026)

A safer "Remove Duplicate Reminders".

### Changed

- **The duplicate cleanup only touches reminders Remindian manages.** It used to group *every* reminder in *every* list by title. With "Also match copies with different due dates" on, that made the completion history of your own repeating reminders — and anything in a shared list or created by another app — "duplicates" to be deleted. A group is now considered only when at least one of its members is tied to a vault task or carries an Obsidian link.
- **A reminder tied to a vault task is never deleted by the cleanup.** Removing one only made the next sync re-create it.
- **The full plan is written to the debug log** before anything is removed — every title, its list, how many copies, how many would go. The confirmation dialog can show six titles; a pile-up left by the recurring-task bug fixed in 5.33.0 runs to thousands.
- Removal is committed in batches of 500.

---

## v5.34.0 (November 2026)

Four fixes and one new option, all contributed by **@TomBunting1243**.

### Bug fixes

- **Inbox lines no longer repeat the global filter or the 🔁 emoji (#107).** With `📅` as the global filter, a dated reminder created in Reminders was written as `Title 📅 🛫 … 📅 2026-11-10`; the stray `📅` then became part of the title and the reminder was renamed "Title 📅". Recurring reminders were written as `🔁 🔁 every week`, which never matched what Reminders reported and re-pushed the task on every sync. Lines already written this way are left as they are.
- **A title or tag change in the vault now reaches the reminder (#108).** Either one changes the task's sync ID; the mapping was re-linked but the new state was recorded as already pushed. This is also why turning on "Remove the filter text from synced titles" never renamed existing reminders.
- **Lists with spaces in their name round-trip (#109).** A reminder created in "Mental Health" came back as `#Mental Health` — parsed as the tag `#Mental` plus the word "Health" in the title, so it was renamed and moved to a new "Mental" list. It is now written with the list's mapped tag, or the name without spaces (`#MentalHealth`), and such a tag routes back to a list named in your mappings. A spaced list that appears in no mapping still needs one to route back.
- **A Markdown link's heading anchor is no longer read as a tag (#110).** `[Change day](Weeklies/2026-W40#workout-goal)` produced the tag `#workout-goal` and a list of that name. **Heads-up:** the link now stays intact in the title, so the titles of such tasks change; their reminders are replaced rather than renamed on the first sync.

### New

- **Ignore excluded lists completely (#112).** Excluding a list only stopped *new* reminders in it from syncing; ones synced earlier kept being updated and re-routed — which fails forever on a shared list. **Settings → Advanced → "Ignore excluded lists completely"** leaves them untouched. Off by default.

---

## v5.33.0 (November 2026)

Nine reports closed: a sync that could wedge itself, notes that vanished from Reminders, Things 3 projects, and three new routing options.

### New

- **Route a whole note by its tag (#96).** **Settings → Mappings → "Notes with these tags → List"** sends every task of a note carrying a tag — in its frontmatter `tags:` or its body text — to a list, whatever folder the note lives in. A tag on a single task line stays that task's tag; it does not re-route its neighbours. A mapped tag on the task itself, a heading mapping or a file mapping still wins; folder mappings come after. Works with Obsidian Tasks and Generic Markdown.
- **Unmapped tags can stay "just tags" (#103).** A task tagged `#errands` with no mapping has always gone to a list called "Errands", created on the spot. Turn off **Settings → Mappings → "Tags without a mapping get their own list"** and such tasks go to your default list instead. On by default, so nothing moves unless you change it.
- **TaskNotes HTTP API token (#101).** TaskNotes 4.13 made authentication mandatory on its HTTP API, so every sync failed with a raw `HTTP 401`. There is now a token field in **Settings → TaskNotes** (HTTP API mode), sent as a Bearer header — and a 401 tells you where to paste the token instead of printing JSON.
- **The `Tags:` line in reminder notes is optional (#104).** Apple gives apps no access to Reminders' native tags — EventKit has no tag API at all — so the notes are the only place Remindian can show them. If you'd rather not have the line, turn off **Settings → Advanced → "Write tags into the reminder's notes"**. "Sync tag changes back" reads tags from that line, so it pauses while the line is off.

### Bug fixes

- **Completed recurring tasks no longer multiply your reminders.** The big one. A completed line that still carries its recurrence rule (`🔁 every month`, or the rule written in plain text) was pushed to Reminders *with* the rule — and Apple never keeps a recurring reminder completed: it rolls it forward to the next occurrence and leaves a completed copy behind. So each such line produced a new live reminder plus a copy, and because the reminder never ended up "done", the same thing happened again **on every sync**. With auto-sync on that is hundreds of hidden completed reminders a day; one vault had reached **16,000**. Three changes close it: a completed task no longer writes a recurrence rule; a completed line is never paired with the live occurrence of a recurring reminder (and an existing such pairing is untied instead of "fixed"); and when tasks are re-matched to existing reminders by title, a completed line goes to a completed reminder, an open task to an open one. Completing the *current* occurrence in your vault still advances the reminder — once.
- **Notes you type into a reminder are no longer erased (#105).** Any task with a tag had its whole notes field rewritten on every push, deleting whatever you had added in Reminders. Only the lines Remindian generates (`Tags:`, `Client:`, the Obsidian link, a folded sub-task checklist) are rewritten now; everything else is yours and is kept — including for untagged tasks, whose notes used to be cleared on any update. Two setups keep the previous behaviour: sources that supply their own note body (TaskNotes), and **Sync tag changes back** being on — there the notes double as a tag channel, and kept prose such as “order #3” would be written into your vault as a tag. Contributed by **@TomBunting1243** (#106).
- **Deleting tasks in Obsidian no longer blocks the sync (#98).** A pre-flight check aborted the whole sync whenever the vault held fewer than half as many tasks as were already synced. Deleting several tasks from a small vault tripped it — and because it stopped before the leftovers could be cleaned up, it then blocked *every* later sync until you reset the sync state. It now only fires when the scan comes back completely empty (an unreadable vault). Real deletions are judged by the deletion limit introduced in 5.32, which counts what would actually be removed.
- **Things 3: tasks land in their project or area, without duplicates (#100, #102).** Things rejects `move … to project`, and the failure came *after* the to-do had been created — so it stayed in the Inbox, its ID was lost, and the next sync created it again. Projects and areas are now assigned by property, areas are handled at all, and a placement problem can no longer abort the creation. Copies left in your Things Inbox by earlier versions need deleting by hand once.
- **"Reminders changed" on every sync, forever (#99).** After a push the engine stored what it *expected* the reminder to look like. Reminders doesn't store everything it is given (a timed due date becomes all-day when "Include due time" is off), so the expectation never matched and the task was re-pushed on every sync — 16,500 times for one reporter. The engine now records what the destination actually holds.
- **Alarms follow the due date (#99).** Moving a task's due date left the old alarm behind, so the reminder fired on the old day. The alarm Remindian added, and any alarm on the old due day, now move with it; alarms you set for other days are left alone.
- **A vault reached through a symlink now syncs properly.** If the vault folder was a symbolic link it scanned as empty; if a folder above it was one, tasks were found but under broken paths — folder filters matched nothing, the inbox lost its protection, and completing a task in Reminders could not be written back. Affects Obsidian Tasks, Generic Markdown and TaskNotes (file mode). If your vault path contains no symlink, nothing changes.
- **The debug log has a ceiling (#99).** `debug.log` grew without bound — 327 MB in one report. It now rotates at 5 MB, keeping one previous file.

---

## v5.32.0 (September 2026)

Stops recurring duplicates at the source, and refuses to delete your reminders en masse.

### New

- **A sync will no longer delete more than 25 items at once.** Deleting is the only irreversible thing a sync does, and a large batch almost always means the *scan narrowed* — a moved vault, a new folder or tag filter, a typo'd folder name — rather than that you really deleted that many tasks. Above the limit the whole batch is refused and reported; **nothing is removed**. Adjustable (or disabled) in **Settings → Advanced**.
- **Clean up duplicate task lines in your vault.** **Settings → Advanced → "Remove Duplicate Task Lines in Vault…"** finds repeated tasks inside your notes — the debris an older sync loop could append to your inbox, one copy per recurrence — and keeps the first copy of each. Matching mirrors the reminder cleanup: same title and completion state count as duplicates even when their dates differ. Every file is backed up before editing.
- **Sync Health can now fix duplicates, not just report them.** When the health check finds duplicate reminders it offers a **Clean Up Duplicates** button directly.

### Bug fixes

- **Completed occurrences of recurring reminders no longer land in your inbox.** Apple Reminders gives every occurrence of a natively-recurring reminder a fresh identifier, so each month's completed copy looked like a brand-new reminder and got appended to the vault — one line per occurrence, indefinitely. A real vault accumulated **140 such lines and 67 duplicate reminders** this way. A completed occurrence of a recurring reminder is history, not new work, and is now skipped structurally rather than relying on a title match.

---

## v5.31.0 (September 2026)

Two new ways to choose what syncs.

### New

- **Heading-based list mappings (#94).** Tasks under a Markdown heading route to a list — organise everything in one note with `## Work` / `## Home` sections instead of separate files. Direct tags still take precedence. Configure it in **Settings → Mappings**. Contributed by **@ponychicken**.
- **Scan only notes with a given tag (#95).** **Settings → Mappings → "Only notes tagged"** limits the scan to notes carrying one of the listed tags — in the note's frontmatter `tags:` or written inline anywhere in it. A parent tag also selects its children (`project` matches `project/alpha`). Your inbox file is always scanned regardless, so tasks pulled in from your destination keep round-tripping. Off by default.

  > Like the folder whitelist, this narrows what syncs — tasks in notes that no longer match are treated as removed and their reminders are deleted. Use **Preview Changes** or **Check Sync Health** first if you have an established setup.

- The routing tester (Settings → Mappings) now takes a heading too, so it still reports the rule that actually wins.

---

## v5.30.0 (September 2026)

Clean up duplicate reminders left by recurring tasks, and three HTTP API fixes.

### New

- **Duplicate cleanup now finds recurring pile-ups.** Recurring tasks accumulate one reminder per occurrence, each with a *different* due date — so the old exact match (same title, due date and list) could never see them. **Settings → Advanced** gains **"Also match copies with different due dates"**: copies sharing a title and list count as duplicates, and the copy you still act on is kept (open beats completed, then the latest due date). The confirmation now lists the titles it will remove, with counts, before anything is deleted.
- **Sync Health flags duplicate accumulation.** The health check now reports duplicate reminders — escalating to critical past 20 — so a pile-up gets caught while it's small instead of after a year.

### Bug fixes

- **TaskNotes HTTP API: due times were dropped (#92, follow-up to #82).** API and CLI modes still parsed `due` with a date-only formatter, so a value like `2026-09-04T10:00` produced a reminder with **no due date at all** while date-only values worked — which made it look random. Both now use the same multi-format parser as Direct Files mode.
- **TaskNotes HTTP API: writeback never worked (#92).** Vault path and file path were joined by string concatenation. The API returns paths without a leading slash, so the result pointed at a file that doesn't exist — every task logged *"File was modified during sync operation"* on every sync, and completion/metadata writeback silently did nothing. Paths are now joined properly.
- **TaskNotes HTTP API: only the first 50 tasks synced (#92).** The task list was fetched without `limit`/`offset`, and the plugin defaults to 50. Vaults with more than 50 task notes had an arbitrary subset silently never reach Apple Reminders. The API is now paged until exhausted.

Thanks to **@m-secc** for a precise, line-referenced report on all three.

---

## v5.29.0 (August 2026)

A pre-flight check for your sync setup.

### New

- **Sync Health — "is this configured the way I think it is?"** New **Check Sync Health…** in the menu bar. It scans your vault, simulates a sync, and reports anything that would make the next sync do something you didn't expect — **without changing a thing**. It catches the failure mode that's hardest to notice, where the sync works exactly as configured but the configuration doesn't mean what you assumed:
  - a folder in **Only scan** that doesn't exist (a typo — so nothing syncs),
  - a **global filter that matches no tasks** (silently syncing nothing),
  - **reminders about to be deleted**, with a sample list — escalating to critical when there are many, which is the signature of a scan that just narrowed,
  - a vault folder that's moved or unmounted, missing destination access, unresolved conflicts, errors from the last sync,
  - plus context: dry-run mode is on, no list mappings configured, or your inbox sitting outside the scanned folders (safe by design — Remindian always includes it — but worth knowing).

  Each finding says what's wrong, why it matters, and what to do about it.

---

## v5.28.0 (August 2026)

Subtask handling, and each sync profile now keeps its own schedule.

### New

- **Choose what happens to indented subtasks.** **Settings → Advanced → "Indented subtasks"** offers three modes:
  - *Sync as separate reminders* — the existing behaviour, and still the default.
  - *Don't sync subtasks* — only top-level tasks become reminders; indented ones stay in Obsidian.
  - *Show in the parent's notes* — subtasks are folded into the parent reminder as a checklist, with nesting preserved and completed items shown ticked.

  > **Why not real subtasks?** Apple Reminders and Things 3 provide **no API for them** — EventKit exposes no parent/child relationship at all, and Things 3 checklist items aren't reachable over AppleScript. Reminders shows subtasks in its own UI, but that's private to Apple. Rather than ship something that half-works, these are three honest compromises. Folding into notes is display-only: ticking an item there can't be read back.
- **Each profile keeps its own sync schedule.** "Enable automatic sync" and the interval used to be forced identical across every profile. They're now per profile, so a work pipeline can sync every 5 minutes while a personal one runs hourly. The timer ticks at the shortest enabled interval and syncs only the profiles that are actually due. Existing setups are unaffected — every profile already held the same value, so nothing changes until you edit one.

---

## v5.27.0 (August 2026)

See why a task lands where it does, and optionally limit how far ahead you sync.

### New

- **Routing tester — "which list would this go to?"** List routing is a four-level cascade (tag mapping → file mapping → folder mapping → tag name → default list), and until now there was no way to see *which* rule won when a task ended up somewhere unexpected. **Settings → Mappings** now has a tester: type a file path and/or tags and it shows the destination list **and the rule responsible** — e.g. *"Projects — folder mapping “Projects”"*, or *"Reminders — default list (the global filter tag is not used for routing)"*. It runs the exact same routing code as a real sync, so the explanation can't drift from the decision.
- **Due-date horizon — only sync what's coming up.** **Settings → Advanced → "Only sync tasks due within"** limits syncing to tasks due in the next 7/14/30/90/365 days. Useful for very large vaults. Tasks with **no due date are always synced** — this limits how far ahead you look, it isn't a filter on undated work — and overdue tasks always stay in scope. Tasks beyond the horizon are removed from the destination and return automatically as their due date approaches. Off by default.

---

## v5.26.0 (August 2026)

Global-filter fixes for Obsidian Tasks, and Things 3 no longer steals focus.

### Bug fixes

- **Things 3 no longer jumps in front during a sync (#87).** Each write to Things 3 is sent through its URL scheme, and macOS brings an app to the foreground when you hand it a URL — so a background sync would yank focus away mid-typing. Writes are now delivered without activating Things 3. It still launches if it isn't running; it just stays out of your way.
- **The global filter no longer decides which list a task lands in (#88).** With a tag filter such as `#task`, every synced task carries that tag — and Remindian was treating it as a routing tag. It would invent a "Task" list from it, override your folder/path mappings, and (if you had a synced-lists whitelist) silently skip tasks unless you added a `#task` list mapping. The filter now only controls *whether* a task syncs; routing comes from your mappings as intended. More specific sub-tags such as `#task/work` still route normally.
- **New tasks created in the destination keep the global filter (#89-adjacent).** When a global filter was set, a task created in Reminders and written back to your inbox didn't include the filter text — so the next scan judged it ineligible, concluded it had been deleted from Obsidian, and removed the reminder that created it. The task appeared to vanish. The filter is now written onto the new line so the round-trip holds.

### New

- **Option: keep the global filter out of synced titles (#89).** A non-tag filter such as `TODO` used to appear in every synced reminder title. Turn on **Settings → Global filter → "Remove the filter text from synced titles"** to strip it. Your Markdown is never modified, and existing reminders are *renamed* rather than deleted and recreated. Off by default. (Tag filters like `#task` were already excluded from titles.)

---

## v5.25.17 (July 2026)

Restores TickTick sign-in after a credential rotation.

### Bug fixes

- **TickTick reconnect/refresh could fail (rotated OAuth credential).** The app's TickTick integration credential was rotated after the previous one had been exposed, which invalidated the value shipped in earlier builds — so token refresh and new connections to TickTick would fail until the new credential was published. This release ships it. If your TickTick connection dropped, open Settings and click **Connect** once to re-link. (Combined with the verified sign-in flow from v5.25.16, this closes out the OAuth items from the security review.)

---

## v5.25.16 (July 2026)

Hardens the TickTick sign-in flow.

### Security

- **TickTick OAuth sign-in now verifies the callback (GHSA-3q2g-hmqg-qj5r, H3 + L1).** The sign-in flow didn't send an OAuth `state` value, and the local callback (both the loopback port and the `remindian://` link) accepted any authorization code it was handed, without checking it belonged to a sign-in *this* app had started, or even that the callback path was the expected one. That meant another local program or web page could complete the flow with its own code and quietly connect your Remindian to the wrong account. Each sign-in now carries a fresh cryptographically random `state`; a callback is accepted only when its `state` matches the flow in progress (single-use), the path is exact, and the value can't be replayed.

> If you use TickTick: nothing changes in normal use — just click **Connect** as before. If a reconnect ever reports "sign-in could not be verified," simply start it again from Settings.

---

## v5.25.15 (July 2026)

Your settings and logs are no longer readable by other accounts on the machine.

### Security

- **Credential and log files were world-readable (GHSA-3q2g-hmqg-qj5r, H2 — partial).** `config.json` and `profiles.json` hold API tokens and OAuth refresh tokens, and were written with only `.atomic` — so they landed at the default umask (`0644`), readable by *every* user account on the machine. The same applied to `debug.log`, `sync_log.json`, `sync_state.json` and the vault `backups/` folder. All of these are now written owner-only (`0600`, directories `0700`), permissions are re-applied on every atomic write, and **files created by earlier versions are corrected automatically on the next launch** — no action needed.

> **This is a hardening step, not a complete solution for credential storage.** It removes exposure to other accounts on the machine and to backup/sync tooling running as another user. Storing credentials in the macOS Keychain — the proper fix — needs a stable code-signing identity: Remindian is ad-hoc signed today, so its signature changes with every build and Keychain entries would prompt for authorisation or break on every auto-update. That work is blocked behind the same prerequisite as notarization (#38) and is tracked there.

---

## v5.25.14 (July 2026)

Homebrew installs work again, TaskNotes due times sync, and two security fixes.

### Bug fixes

- **Homebrew install/upgrade was broken since v5.24.0 (#84).** The cask asked for `Remindian-v<version>.dmg` while releases actually publish `Remindian-<version>.dmg`, so every `brew install`/`brew upgrade` failed with a 404. The cask now points at the real asset, and the release script **verifies the download URL resolves (and matches the built DMG) before publishing**, so this can't drift silently again. The legacy `santofer/remindian` tap — which was pinned at 5.5.0 and actively *downgraded* people — is now kept in sync with the canonical `santofer/tap`.
- **TaskNotes due dates with a time of day synced with no due date at all (#82).** A value like `due: 2026-07-20T14:30` was parsed with a date-only format, which returns nothing rather than falling back — so the task reached Reminders with its due date silently dropped. Dates with a time now parse correctly (with or without seconds, and with a timezone), and the time is **preserved when writing back** instead of being flattened to midnight. Turn on **Settings → Include due time** to carry the time through to Reminders. All-day tasks are still written as plain dates, so existing files don't churn.

### Security

Fixes from a third-party security review (GHSA-3q2g-hmqg-qj5r) — thanks to **@blightbow** for the detailed, high-quality report.

- **Command injection via task content in the Things 3 destination (High).** Values interpolated into AppleScript escaped `"` but not `\`, so a task whose title, notes, tag, or project name ended in a backslash could break out of the string literal and have the rest executed as AppleScript — reachable by anyone able to put a line of text in your vault. All interpolated values now go through a single escaper that escapes the backslash first.
- **OAuth authorization code written to the debug log (Medium).** The full callback URL — including the `code` — was logged in cleartext before the scheme check, into a file people routinely paste into bug reports. Callback URLs are now redacted and only logged after the scheme guard.

> Remaining items from that review are tracked privately in the advisory and are being worked through in order of severity.

---

## v5.25.13 (June 2026)

Folder filtering ("Only scan") now actually restricts the scan.

### Bug fixes

- **Folder whitelist no longer leaks the vault root (#81).** When you set **Only scan** to one or more folders, Remindian was *still* scanning every Markdown file at the top level of the vault on top of them. For a folderless vault (e.g. notes organised by Virtfolder, where everything lives at the root) this meant the whitelist did nothing — *"every sync synced everything."* Now a whitelist scans **only** the folders you list. Your configured **inbox file is always included** (so new tasks pulled in from Reminders still round-trip and don't get removed). If you *do* want top-level notes scanned too, add **`/`** to the "Only scan" list. The same fix applies to the generic Markdown source.

> If you previously relied on root notes being scanned while a whitelist was set, add `/` to "Only scan" to keep them. Tip: use **Preview Changes** before your next sync to see exactly what scoping to a folder will add or remove.

---

## v5.25.12 (June 2026)

Root-cause fix for the #80 launch crash.

### Bug fixes

- **Fixed the #80 crash at its source (TaskNotes field mapping).** The frontmatter field-name mapping built its lookup table as a dictionary *literal* of your custom field names. If two of those names were the same — most often because two unused fields were **left blank** (two empty names), but also if two were typed identically — Swift fatal-errors on the duplicate keys (`EXC_BREAKPOINT`). This ran on every launch sync, so it crashed the app on startup and kept crashing (the bug behind Safe Mode in v5.25.11). The lookup is now built defensively: blank field names are ignored and duplicates keep the first mapping instead of crashing. The table is also computed once per file instead of once per frontmatter line.

> If v5.25.11 dropped you into Safe Mode because of this, updating to v5.25.12 fixes the cause — click **Resume automatic sync** (or just relaunch) and normal syncing returns.

---

## v5.25.11 (June 2026)

Crash recovery: the app can no longer get stuck crashing on launch.

### Bug fixes

- **Safe Mode crash-loop breaker (#80).** If a sync crashes the app during startup, the *next* launch now opens in **Safe Mode** instead of crashing again: automatic sync (launch sync, interval timer, file watcher, and the launch-time agenda scan) is paused so the app always opens. A banner in the menu explains what happened and offers **Resume automatic sync** when you're ready. A clean quit is never mistaken for a crash, and Safe Mode persists across launches until you resume — so a repeating crash can never brick the app again.

> Note: this release makes the app *recoverable* from the #80 crash; the underlying trap is still being pinpointed from the full crash report. Safe Mode keeps the app open (and the auto-updater running) so the eventual fix can be installed without a manual reinstall.

---

## v5.25.10 (June 2026)

Pinned Tasks window: search works again + the lighter bottom frost is back.

### Bug fixes

- **The search field works now.** The borderless floating panel couldn't become the key window, so the search field never received keystrokes. The panel can now become key (without activating the app), so typing filters the list as expected.
- **Restored the lighter bottom-bar frost** (`.ultraThinMaterial`) you preferred, keeping a slightly taller fade zone so the filter labels stay readable.

---

## v5.25.9 (June 2026)

Pinned Tasks window: steadier scrolling + readable filter labels.

### Bug fixes

- **Section headers no longer jitter when scrolling.** The grouped views (Deadlines / Priorities / …) used sticky headers, which ghosted/offset slightly mid-scroll. Headers now scroll with the list (like the Emoji panel), so it's smooth.
- **The bottom filter bar's frost starts higher and is more opaque**, so rows are fully faded before they reach the **Tasks / Deadlines / Priorities / …** labels — keeping the labels readable.

---

## v5.25.8 (June 2026)

Pinned Tasks window: top matches the body + fades below the search.

### Pinned Tasks window

- **The top of the window is now the same colour as the rest** — the top bar uses the body's vibrancy material instead of a lighter frost, so there's no contrasting strip.
- **The area below the search bar now fades too** — rows dissolve into a gentle frost just under the search field, the same way they do at the bottom filter bar.

---

## v5.25.7 (June 2026)

Pinned Tasks window: the bottom filter bar's frost now fades in.

### Pinned Tasks window

- **The bottom filter bar (Tasks / Deadlines / …) now has a gradient frost** — fully transparent at its top edge fading to fully frosted by the icons — so rows dissolve smoothly into the bar as they scroll under it, exactly like the Emoji panel's category bar. (The previous version faded the list itself, which was wrong.) The top bar stays a plain native blur.

---

## v5.25.6 (June 2026)

Pinned Tasks window: the scroll fade is now gradual.

### Pinned Tasks window

- **Rows now dissolve smoothly as they scroll under the top and bottom bars** (a soft gradient fade at the edges), instead of cutting off abruptly — matching the Emoji panel.

---

## v5.25.5 (June 2026)

Pinned Tasks window: Emoji-panel polish.

### Pinned Tasks window

- **Native search field** — the same control as the macOS Emoji panel's search bar.
- **Frosted top & bottom bars** — the task list now scrolls *behind* the translucent top bar (close / refresh / search) and the bottom tab bar, with a blur, exactly like the Emoji panel.
- **No dividers** anywhere (incl. between the search bar and the list).
- **Tag headers drop the `#`** — the Tags view shows `family`, `Netspace`… instead of `#family`, `#Netspace`.

---

## v5.25.4 (June 2026)

Pinned Tasks window redesigned like the macOS Emoji panel.

### Pinned Tasks window

- **Completely new chrome, modelled on the Emoji panel.** No native titlebar, traffic lights, toolbar, or Tahoe glass — it's now a borderless, rounded floating card with fully custom controls: a small **close button** (top-left), a **refresh** icon (top-right), a **full-width search bar** below, the task list, and a **bottom tab bar** of view icons with labels — **Tasks / Deadlines / Priorities / Tags / Recurring** — to switch how the list is grouped. Tap a tab to switch; the active one is tinted.

---

## v5.25.3 (June 2026)

Pinned Tasks window: flat, native chrome — no more glass buttons.

### Pinned Tasks window

- **Dropped the glass toolbar buttons.** The titlebar chrome is now flat, native SwiftUI hosted in titlebar accessories: the view control is a **subtle hairline-outlined pill with no fill** (faint highlight on hover only), and refresh is a **plain icon** — no Liquid-Glass pills.
- **Search is back inside the dropdown.** Clicking the view control opens a popover with the search field on top and the view choices below (Tasks / Deadlines / Priorities / Tags / Recurring) — the layout you preferred.

---

## v5.25.2 (June 2026)

Pinned Tasks window: seamless toolbar, search back, and a "Tasks" view.

### Pinned Tasks window

- **The toolbar now blends with the window** — a transparent, full-height vibrancy background instead of a slightly darker bar.
- **Search is back** as a native toolbar search field, filtering by title or #tag live.
- **New default "Tasks" view** — a single, ungrouped list. The pull-down now offers **Tasks / Deadlines / Priorities / Tags / Recurring**; pick one to group (or stay on the flat "Tasks" list). The control shows the current view's name.

---

## v5.25.1 (June 2026)

Pinned Tasks window: everything on one line, no opaque titlebar.

### Pinned Tasks window

- **The close button, the "By Date ⌄" grouping control, and refresh now share one line** (a unified toolbar), like Things — no more separate opaque titlebar with only the close button above the controls. The grouping control is a **native pull-down** (subtle, no heavy Tahoe glass) whose menu holds the four filters (By Date / Priority / Tag / Recurring). The window body is just the task list. (Search moved out of the window for now while this lands cleanly — say the word and it comes back as a toolbar search field.)

---

## v5.25.0 (June 2026)

Three reported bugs fixed: Things 3 in non-English languages, TaskNotes tags, and international filenames.

### Bug fixes

- **Things 3 sync no longer fails in non-English languages (#77).** Remindian fetched tasks using the built-in list names "Today", "Inbox", etc., which Things *localizes* ("Hoy", "Entrada", …), so on a Spanish/French/… Things the sync errored with *Can't get list "Today"*. When none of the built-in lists can be read, Remindian now falls back to a **locale-independent** query (open to-dos by status) that doesn't depend on list names. English setups are unchanged.
- **International characters are kept in TaskNotes filenames (#79).** "Nu försöker vi med åäö" now creates `nu-försöker-vi-med-åäö.md` instead of the stripped/transliterated `nu-forsoker-vi-med-aao`. The slug preserves letters from any script (Swedish å/ä/ö, accents, CJK, Cyrillic…) and only removes characters that are unsafe in a filename. (The note's displayed title was always correct — this is just the on-disk filename.)

### New

- **Default tag for reminders synced into TaskNotes (#78).** Apple Reminders don't carry tags into the sync, so **Settings → TaskNotes → Default tag** lets you set a fixed tag (e.g. `task`) that's automatically added to every note Remindian creates from a reminder. Leave it empty for none.

### Pinned Tasks window

- **Removed the big empty band** at the top of the window. It came from a full-size-content titlebar that, on macOS Tahoe, reserved a tall strip above the content. The window now uses a compact standard titlebar with the grouping control + refresh as the first content row right below it — no wasted space.

---

## v5.24.8 (June 2026)

Hotfix: the Pinned Tasks grouping popup is clickable again.

### Bug fixes

- **Clicking "By Date ⌄" did nothing** (and it sat too high) in v5.24.7. Putting the control on the titlebar line meant the window's drag region kept swallowing its clicks. The grouping control + refresh now sit in a clean header just **below** the traffic lights — reliably clickable — keeping the subtle hairline-pill style and the seamless background. The filters + search popover opens as expected.

---

## v5.24.7 (June 2026)

Pinned Tasks window: clean, minimal titlebar (no heavy toolbar glass).

### Menu bar / windows

- **Dropped the native toolbar** (which forced macOS Tahoe's heavy "Liquid Glass" pill + band) in favour of a clean, minimal titlebar: the centered **"By Date ⌄"** control is now a **subtle hairline pill** that highlights on hover, with a plain refresh button on the right. Both sit on the titlebar line (aligned with the traffic lights) and are made clickable via a non-draggable backing, so the filters+search popover opens reliably. The window background is fully seamless again — no toolbar band.

---

## v5.24.6 (June 2026)

Pinned Tasks window: cleaner toolbar (no double-decoration).

### Bug fixes

- **The toolbar items looked doubly-decorated** on macOS Tahoe — the system draws a "Liquid Glass" pill behind each toolbar item, and the app was drawing its *own* pill on top. Removed the app's pills so each control shows a single, native button. The items are now sized to their content (so the pill hugs the text), the **open-task count moved into the grouping popover** (a small "N open" line), and the trailing item is just the refresh button.

---

## v5.24.5 (June 2026)

Pinned Tasks window: native toolbar — the title popup is clickable again.

### Bug fixes

- **Clicking the centered title did nothing** in v5.24.4 (the title sat in the window's drag region, which swallowed the click). The window now uses a real **NSToolbar** with a **centered item** (the macOS-native, Things-style approach): the grouping popup and the trailing refresh + count are proper toolbar items, so they receive clicks reliably **and** align perfectly with the traffic lights — no fragile in-content titlebar layout. The popover (search + grouping choices) opens as expected, and the window body is still just the task list.

---

## v5.24.4 (June 2026)

Pinned Tasks window: titlebar alignment + cleaner separation.

### Bug fixes

- **The centered title now lines up with the close button, count and refresh.** The title strip is sized to the *measured* titlebar height (via the safe-area inset) and pulled onto the titlebar line, so the "By Date" control sits on exactly the same row as the traffic lights (left) and the refresh + count (right) — instead of a bit lower.
- **Removed the divider line** between the title and the task list, for a cleaner, seamless look.

---

## v5.24.3 (June 2026)

Things-style centered title in the Pinned Tasks window.

### Menu bar / windows

- **The Pinned Tasks window now has a centered, clickable title** (like Things). It names the current grouping ("By Date" / "By Priority" / "By Tag" / "Recurring"), and **clicking it opens a popover** with the **search field + the four grouping choices**. The grouping picker and search are no longer always-on in the window — so the window body shows **only your tasks**, clean. A small filter glyph appears on the title when a search is active.

---

## v5.24.2 (June 2026)

Hotfix: the "Tasks" title is back in the Pinned Tasks window titlebar.

### Bug fixes

- **The Pinned Tasks window titlebar showed no title.** On macOS Tahoe, a launch-time "Liquid Glass" pass looped over *every* window and forced the title hidden — wiping the Pinned Tasks window's title (most visible when the window reopened on launch). That pass now skips the Pinned Tasks window, so its centered **"Tasks"** title renders again, at the close-button level, with refresh + count on the right — over the same seamless translucent background.

---

## v5.24.1 (June 2026)

Pinned Tasks window: a proper titlebar.

### Menu bar / windows

- **The Pinned Tasks window now uses a real titlebar.** "Tasks" is centered at the close-button level, and the **refresh button + open-task count** sit on the right of the same titlebar (a titlebar accessory) instead of a row below it. The in-window header is now just the grouping picker and the search field, so the list starts higher.

---

## v5.24.0 (June 2026)

Search in the Pinned Tasks window.

### New

- **Search/filter in the floating Pinned Tasks window.** A search field at the top filters your tasks live by **title or #tag** (case-insensitive) within whatever grouping you've picked. Clear it with the ✕ button; "No matches" shows when nothing fits.

### Notes

- The native macOS (WidgetKit) widget is **deferred**: a widget runs in its own sandbox and can only read the app's data through an **App Group**, which — like notarization — requires a paid Apple Developer membership to set up properly with signed builds. The floating **Pinned Tasks window** covers the always-visible use case without that dependency.

---

## v5.23.2 (June 2026)

A task count on the menu-bar icon, so you can glance without opening.

### New

- **Menu-bar icon count badge.** When you have tasks **due today or overdue**, the menu-bar icon shows the number next to it (and switches to a list glyph); when you're all clear it's the familiar checkmark, and during a sync it's the spinning arrows. Toggle it off in **Settings → Appearance & Shortcuts → "Show task count on menu bar icon."** The count refreshes after every sync and on launch, even while the menu is closed.

---

## v5.23.1 (June 2026)

Even leaner menu: the status badges now ride on the Sync Now row.

### Menu bar

- **Folded the whole status section into the Sync Now row.** The sync badge (Synced / Syncing / Conflicts / No access), the DRY-RUN marker, the "synced 16 sec ago" timing, and this sync's task-count chips now sit on the **right of the Sync Now row** — the separate status section at the bottom is gone, reclaiming a divider and two rows of height. The timing shows as a small subtitle under "Sync Now".

---

## v5.23.0 (June 2026)

A floating, always-on-top mini task manager.

### New

- **Pinned Tasks window.** From the menu → **Pinned Tasks Window**, open a floating panel that stays **above other windows and on every Space** (and over fullscreen apps) — a minimalist, native mini task manager for all your open tasks, not just today's. It:
  - **Groups** by **Date** (Overdue / Today / This week / Later / No date), **Priority** (High / Medium / Low), **Tag**, or **Recurring** — switch with the segmented control; your choice is remembered.
  - Shows one clean line per task with a priority dot, a circular check that fills on hover (check off inline), a 🔁 marker for recurring tasks, and a tinted due capsule.
  - Collapsible sections, vibrancy background, light/dark aware, remembers its position and size, and **reopens on launch** if it was open when you quit.
  - Doesn't steal focus when it appears (non-activating panel), so it sits quietly on top while you work.

---

## v5.22.1 (June 2026)

A leaner menu: actions first, status consolidated at the bottom.

### Menu bar

- **Removed the "Remindian" title bar** at the top — the menu now opens straight on **Sync Now**.
- **Moved the sync status badge** (Synced / Syncing / Conflicts / No access) out of the old title bar and into a single status hub at the bottom, next to the **"synced 11 min ago"** timing and this sync's task-count chips. The standalone "Last sync …" line in the actions list is gone — it lives in the status hub now. The DRY-RUN marker moved there too.
- **"Quit Remindian" → "Quit."**

---

## v5.22.0 (June 2026)

Quick-add now understands recurrence — in English and French.

### New

- **Recurring tasks from the menu's quick-add.** Type a repeat phrase and the task is created as a proper recurring Obsidian Tasks task (`🔁 every …`) that becomes a **repeating Apple Reminder** on the next sync. Understands both languages:
  - English: `every day` / `every 2 weeks` / `every month` / `every 3 months` / `every year`, and the adverbs `daily` / `weekly` / `monthly` / `yearly` / `annually`.
  - French: `tous les jours` / `toutes les 2 semaines` / `tous les mois` / `chaque semaine` / `tous les ans`, and `quotidien` / `hebdomadaire` / `mensuel` / `annuel`.
  - Combines with everything else: `Payer le loyer vendredi tous les mois #maison !!!` → title "Payer le loyer", due Friday, repeats monthly, tag #maison, high priority.

  Scope note: day/week/month/year intervals are supported end-to-end (they round-trip to a real repeating reminder). Day-of-week rules like "every monday" are not yet parsed from quick-add — a phrase like that is treated as a one-off due date for now. Times of day aren't captured, since the Obsidian Tasks format is day-granularity.

---

## v5.21.2 (June 2026)

A refreshed menu, and the last class of "file changed" completion errors gone.

### Bug fixes

- **"File has changed since last scan. Expected line content doesn't match…" when completing a task.** This was a *second*, distinct cause from the one fixed in v5.21.1. The menu's Today list stores each task's line *number* and text from the last scan. When a sync rewrites lines a moment later (e.g. completing a recurring task inserts its next occurrence and shifts everything below it), that stored line number now points at a *different* task — so checking the task off compared the wrong line and refused with an error. Completion (and all writeback) now **relocate the task by its content** rather than trusting a line index: it finds the task by a stable identity (title + metadata, ignoring checkbox state and the `✅ date`), and:
  - if the task was already completed by the sync, it's a silent success — no error;
  - it **never** edits a different task that happens to sit at the stale line, which is now covered by a dedicated safety test;
  - the same robustness applies to the Generic Markdown source, and the Today list re-scans after each completion so finished tasks drop off immediately.

### Menu bar

- **The menu-bar panel got a proper redesign.** A compact header with a tinted status pill (Synced / Syncing / Conflicts / No access) instead of a bare colored dot; Today rows now show a small priority dot, a circular check that fills on hover, and a tinted due capsule ("Today", "2d late", "Jun 18"); a rounded quick-add field that highlights on focus; last-sync results as compact colored chips; and a subtle rounded hover highlight on every row. Each task is still exactly one line, the panel still auto-sizes (no scroll-collapse), and everything respects light/dark mode.

---

## v5.21.1 (June 2026)

Hotfix: completing a task from the menu no longer fails with a false "file modified" error.

### Bug fixes

- **"File was modified during sync operation. Skipping write for safety." when completing tasks.** Each sync compares every file's modification time against a single sync-start timestamp to refuse writing into a file something else changed mid-sync. But the engine's *own* writebacks (marking a task done, updating its metadata) bump that file's modification time — so a second task living in the same file (or in a file iCloud re-touched mid-sync) tripped the guard and was skipped, surfacing as several "file modified" errors when you completed something from the menu. The engine now remembers the files it wrote itself this cycle and no longer treats its own writes as outside interference. The real protection (line-level content verification before any edit) is unchanged.

---

## v5.21.0 (June 2026)

Cleanup tools + a menu fix, after diagnosing duplicate build-up from older buggy versions.

### New

- **Remove Duplicate Reminders.** Settings → Advanced → Troubleshooting (Apple Reminders only) now has a **Remove Duplicate Reminders…** action. It finds reminders that are exact duplicates — same title, due date, and list — left over from older versions that created the same reminder repeatedly, and removes all but one of each. The copy carrying the `obsidian://` link (your synced canonical one) is always kept, and it shows a count + confirmation before deleting. Obsidian stays your source of truth, so anything still in your vault is re-created on the next sync.

### Bug fixes

- **The menu "Today" list no longer shows duplicates.** It now de-duplicates by title + due day, so a task that exists in more than one vault file (e.g. your inbox *and* its project note) appears once instead of several times.

---

## v5.20.4 (June 2026)

Critical hotfix for v5.20.3.

### Bug fixes

- **The menu bar opened to an empty panel in v5.20.3.** The height-capping `ScrollView` added in v5.20.3 collapses to zero height in a window-style menu (a `ScrollView` is greedy vertically and has no fixed height to fill), so the whole menu showed nothing. Reverted to an auto-sizing panel — the Today list is already capped at 6 rows, so there's no overflow risk. The menu renders correctly again, with each task on one line.
- Widened the menu panel slightly so longer task titles aren't truncated as aggressively.

**If you installed v5.20.3 and the menu is blank, upgrade to this version.**

---

## v5.20.3 (June 2026)

Menu-bar overhaul + a sweep of fixes from a full multi-dimension audit of the app.

### Menu bar

- **The menu now renders as a proper panel** (`.window` style). Previously the menu-bar dropdown used the native menu style, which split each Today-list task into separate stacked lines (checkbox, then title, then "overdue") — a mess. Now **each task is one clean line**, and the quick-add field works as intended. The panel is height-capped and scrolls instead of overflowing the screen on long lists.

### Bug fixes (from the audit)

- **Another UI freeze fixed.** Completing a task from the Today list ran a full file backup + read + write **on the main thread**, freezing the menu on large notes — the same class of bug as the earlier Today-list scan. Both completing a task and quick-adding now do their file work off the main thread.
- **Undo could corrupt a note with a duplicate name.** Two vault files sharing a basename (e.g. a per-folder `Inbox.md`) could collide in the backup store, so "Undo last sync" might overwrite one with the other's content. Backups are now disambiguated by full path (with a regression test).
- **Fixed a data race** on the backup manifest (written from the sync engine off-main and from quick-add on-main) — now lock-guarded.
- **Shortcuts/automation no longer pop a modal file picker.** Quick-add and Sync from a Shortcut, the auto-sync timer, the file watcher, and the global hotkey now run non-interactively instead of stealing focus with a vault-picker dialog.
- **Single-task actions sync only the active profile** (quick-add, completing a Today item) instead of sweeping every enabled profile and rebuilding everything — much faster.
- **TickTick tokens now persist to `profiles.json`** (they were written only to the legacy config file and could be lost on reload).

The audit surfaced 22 verified issues; the highest-impact ones are fixed here, the rest (minor performance edges) are tracked for follow-up.

---

## v5.20.2 (June 2026)

Critical hotfix.

### Bug fixes

- **App froze / beachballed when opening the menu (regression from v5.19.0).** The new menu-bar "Today" list scanned the entire vault on the **main thread** every time the menu appeared, which locked up the whole app on real vaults. The scan now runs on a **background task** (the UI never blocks), and the refresh is re-entrancy-guarded and throttled so the menu can open freely. If you upgraded to v5.19–v5.20.1 and the app became unresponsive, this fixes it.

---

## v5.20.1 (June 2026)

Correctness fix for Reminders → Obsidian writeback (#75, PR #74).

### Bug fixes

- **Due-date changes made in Apple Reminders are no longer silently lost.** With "Sync due date changes back" enabled, if the task's `.md` file's modification time bumped between the start of a sync and the writeback check (Obsidian indexing, Spotlight, a file-watcher tick…), the writeback was skipped **but the sync state was still advanced as if it had succeeded** — so the next sync saw nothing to retry, and a later "Obsidian wins" pass pushed the stale Obsidian date back, reverting the user's Reminders edit on both sides. Now the pre-sync hashes are preserved when the file-modification guard skips a writeback, so the next sync re-detects the change and retries, and the skip is surfaced as a non-fatal logged error.
- **No more phantom "N updated" on every sync.** A task in the inbox (no `#tag`) or whose tag differed in case from the list name was reported "updated" forever, because the stored reminders-side hash was seeded from the Obsidian task (empty/lowercase list) instead of the live reminder's resolved list. The reminders-side hash is now seeded with the resolved destination list, so the two agree and the redundant re-push stops.

With thanks to the contributor who root-caused both bugs and provided the fix and regression tests (`FileModSkipRegressionTests`).

---

## v5.20.0 (June 2026)

Due times and alarms for Apple Reminders.

### New

- **Alarms on synced reminders (#6).** Apple Reminders only notify you if the reminder has an *alarm* — and until now Remindian never set one, so synced reminders were silent. Settings → General → **Add an alarm to reminders** (Apple Reminders only) now gives each synced reminder with a due date an alarm: at its specific time if it has one, otherwise at a configurable hour (default **09:00**) for all-day tasks. **Off by default** — existing reminders and their alarms are never touched; the alarm is only added to reminders that don't already have one, so repeated syncs never pile up duplicates.
- **Due times from Obsidian.** The task parser now optionally reads a time after a date — `📅 2026-03-15 14:30` or `📅 2026-03-15T14:30` (also for `🛫` start). With "Include time in due dates" enabled, that time flows through to the reminder (and its alarm). Plain `📅 2026-03-15` lines behave exactly as before.

### Tests

- New `TimeAndAlarmTests` (due-time parsing incl. back-compat for date-only lines, and alarm fire-date computation: all-day hour, exact time, time-sync-off fallback, hour clamping). Full suite green; Release build clean.

---

## v5.19.0 (June 2026)

A "Today" glance right in the menu bar.

### New

- **Today list in the menu bar.** The menu now shows your open tasks **due today or overdue**, soonest first, with overdue ones flagged in red. Click the circle next to any task to **complete it inline** — it's marked done in your vault (the source of truth) and synced to your destination, without opening Obsidian or Reminders. The list refreshes when you open the menu; long lists show the first few with a "+ N more…" link to the main window.

### Tests

- New `AgendaBuilderTests` (overdue + due-today selection, exclude completed / no-date, soonest-first ordering, overdue boundary). Full suite green; Release build clean.

---

## v5.18.0 (June 2026)

Capture from anywhere — Shortcuts/Spotlight actions and a menu-bar quick-add with natural-language parsing.

### New

- **macOS Shortcuts & Spotlight actions.** Remindian now ships two App Intents:
  - **Sync Now** — runs a sync of all enabled profiles (e.g. "Hey Siri, sync Remindian", or as a step in any Shortcut / automation).
  - **Add Task to Obsidian** — capture a task into your vault inbox from a Shortcut, Spotlight, or the Share sheet.
- **Menu-bar quick-add.** A text field in the menu bar: type a task, press Return, and it's captured into your Obsidian inbox and synced. Understands **natural-language dates** ("friday", "tomorrow 3pm", "April 15"), **priority** (`!` / `!!` / `!!!`), and **`#tags`** — e.g. `Pay rent friday !! #home`.

Quick-add writes to the **active profile's** source inbox (Obsidian stays the source of truth), then syncs so the task reaches your destination.

### Tests

- New `QuickAddParserTests` (dates parsed + stripped, priority levels, `!`-in-word ignored, tags, combined, edge cases). Full suite green; Release build clean.

---

## v5.17.0 (June 2026)

Confidence features — see exactly what a sync will do before it happens, and roll back the file changes it made.

### New

- **Preview Changes.** A new **Preview Changes…** action (menu bar) opens a window that runs a forced dry-run across all enabled profiles and shows precisely what *would* change — grouped into create / update / delete in the destination, and complete / write-metadata back to Obsidian — with the affected file paths. Nothing is written until you click **Apply Changes**. It mutates nothing on disk (dry-run skips every write and the state save), so previewing is always safe.
- **Undo Last Sync.** After a sync that wrote back to your vault, an **Undo Last Sync** action restores those Obsidian files to their exact pre-sync content. It's built on the automatic per-edit backups, targets each file by its recorded original path, and **backs up the current content first** — so the undo is itself reversible. (Scope: this restores *vault* files changed by writeback; reminders created in your destination aren't auto-removed — use Preview to vet those before applying.)

### Tests

- New `FileBackupRestoreTests` (pre-edit content round-trip, restore-backs-up-current, original-path recorded). Dry-run change-list population is covered by the existing engine/parser suites. Full suite green; Release build clean.

---

## v5.16.0 (June 2026)

Multiple sync profiles — Remindian becomes a sync **hub** instead of a single pipe. Fully backward compatible: your current setup becomes the "Default" profile automatically and behaves exactly as before.

### New

- **Sync profiles.** Settings → General → **Sync Profiles** lets you run several independent source → destination pipelines at once — e.g. *Work vault → Todoist* and *Personal vault → Apple Reminders*. Each profile has its own source, destination, vault, list mappings, filters, writeback toggles, tokens, and **its own sync state**, so their mappings never collide.
  - Add / rename / delete / pause profiles. "Sync Now" (and auto-sync, and the file watcher) run **all enabled profiles**; paused profiles are skipped.
  - The settings panes always edit the **selected** profile — pick a profile at the top of General and everything below applies to it.
  - App-wide settings (global hotkey, launch-at-login, notifications, auto-sync interval, dock/appearance) stay consistent across all profiles automatically.

### Migration & safety

- Your existing `config.json` is migrated into a single **Default** profile on first launch, and that profile keeps using the existing `sync_state.json` **verbatim** — zero migration, no mapping loss, no re-sync. Additional profiles get their own `sync_state_<id>.json`.
- Each profile can point at a different vault; Remindian stores a security-scoped bookmark per vault path. A profile whose vault isn't yet authorized reports a clear, actionable message instead of failing silently.
- The Obsidian Tasks parser, the surgical writeback engine, and all existing Settings bindings are untouched — multi-profile is an additive layer around the proven single-profile path.

### Tests

- New `ProfileStoreTests` (migration shape, normalization invariants, deep copy, global-settings propagation, Codable round-trip) and extended `SyncStateLocationTests` (per-profile state file keying, isolation, default-file-untouched, no cross-seed). Full suite green; Release build clean.

---

## v5.15.0 (June 2026)

Generic Markdown source (#27) — Remindian now syncs **NotePlan** and other plain-markdown task tools, not just Obsidian. Additive and opt-in; the Obsidian Tasks path is completely untouched.

### New

- **Generic Markdown task source.** Settings → General → Task Source now offers **Generic Markdown (NotePlan, etc.)**. It reads tasks written with a *configurable token dialect* instead of Obsidian's emoji:
  - **Due / start / done dates** via a configurable prefix — defaults to NotePlan's `>2025-01-20` (due) and `@done(2025-01-20)` (done). Both bare (`>2025-01-20`) and parenthesized (`@done(2025-01-20)`) forms are understood.
  - **Priority** via configurable tokens — defaults to `!!!` / `!!` / `!` (high / medium / low).
  - **File extensions** (default `md`, `txt`), checkbox markers, and `#tags`.
  - Tasks use `- [ ] / - [x]` checkboxes (also `*` and `+` bullets).
  - Two-way sync works: completion, due/start dates, priority, tags, and new-task creation are written back surgically in the same dialect, verifying the line before editing so a concurrent external change aborts the write rather than clobbering it.

### Notes

- This is a **separate parser and writer** from the Obsidian Tasks engine — the proven Obsidian path carries zero regression risk. Recurrence is not parsed in the generic dialect (recurrence conventions vary too much between tools); everything else round-trips.

### Tests

- New `GenericMarkdownTests` (20 cases): NotePlan parsing, longest-priority-token wins, `!`-inside-a-word is not a priority, multiple bullet styles, full field round-trip (`parse(build(task)) == task`), surgical completion/incompletion preserving other tokens, metadata add/replace/remove, plus source-level scan + writeback against real temp files and a write-aborts-on-line-mismatch safety test. Full suite green.

---

## v5.14.0 (June 2026)

Multi-device sync state (#15). Opt-in, backward compatible — existing installs keep their current per-machine behavior untouched.

### New

- **Share sync state across your Macs.** Settings → Advanced → **Sync State Storage** now offers a choice: keep the mapping table in Application Support (this Mac only — the default and previous behavior) or store it **inside your vault** at `.remindian/sync_state.json`. With vault storage, whatever you already use to sync your vault across machines (Obsidian Sync, iCloud Drive, Dropbox, git…) also carries the Obsidian↔reminders mappings — so a second Mac **reuses the existing reminders instead of recreating duplicates**.
  - The first time you switch to vault storage, this Mac's existing mappings are copied into the vault, so nothing is lost.
  - Remindian reloads the shared state at the start of every sync, so each device picks up the other's changes. (For best results, avoid syncing on two Macs at the exact same moment.)
  - Requires no new permissions — Remindian already writes task files into your vault.

### Notes

- **iCloud-container storage was intentionally not added.** It requires a paid Apple Developer membership and a provisioned iCloud container, which can't be tested or shipped reliably right now. The vault option reaches the same multi-device outcome through the vault sync you already have.
- The on-disk state format is unchanged — switching location back and forth never changes the schema, and old `sync_state.json` / `config.json` files load as before (the new setting defaults to Application Support when absent).

### Tests

- New `SyncStateLocationTests`: vault path resolution + `.remindian` creation, lossless round-trip, per-vault isolation, safe degradation on an empty vault path, on-disk format compatibility, and backward-compatible config decoding. Full suite green.

---

## v5.13.0 (June 2026)

Performance — large vaults and multi-list Reminders accounts sync noticeably faster. Behavior is identical (the full test suite passes unchanged); only the speed differs. No config or sync-state format change.

### Performance

- **Parallel Apple Reminders fetch.** Reminders were fetched one list at a time, each waiting for the previous EventKit round-trip to finish. They're now fetched **concurrently** — on an account with several lists this collapses N sequential round-trips into one batch. Error handling is unchanged: if any list fails, the whole fetch fails exactly as before.
- **Incremental vault scan.** A full sync used to re-read and re-parse *every* markdown file in the vault, even when only one file changed (the common case for a file-watcher-triggered sync). Remindian now keeps an in-memory parse cache and **reuses the previous parse for any file whose modification date and byte size are both unchanged** — so a watcher-triggered re-sync on a large vault re-parses just the file you edited instead of thousands. The cache is a pure performance layer: it always produces the complete task set, the stamp is captured *after* reading (so any later write is guaranteed to invalidate it), and the parse parameters (status markers, vault path) are part of the cache key — worst case it behaves exactly like a full re-scan, never a stale or partial result.

### Tests

- New `ObsidianServiceParseCacheTests` proves the invariant that matters: a cached scan is byte-for-byte equal to a cold, from-scratch scan across edits, same-size edits, deletions, new files, marker changes, and a 40-step randomized edit fuzz. Full suite green.

---

## v5.12.0 (June 2026)

Things 3 reliability — sync no longer feels "stuck" when macOS Automation permission is missing. No config or sync-state format change.

### Bug fixes

- **Things 3 sync hung or silently did nothing when Automation permission was denied (#56).** When macOS hadn't granted Remindian permission to control Things 3, every AppleScript call failed with error `-1743` (or `-1744`). The old code treated that like any transient failure: it retried with a launch preamble, ground through all five lists plus the Logbook, and could end up reporting an empty task set — which looked like a hang or, worse, like Things 3 had been wiped. Remindian now recognises the permission errors specifically, **fails fast with an actionable message** ("Open System Settings → Privacy & Security → Automation, turn ON the Things3 switch… or run `tccutil reset AppleEvents com.remindian.app`"), and skips the pointless retries. A denied permission is reported clearly in seconds instead of stalling the sync.
- **One unresponsive Things 3 list no longer aborts the whole fetch.** A timeout on a single list (e.g. a huge Logbook) used to throw away every other list's tasks. The fetch now continues with whatever lists respond and surfaces the failed ones as warnings, so a partial result beats no result.

### Tests

- New classifier tests assert `-1743`/`-1744` map to the actionable not-authorized error (no retry), other AppleScript errors keep their original message, and the guidance text names the exact Settings location and the `tccutil` fallback. Full suite green.

---

## v5.11.0 (June 2026)

Performance hardening + correctness fixes. No config or sync-state format change — existing installs upgrade transparently.

### Bug fixes

- **International characters stripped from TaskNotes filenames (#73).** The filename slug used an ASCII-only filter that *deleted* accented letters: "Från Mac till lördag" became `frn-mac-till-lrdag.md`. It now transliterates Latin diacritics (å→a, ö→o, ñ→n) so the file is `fran-mac-till-lordag.md`, and falls back to a stable `task-<id>` token when a fully non-Latin title (e.g. CJK) would otherwise produce an empty filename. The displayed task title was always preserved in the file's YAML frontmatter — this only affected the on-disk filename. Applied to all three slug sites (file creation, CLI create, CLI fallback). Thanks @bms53.
- **Silent data loss when reconnecting a task to an existing reminder.** In the dedup-reconnect path, the content push used `try?` and then stored the mapping with the current hash regardless — so if the push failed (EventKit hiccup, permission), the next sync saw "no change" and never retried, losing the update silently. Now the error surfaces in the sync result and the mapping is stored with an empty hash to force a retry on the next sync.

### Performance

A rearchitecture for large vaults — behavior is identical (the full pre-existing test suite passes unchanged), only the speed differs.

- **O(1) mapping lookups.** `SyncState` gained in-memory `obsidianId`/`remindersId` → mapping indexes. The sync engine's per-task `findMapping` calls were linear scans inside per-task loops — O(n²) on the mapping count. They're now O(1). The on-disk `sync_state.json` format is unchanged (only the `mappings` array is persisted; indexes are rebuilt on load).
- **Compile parser regexes once.** `SyncTask.fromObsidianLine` recompiled ~13 `NSRegularExpression` objects on every task line. They're now `static let` constants compiled once — a large win when scanning thousands of tasks. (Verified output-identical by the existing parser test suite.)
- **Micro-opts.** The dedup sort's mapping-existence check is now an O(1) index lookup, and two O(n²) `while contains("  ")` space-collapse loops became a single regex pass.

### Tests

- New `TaskNotesSlugTests` (slug transliteration, CJK fallback, filename-safety property test), `SyncStateIndexTests` (index/array consistency across add/update/remove/reconnect, Codable round-trip, legacy-payload decode, mutation fuzz), and `SyncEngineReconnectFailureTests` (push-failure surfaces error + forces retry; happy path stores real hash). Full suite ~250 cases, all green.

### Not in this release

- **macOS 12 Monterey support (#72).** The app is built on `MenuBarExtra` and `NavigationSplitView`, both macOS 13 APIs that underpin the entire menu-bar UI. Supporting Monterey would require an `NSStatusItem` rewrite — tracked as a possible future effort, gauging demand on #72.

### Thanks

@bms53 for #73.

---

## v5.10.1 (May 2026)

### Feature: Ignore specific status markers (#70)

Builds on the v5.9.0 custom-status-marker work (#63). Some plugin workflows use checkbox-shaped lines that **aren't actually tasks** — for example `[i]` for informational entries inside a task list. Until now those would parse as tasks and sync as reminders, which wasn't what users wanted.

New **Settings → Sync Options → Ignored markers** field. Comma-separated single characters: any line whose checkbox marker matches the set is dropped at the parser level — the sync engine never sees it.

Precedence: if a user puts the same character in both the open/completed lists and the ignored list, **ignored wins**. That's the safer default ("don't touch this" beats "treat as open"). Empty by default; existing users see zero behavior change until they configure it.

### Tests

New `IgnoredMarkersRegressionTests` — 9 tests covering: marker returns nil, back-compat (same input without ignored config still parses), ignored-beats-open precedence, ignored-beats-completed precedence, normal `[ ]`/`[x]` still work when ignored is configured, multiple ignored markers all respected, end-to-end vault scan skips ignored lines, Codable round-trip, and pre-v5.10.1 config decodes with empty default.

### Thanks

@itauberg for the clear feature request.

---

## v5.10.0 (May 2026)

### Cleaner Obsidian URI handling in Apple Reminders (#69)

Previously, when **Add task link to Reminders** was on, the `obsidian://` URL was written *both* into the reminder's native `url` field (where Apple Reminders renders it as a single clickable Obsidian icon) *and* appended into the reminder's notes body as a long percent-encoded line. The notes-side copy was visual clutter that obscured any real note content.

v5.10 makes the notes-side append opt-in. New **Settings → Sync Options → Also append URL to notes (legacy clients)** toggle, indented under the existing **Add task link to Reminders**. Defaults to **off** — including for users upgrading from v5.9.x, who'll see cleaner reminders on their next sync without touching anything. If you use a client that doesn't display the URL field (some older third-party Reminders apps), re-enable the toggle and the notes-side fallback comes back.

### Migration

Existing serialized configs decode the new `appendTaskLinkToNotes` field as `false` via `decodeIfPresent`. The first sync after upgrade rewrites the notes of any synced reminder to remove the old URL line. This is reversible (toggle the option back on, sync again, the URL reappears) — and not destructive: only the URL line gets stripped, any other notes content is preserved.

### Tests

New `ObsidianURIHandlingTests` — 5 tests:
- Clean-by-default: URL on `reminder.url`, NOT in notes.
- Opt-in append: URL in both places.
- No link at all when the master toggle is off.
- Pre-v5.10 config decodes with clean default (migration safety).
- Codable round-trip preserves the new toggle.

### Thanks

@Gouryella91 for the clear feature request with screenshots.

---

## v5.9.1 (May 2026)

### Bug fix: `maxCompletedTaskAgeDays` not honored on writeback (#68)

The age cutoff was only applied to the source scan (Step 1) and not to the Reminders → Obsidian writeback path (Step 6). Users with `enableNewTaskWriteback = true` and a long history of completed reminders in Apple Reminders saw every old completion written into their vault on the next sync — recreating the exact symptom that #11 was originally filed for.

The fix extracts the source-side filter into two reusable static helpers (`SyncEngine.completedTaskCutoffDate(for:)` and `SyncEngine.isCompletedTaskTooOld(_:cutoff:)`) and applies them on both sides. In the writeback loop the age filter runs **after** the v5.8.2 title-dedup so the dedup's `syncState.addOrUpdateMapping(...)` side-effect is preserved for old reminders whose titles match an existing vault task.

Also fixes a latent calendar-arithmetic fallback: the original `Calendar.date(byAdding:) ?? Date()` would have silently filtered every completed task if `byAdding:` returned nil. New fallback is `?? .distantPast`, which degrades to "keep everything" instead.

### Internal

- New designated `SyncEngine.init(source:destination:syncState:)` exposes the `SyncState` seam so tests can drive `performSync(...)` without touching the real Application Support directory. Production callers use the existing two-argument `convenience init` and are unaffected.

### Tests

- New `AgeFilterWritebackRegressionTests` — 9 tests total. 6 unit tests cover the helpers (boundary semantics, fallback to `lastModified`, disabled-setting short-circuit). 3 integration tests drive `performSync(...)` end-to-end with mock `TaskSource` / `TaskDestination` so the writeback call site itself is exercised — without these, a future refactor that inverted the `if` would pass the unit tests but reintroduce the bug. One integration test (`testWritebackPreservesDedupMappingForOldMatchedReminders`) specifically locks in the ordering with v5.8.2's title-dedup.

### Thanks

@mlsimon734 for filing the bug, doing the analysis, and submitting the PR — exemplary contribution.

---

## v5.9.0 (May 2026)

Four issues resolved, all reported on 2026-05-03 by @cjhille (a Task-Board / hierarchical-tag user). Shipped together because they share the same parser code surface and benefit from a coordinated release cycle.

### Features

- **Custom inline status markers (#63).** New `Settings → Sync Options → Custom status markers` configures which characters inside `[ ]` count as "open" or "completed". The standard `[ ]` (open) and `[x]`/`[X]` (completed) are always recognized. Plugins like Task-Board introduce additional markers: `[/]` in progress, `[?]` waiting, `[<]` ready, `[-]` cancelled. Add them via comma-separated single characters. Backwards-compatible: existing users with default config see zero behavior change. The completion-writeback path (`markTaskComplete` / `markTaskIncomplete`) now widens its replacement to handle any marker character, so marking a `[/]` task complete writes `[x]` (and removes the custom marker) rather than failing the "already complete" guard.

### Bug fixes

- **Hierarchical tag mapping (#64).** `resolveTargetList` now tries the most-specific hierarchical path first when matching against `listMappings`. For a task tagged `#task/work`, a mapping for `task/work` wins over a mapping for the bare `task`. Falls back to the root segment if there's no specific mapping (preserving legacy behavior). The full hierarchical path was already correctly preserved in the `tags` array — this fixes the routing side.
- **URL fragment `#section` parsed as tag (#65).** The parser now computes "protected ranges" — substrings where tag-like patterns must be ignored: HTTP/HTTPS URLs, wikilinks `[[Note#header]]`, and inline code spans. Tag-regex matches whose start position falls inside any protected range are dropped. Markdown links `[label](url)` and bare URLs are both covered. Implementation is pure (no content mutation) for auditability.
- **Subtask tag inheritance (#66 Phase 1).** Indented child tasks without their own `#tag` now inherit the `targetList` and routing tag from their nearest preceding less-indented parent. Implemented as a second pass over the parsed tasks in `ObsidianService.parseTasksFromFile` using a stack-based ancestor walk. Children with their own tag still win — inheritance only applies to untagged children. This solves the *list-routing* half of the subtask use case; real parent/child *nesting* at the destination (EKReminder `parentItem`, TickTick `parentId`, etc.) is a separate, larger feature deferred to a future release. Apple Reminders/EventKit notably does not expose a public parent/child API at all.

### Tests

- New `V5_9_0_RegressionTests` — 25 tests, one or more per issue, named to indicate which issue they guard (e.g. `test_65_urlWithHashFragmentNotParsedAsTag`). Includes the file-level integration tests for surgical edits on custom markers (#63), the resolution algorithm for hierarchical tags (#64), URL/wikilink/code-span protection (#65), and parent-tag inheritance with depth, siblings, and tagless-parent edge cases (#66).

### Internal

- `SyncTask.fromObsidianLine` gains optional `openMarkers` / `completedMarkers` parameters (default to the v5.8.x hardcoded sets, so existing call sites are untouched).
- `SyncTask.extractCheckbox(from:)` helper — single source of truth for what counts as a task checkbox, used by both the parser and the surgical-edit code in `ObsidianService`.
- `SyncTask.computeProtectedRanges(in:)` helper — exposed as `static` for unit testing and reuse.
- `SyncConfiguration.resolveTargetList` gains an optional `tags:` parameter (default `[]`, so existing callers continue to work).
- `ObsidianService.scanVault` / `parseTasksFromFile` gain optional marker-set parameters, threaded from `ObsidianTasksSource.scanTasks(config:)`.
- `SyncConfiguration` gains `obsidianTasksOpenMarkers` / `obsidianTasksCompletedMarkers` (mirrors the existing `taskNotesCompletedStatuses` pattern). Defensive `decodeIfPresent` ensures pre-v5.9.0 config files load with the historical defaults.

### Thanks

@cjhille for filing four well-documented issues with screenshots in one day.

---

## v5.8.2 (April 2026) — emergency fix

### Critical bug fix: runaway duplication in `/Inbox.md`

Users with `enableNewTaskWriteback = true` and recurring tasks in Apple Reminders saw their `/Inbox.md` accumulate dozens of duplicate completed task entries within minutes of each sync. Three independent defects compounded — fixing any one alone wouldn't have stopped the loop. All three are addressed.

- **`SyncEngine.swift` step 6 — recurrence history was being written out as new tasks.** When you complete a recurring reminder in Apple Reminders, iOS marks that instance complete and creates a fresh occurrence with a brand-new `calendarItemIdentifier`. The old mapping pointed to the original id, so every fresh occurrence (and every historical completion) looked unmapped to the sync engine and got appended to `/Inbox.md`. The fix: skip the inbox append when the reminder's title already exists somewhere in the vault, and re-attach the unmapped reminder to the existing Obsidian task's id instead.
- **`ObsidianService.appendTaskToInbox` — missing self-modification registration.** Every other file-mutating method in this service calls `FileWatcherService.shared.registerSelfModification(_:)` before writing. `appendTaskToInbox` was missing that call (it was the only such omission). Result: every append to `/Inbox.md` triggered the watcher's debounced sync callback, which ran another sync, which appended again. Compounded with the bug above, this created an unbounded duplication loop while the app was running. Now registered before write.
- **`SyncEngine.swift` step 6 — `obsidianId` was unstable across the append/reparse round-trip.** The line written to disk includes `#<targetList>` (the reminder's list name as a tag), but the mapping was stored using `rTask`, which has `tags = []`. On the next vault scan, the parsed task has the tag in its tags array, so the generated id differs and the mapping orphans itself immediately. Now we re-parse the just-written line through `SyncTask.fromObsidianLine` and use the parsed task's id for the mapping — guaranteeing stability across syncs.

If your `/Inbox.md` was affected, your file backups are in `~/Library/Application Support/Remindian/backups/` — the most recent backup before the duplicates started accumulating is your best restore point.

### Tests

- New `InboxWritebackRegressionTests` — 5 tests covering each defect independently:
  - `testAppendTaskToInboxRegistersSelfModification` — verifies the `FileWatcherService` accessor reports the path as self-modified after `appendTaskToInbox` returns.
  - `testAppendedLineParsesToStableObsidianId` — verifies the round-trip stability that step 6's mapping depends on.
  - `testAppendedLineWithNoListProducesStableId` — same, edge case where the reminder has no list name.
  - `testTitleIndexLookupHitsForExistingVaultTask` — verifies the dedup contract used by step 6 fires for the canonical recurrence-history scenario.
  - `testTitleIndexMissesForGenuinelyNewReminder` — verifies genuinely new reminders aren't accidentally skipped.

If any of these fail, the bug is back.

---

## v5.8.1 (April 2026)

### Bug Fixes

- **TickTick OAuth: `ERR_CONNECTION_REFUSED` on 127.0.0.1 (#61).** Two-part root cause uncovered while investigating: (a) the local OAuth callback server's `start()` returned immediately and dispatched the bind+listen to a background queue, so the browser could redirect to the loopback port before it was bound; (b) the app sandbox was missing the `com.apple.security.network.server` entitlement, which prevented the server from binding at all on production builds. Fixed both: `start()` now binds and listens synchronously (and `throw`s on bind failure so we never open the browser to a dead callback URL); the missing entitlement is now declared. Thanks to @qbisz-io for the report.
- **#62.1 — Hide Dock Icon: icon reappears after opening the main window.** `openMainWindow()` was unconditionally calling `NSApp.setActivationPolicy(.regular)`, overriding the `.accessory` policy set at launch. Now respects `config.hideDockIcon`.
- **#62.2 — "Open Main Window" + "Settings…" duplicate.** Both menu items showed the same window since v5.4.0 unified Settings into the main window's TabView. Removed the redundant "Settings…" entry per the reporter's suggestion.
- **#62.3 — Mappings trash button: stale UI.** `ForEach(Array(...enumerated()))` built against a snapshot, so SwiftUI didn't redraw when the underlying `@Published` array mutated. Refactored to `ForEach(syncManager.config.listMappings)` + `removeListMapping(id:)`. Same fix applied to file path and folder path mappings.
- **#62.4 — Auto-sync ON by default.** New `SyncConfiguration` instances now default `enableAutoSync` to `false`. Existing users keep their persisted preference; only fresh installs pick up the new default. Aligns with the existing onboarding intent ("don't auto-sync before the user has reviewed mappings").
- **#62.5 — HTTP API integration auto-fires on selection.** `requestDestinationAccess()` was triggering `performSync()` as a side effect when the user changed source/destination settings. Split the launch-time auto-sync into `performLaunchSyncIfReady()`, called once explicitly from `AppDelegate`. Runtime config changes now never trigger sync as a side effect.

### Tests

- `TickTickOAuthServerTests` — 2 tests verifying the port is listening immediately after `start()` returns, and that `start()` throws cleanly when the port is already in use.

### Thanks

@qbisz-io for #61, @fnsign for the detailed #62 breakdown.

---

## v5.8.0 (April 2026)

### Recurring tasks — Phase B (#57)

v5.7.0 fixed recurring tasks that originate in Obsidian (scenarios 1 & 2 of #57). This release closes the loop by reading and writing native `EKRecurrenceRule` on the Apple Reminders side, covering the remaining scenarios — recurring tasks that originate in Reminders sync correctly to Obsidian, and edits made on either side propagate.

- **`RecurrenceConverter`** — new bidirectional converter between Obsidian Tasks rule strings (e.g. `"🔁 every week"`, `"every month on the 15th"`) and `EKRecurrenceRule`. Handles daily/weekly/monthly/yearly with arbitrary intervals, "on the Nth" for monthly, FE0F emoji variation selectors, and the plugin's `"when done"` suffix (which Apple handles natively via completion date).
- **Reminders → SyncTask** — `SyncTask.fromReminder` now reads the first `EKRecurrenceRule` on a reminder and populates `recurrenceRule` with the equivalent Obsidian rule string. The Phase A line-number-aware ID logic and sibling-inheritance dedup then kick in, so recurring reminders stay correctly mapped through each occurrence.
- **SyncTask → Reminders** — `applyToReminder` parses `recurrenceRule` back to an `EKRecurrenceRule` when writing. Unparseable rules clear existing rules instead of leaving stale state. Rules you write in Obsidian now become native repeating reminders in Apple Reminders.
- **Hash includes recurrence** — `generateTaskHash` includes `recurrenceRule` so changing "every week" → "every 2 weeks" on either side is detected as a change and propagates via the normal writeback path.
- **Re-linking prefers matching rules** — when the sync engine has to re-attach a reminder to an Obsidian task by title (e.g. after an ID format migration), matching recurrence rules now add a 7-point score bonus. Disambiguates cases where multiple tasks share a title but only one is the recurring instance.
- **Grammar support**: `every day` · `every N days` · `every week` · `every N weeks` · `every month` · `every N months` · `every month on the Nth` · `every year` · `every N years`. More grammars can be added in future releases — unsupported strings are preserved as text and the existing completion-driven flow still works.

### Tests

- **`RecurrenceConverterTests`** — 27 unit tests covering parse, format, round-trip stability, ordinal rendering, FE0F tolerance, and semantic equivalence.
- **`PersistenceTests` additions** — schema-drift regression tests: v7 state payloads decode cleanly into current runtime, ancient v3 payloads don't crash decoding. (Tied to the init-path hardening from #58.)

### Thanks

Continuing thanks to @isabellabrookes for the original 4-scenario breakdown on #57.

---

## v5.7.1 (April 2026)

### Things 3 sync resilience (#56 follow-up)

Follow-up to feedback from @EPenR: when one Things 3 list is slow or unresponsive, sync was aborting the entire fetch — including the 4 other active lists and the Logbook — leaving the user with no data and a generic 30s-timeout error. It was also impossible to tell *which* list was stalling since the UI just said "Fetching from Things 3…" for the whole operation.

- **Per-list progress in the UI** — `"Fetching Things 3 (Today)…"`, `"Fetching Things 3 (Inbox)…"`, `"Fetching Things 3 (Logbook, last 7 days)…"`. You now see which list is in flight and can tell immediately where a stall is happening.
- **Continue on individual list timeout** — if `Today` times out, Remindian logs the failure and moves on to `Inbox`, `Anytime`, `Upcoming`, `Someday`, and the Logbook. Partial data is strictly better than no data. The skipped lists are surfaced as individual warnings in the sync result, not a single fatal error.
- **Per-list timing in debug.log** — each fetch logs its duration (e.g. `[Things3] Fetched 42 tasks from 'Today' in 2.34s`), so `~/Library/Application Support/Remindian/debug.log` pinpoints stalls. Failed lists log how long they waited before timing out.
- **New `progressCallback` on `TaskDestination` protocol** — allows destinations that do multi-step work to surface granular progress; other destinations inherit a no-op default.

Thanks @EPenR for the detailed testing and follow-up on #56.

---

## v5.7.0 (April 2026)

### Recurring tasks (#57 Phase A)

The Obsidian Tasks plugin creates a new line for each occurrence of a recurring task: when you complete `- [x] Pay rent 🔁 every month 📅 2026-01-01`, it inserts a new uncompleted `- [ ] Pay rent 🔁 every month 📅 2026-02-01` above. Previously Remindian stripped the `🔁` rule during parsing and generated the same `obsidianId` for both lines, so the sync engine treated them as one task — completing in Obsidian silently overwrote the new occurrence, or left the destination with duplicates piling up on each cycle.

- **Parser preserves recurrence rule** — `SyncTask.recurrenceRule: String?` now holds the captured rule text (e.g. `"🔁 every month"`, `"every 2 weeks when done"`) instead of discarding it.
- **Recurring tasks get line-number-aware IDs** — `generateObsidianId` includes the line number only when the task has a recurrence rule, so the completed copy and the new-uncompleted copy get distinct IDs. Non-recurring tasks keep content-stable IDs, so normal reordering still doesn't break sync mappings.
- **Pass (a) dedup updated** — Completed recurring copies stay in the sync map so the main loop can detect and propagate the completion to the destination. The new "Step 5 sibling inheritance" logic then transfers the reminder mapping from the completed sibling to the new uncompleted occurrence without creating a duplicate.
- **Sync state v7 → v8 migration** — Adds lineNumber to the recurring-task ID format. Existing non-recurring mappings are unchanged; the re-linking logic handles recurring mappings gracefully. Rare edge case: if you have an in-flight recurring completion at the exact moment you upgrade (completed in Obsidian but never synced), the completion event may need a second manual sync to propagate — subsequent completions work on the first sync.

Phase A covers scenarios 1 & 2 from #57 (tasks that originate in Obsidian). Scenarios 3 & 4 (tasks originating in Apple Reminders with native `EKRecurrenceRule`) are Phase B and are still under active development.

---

## v5.6.2 (April 2026)

### Bug Fixes
- **Things 3 task creation failed with 2+ tags** — AppleScript error `-1700` was returned when creating a to-do with 2 or more tags, because `tag names:{"a", "b"}` (list syntax) fails Things 3's coercion — the scripting dictionary declares `tag names` as TEXT. Both `createTask` and `createTasksBatch` now emit comma-separated string form (`tag names:"a, b"`). A single-tag task worked by accidental coercion, which is why this wasn't caught earlier. Without this fix, multi-tag tasks were silently dropped and accumulated as duplicates on subsequent syncs. Huge thanks to @joscdk (Jonas Schwartz) who diagnosed the root cause, provided a standalone AppleScript reproduction, and submitted the fix in PR #60. (#59)
- **"Task already deleted" no longer surfaces as sync error** — `deleteTask()` now swallows AppleScript error `-1728` (task ID not found). If the Things 3 task was removed by the user between fetches, that's a no-op, not a failure. Also from @joscdk's PR #60. (#59)

### Tests
- Added `Things3DestinationTests` covering multi-tag AppleScript property generation, leaf extraction for hierarchical tags, deduplication, and quote escaping — prevents regression of the tag-syntax bug fixed in PR #60.

---

## v5.6.1 (April 2026)

### Bug Fixes
- **Things 3 sync hanging indefinitely** — v5.6.0 only applied the 30s timeout to the Logbook fetch. Now ALL 8 AppleScript call sites have timeouts: fetching from 5 active lists (30s each), requesting access (10s), fetching available lists (15s), and task creation/deletion (30s with retry) (#56)
- **Open Backups Folder / Open Audit Log buttons** — Fixed buttons that silently did nothing on fresh installs by creating the directory/file if it doesn't exist yet

### Improvements
- **Real-time sync progress** — UI now shows step-by-step progress during sync ("Scanning vault...", "Fetching from Things 3...", "Comparing N tasks...", "Creating N tasks...") instead of a static "Syncing..." message
- **Async AppleScript retry** — Retry logic now uses async sleep instead of blocking `Thread.sleep`, preventing UI freezes during retry attempts

---

## v5.6.0 (April 2026)

### Bug Fixes
- **Things 3 sync stuck** — Fixed Logbook fetch that could hang indefinitely when iterating tasks with empty completion dates. Added 500-item cap and 30-second AppleScript timeout to prevent sync from blocking forever (#56)
- **TickTick onboarding** — "Grant Access" button during onboarding now correctly opens the TickTick OAuth flow instead of silently failing. Added proper "Connect TickTick" button in both onboarding and main permission views (#54)
- **Things 3 permission guidance** — Added "Open System Settings" button that links directly to Privacy & Security > Automation when Things 3 automation access is denied

### Improvements
- **AppleScript timeout wrapper** — All Things 3 AppleScript operations now have a 30-second timeout to prevent indefinite blocking
- **Logbook safety** — Tasks with empty completion dates are skipped during Logbook fetch, and iteration is capped at 500 items maximum

---

## v5.5.0 (March 2026)

### Bug Fixes
- **Universal Binary restored** — DMG now includes both arm64 and x86_64 architectures. Intel Mac users can run v5.5.0+ again (#50)
- **TickTick OAuth guard** — Selecting TickTick as destination now shows "Coming soon" instead of opening a broken OAuth page with "invalid_client" error (#49). TickTick OAuth registration is pending

---

## v5.4.0 (March 2026)

### Unified Single-Window Experience
- **Settings embedded in main window** — No more separate Settings window. General, Mappings, TaskNotes, and Advanced settings are now tabs alongside Conflicts and History in the main detail pane
- **Liquid Glass tabs** — All tabs (settings + activity) share the same tab bar with Liquid Glass treatment on macOS Tahoe
- **Fewer windows** — The app is now fully contained in a single window with sidebar + tabbed detail
- **Menu bar "Settings..."** now opens the main window directly

---

## v5.3.0 (March 2026)

### Native macOS Settings Window
- **Toolbar-style icon tabs** — Settings now opens the native macOS Settings scene, giving the classic Preferences look with icons + labels in the toolbar (like Mail.app, Xcode)
- **Brand icons** — Todoist, Things 3, TickTick, Asana, and Linear show their real logos in the destination picker (sourced from SimpleIcons, rendered as template images)
- **Grouped form style** — All settings sections use `.formStyle(.grouped)` for modern rounded-card sections (like System Settings)
- **Better tab icons** — "Mappings" tab uses swap arrows, "Advanced" uses horizontal sliders instead of wrench

---

## v5.2.0 (March 2026)

### Design Overhaul — Liquid Glass (macOS Tahoe)
- **NavigationSplitView dashboard** — On macOS 26+, the main window uses a native sidebar/detail split with automatic floating glass sidebar, replacing the legacy HSplitView
- **Glass toolbar** — Sync button and status move into the native toolbar, which gets automatic Liquid Glass treatment on Tahoe. Traffic lights (close/minimize/maximize) integrate naturally into the content area
- **Transparent titlebar** — All programmatically created windows (main, settings, about) use `titlebarAppearsTransparent` + `fullSizeContentView` on macOS 26+ for seamless glass
- **Glass sidebar sections** — Sync Status and Configuration panels use `.glassEffect(.regular)` directly on macOS 26+ instead of wrapping the entire view in a glass blob
- **Full backward compatibility** — macOS 13-15 users see the exact same UI as before. All glass is conditionally applied with `@available(macOS 26, *)`

### UI Improvements (all macOS versions)
- **Settings window size** — Default 750×700, minimum 650×550 (up from 550×580)
- **Settings scroll fix** — List Mappings tab now scrollable; no more content clipping
- **Flexible field widths** — Mapping input fields flex with window resize

---

## v5.1.0 (March 2026)

### UI Improvements
- **Fixed Settings layout** — List Mappings tab now scrolls properly; content no longer crops or overflows outside the window
- **Larger Settings window** — Default size increased to 750x700 with proper minimum size constraints
- **Flexible field widths** — Mapping input fields now flex with window resizing instead of using fixed widths
- **Liquid Glass (macOS Tahoe)** — Dashboard panels and Settings adopt Apple's Liquid Glass design on macOS 26+. Falls back gracefully on older macOS versions

---

## v5.0.0 (March 2026)

**First stable GA release.** Remindian is no longer beta.

### New Features
- **Tag exclusion (#47)** — Exclude tasks with specific tags from syncing (e.g., "Routine"). Configure in Settings > Exclude Tags
- **TaskNotes subdirectory scanning (#48)** — TaskNotes now recursively scans all subdirectories within the configured folder, so you can organize task notes by project
- **Homebrew tap (#35)** — Install via `brew tap Santofer/remindian && brew install --cask remindian`

### Performance
- **Faster Things 3 sync** — Tags are now set directly in the AppleScript batch call instead of separate URL scheme operations, eliminating per-task throttle delays

### Bug Fixes
- **Fixed crash-on-launch (#38)** — Eliminated all force unwraps across the entire codebase. Malformed URLs, corrupted data, or unexpected nil values are now handled gracefully instead of crashing
- **Version display** — About section now correctly shows the running version

---

## v4.3.1 (March 2026)

### New Features
- **Obsidian link in Things 3** — Tasks synced to Things 3 now include a clickable `obsidian://` link in the notes field, just like Apple Reminders. Click it to jump straight to the source file in Obsidian
- **Task Notes body synced** — The markdown body content of TaskNotes files (below the YAML frontmatter) is now included as the task notes in the destination

### Bug Fixes
- **Fixed MTN exit 126 in sandbox** — The macOS sandbox blocks CLI execution even with `chmod +x`. The app now automatically falls back to "Direct Files" mode when mtn CLI fails, which reads/writes task files directly without needing the mtn binary
- **10x faster Things 3 sync** — Task creation now uses batch AppleScript (up to 20 tasks per call) instead of one-at-a-time. URL scheme throttle reduced from 150ms to 50ms. 100 tasks should now sync in under a minute instead of 7-12 minutes
- **Fixed version display** — Xcode project build settings (`MARKETING_VERSION`) now stay in sync with `Info.plist`

---

## v4.3.0 (March 2026)

### Bug Fixes
- **Fixed Things 3 hierarchical tags (again)** — Tags like `person/name` now send only the leaf name (`name`) via URL scheme. Things 3 resolves the hierarchy natively; sending the full path caused percent-encoding (`person%2Fname`) which didn't match existing tags
- **Improved Things 3 sync speed** — Added 150ms throttle between URL scheme calls to prevent overwhelming Things 3 with rapid-fire updates. Reduced retry delay from 0.5s to 0.3s
- **Fixed first-launch auto-sync** — Onboarding no longer triggers an immediate sync. Users with large vaults were getting hundreds of tasks created in their destination on first launch before reviewing settings
- **Better MTN error messages** — Exit code 126 ("not executable") now shows a clear fix: `chmod +x /path/to/mtn`. Also pre-checks binary permissions before attempting to run
- **Updated About view** — Release date now shows March 2026

---

## v4.2.2 (March 2026)

### Bug Fixes
- **Fixed Things 3 hierarchical tags** — Tags like `person/name` were being expanded to both `person` and `person/name`, causing tasks to get tagged with the parent tag as a standalone tag. Now sends only the full tag path and lets Things 3 resolve the hierarchy natively

---

## v4.2.1 (March 2026)

### Bug Fixes
- **Fixed crash on launch** — Eliminated 6 force-unwrap (`first!`) calls on `applicationSupportDirectory` that could crash the app immediately on startup if the directory wasn't available. All persistence code now uses a safe `remindianAppSupportDir()` helper that returns nil instead of crashing
- **Hardened startup sequence** — Each initialization step in `AppDelegate` is now isolated with diagnostic logging, so one subsystem failure doesn't take down the entire app
- **Note for unsigned app users** — If macOS blocks the app with "damaged" or "quit unexpectedly", run `xattr -cr /Applications/Remindian.app` in Terminal before opening

---

## v4.2.0 (March 2026)

### New Features
- **Folder-to-list mapping** (#40) — Map entire vault folders to specific destination lists. All tasks in any file within the mapped folder (and subfolders) sync to the specified list. More specific folders take priority over broader ones (e.g., `Projects/Work/` beats `Projects/`). Configure in Settings > List Mappings
- **Dataview inline field support** (#41) — Parse `[key::value]` and `(key::value)` metadata from task lines. Recognized fields: `due`, `start`, `scheduled`, `completed`, `priority`, `tags`, `project`, `list`. Emoji-based metadata takes precedence; dataview fields fill in any gaps. Enable in Settings > Advanced > "Parse dataview inline fields"
- **Asana destination** (#42) — Sync tasks to Asana via the REST API v1. Tasks map to Asana tasks, lists map to Asana projects. Supports due dates, start dates, completion status, notes. Auth via Personal Access Token
- **Linear destination** (#43) — Sync tasks to Linear via the GraphQL API. Tasks map to Linear issues, lists map to Linear teams. Supports due dates, priority mapping (Urgent/High/Medium/Low), labels as tags, completion via workflow states. Auth via Personal API Key
- **Calendar Feed destination** (#44) — Generate a subscribable .ics (iCalendar) file from your tasks. Tasks become RFC 5545 VTODO entries with due dates, priorities, and completion status. Subscribe from Apple Calendar, Google Calendar, or any CalDAV client

### Bug Fixes
- **Fixed Todoist sync** (#39) — Todoist REST v2 API is 410 Gone. Switched to API v1 with proper paginated response handling (`{ "results": [...], "next_cursor": "..." }`) and fixed field name mismatch (`checked` instead of `isCompleted`)
- **Fixed destination switching** — `hasRemindersAccess` was blocking all non-Reminders destinations. Renamed to `hasDestinationAccess` with per-destination permission UI and automatic re-request on destination switch
- **Fixed Things 3 completion writeback** — Completing a task in Things 3 moves it to the Logbook, which wasn't being fetched. The sync engine saw the task as "deleted" and recreated it. Now fetches recently completed tasks (last 7 days) from the Logbook and correctly writes completion back to Obsidian. Also skips redundant destination updates when completion flows from Things→Obsidian
- **Fixed list filtering for completed tasks** — Already-mapped destination tasks are no longer filtered out by the allowed/excluded lists whitelist. This ensures completion writeback works even when tasks move to a different list (e.g. Things 3 Logbook)
- **Fixed cross-file dedup collapsing unique tasks** (#46) — Tasks with identical titles in different files (e.g. "Review imported meeting notes" in multiple meeting note files) were incorrectly collapsed into a single reminder. Dedup now only removes duplicates when one copy is in Inbox.md (writeback artifact)
- **Fixed MTN sandbox permission error** (#45) — `mtn` CLI invocation via `/bin/sh -l` failed with "Operation not permitted" because login shell tries to source `/etc/profile` which is blocked by the macOS sandbox. Removed `-l` flag; PATH is set explicitly
- **Fixed Things 3 auth token blocking sync** (#45) — Missing or invalid auth token was throwing errors that blocked all sync operations. Now gracefully skips update/move operations when no token is configured, allowing creation-only workflows
- **Improved Things 3 sync speed** (#45) — Removed unnecessary `launch` + `delay 0.5` from every AppleScript execution (saves ~0.5s per task operation). Reduced retry delay from 1.5s to 0.5s. Retry now adds `launch` only when needed
- **Added hierarchical tag support for Things 3** (#45) — Tags like `#person/name` now auto-expand to include parent tags (`person`, `person/name`) so Things 3 creates the correct tag hierarchy
- **Increased Settings panel minimum size** (#45) — Enlarged from 550×500 to 650×600 to prevent content truncation

### Technical Changes
- New `SyncConfiguration.FolderMapping` struct with `folderPath` and `remindersList` fields
- `resolveTargetList()` now checks folder mappings between file mappings and auto-capitalize (most specific folder wins)
- New `SyncTask.parseDataviewFields(from:into:)` static method parses both bracket and parenthetical syntax
- `ObsidianTasksSource.scanTasks()` applies dataview parsing when `enableDataviewFormat` is enabled
- Mapping priority: explicit tag > file path > folder path > auto-capitalize tag > default list
- New `AsanaDestination` with REST API, workspace/project resolution, paginated task fetching, rate limit retry
- New `LinearDestination` with GraphQL API, team/workflow state resolution, priority mapping, paginated issue fetching
- New `CalendarFeedDestination` with RFC 5545 .ics generation, VTODO entries, ICS parsing for round-trip
- `TaskDestinationType` enum expanded: `.asana`, `.linear`, `.calendarFeed` with display names and config properties
- `PermissionRequestView`, `OnboardingView`, `SettingsView` updated for all 7 destination types
- 16 new tests (65 total): folder mapping resolution, specificity, encoding, dataview field parsing, priority preservation, cross-file dedup

---

## v4.1.0-beta (March 2026)

### New Features
- **File-to-list mapping** (#37) — Map specific Obsidian files to specific destination lists. All tasks in a mapped file (e.g., `Projects/Work.md`) sync to the specified list without needing to tag each task individually. Configure in Settings > List Mappings

### Bug Fixes
- **Fixed Things 3 "application not running" error** — AppleScript blocks now use `tell application id "com.culturedcode.ThingsMac"` (bundle identifier) instead of `tell application "Things3"` (display name), which resolves reliably in sandboxed macOS apps. Write operations (`createTask`, `deleteTask`) also include an explicit `launch` command to ensure Things 3 is active before sending commands. This fixes the issue where dry run worked but actual sync failed with "application not running"

### Technical Changes
- New `SyncConfiguration.FileMapping` struct with `filePath` and `remindersList` fields
- New `resolveTargetList(tag:filePath:)` method encapsulates the full resolution chain: explicit tag mapping > file path mapping > auto-capitalize tag > default list
- `SyncEngine` uses `resolveTargetList` at all 6 list routing call sites
- 7 new tests covering file mapping resolution priority, encode/decode, and backward compatibility (49 total)

---

## v4.0.0-beta (March 2026)

### New Features
- **Todoist destination** — Sync tasks to Todoist via the REST API v1. Supports personal API token auth, project mapping, priority sync (high/medium/low), label/tag sync, and due date with optional time
- **TickTick destination** — Sync tasks to TickTick via the Open API v1. Uses OAuth 2.0 with automatic token refresh. Supports project mapping, priority sync, and due dates. Note: TickTick's Open API does not support tags/labels
- **Custom URL scheme** — `remindian://` URL scheme for OAuth callbacks (TickTick authorization flow)

### Technical Changes
- **Protocol evolution** — All `TaskDestination` CRUD methods (`createTask`, `updateTask`, `moveTask`, `deleteTask`, `getAvailableLists`) are now `async throws`, enabling REST API destinations alongside existing local destinations
- New `TodoistDestination` with full CRUD, rate limit retry (429 + Retry-After), priority/label/date mapping
- New `TickTickDestination` with OAuth 2.0 token management, project iteration (no global task endpoint), project-scoped operations
- New `OAuthCallbackHandler` singleton for `remindian://` URL scheme routing
- `SyncManager` gains `connectTickTick()`, `handleTickTickOAuthCode()`, `disconnectTickTick()` for TickTick OAuth lifecycle
- `SyncConfiguration` gains `.todoist` and `.tickTick` destination types with associated token/credential storage
- `SyncEngine.resolveConflict()` now `async throws` to match protocol changes
- Settings UI updated with Todoist API token field and TickTick connect/disconnect button

---

## v3.7.0 (March 2026)

### Bug Fixes
- **Fixed Things 3 duplicate syncing** — Task creation switched from URL scheme to AppleScript, which returns the task ID directly. Eliminates the unreliable title-based search that only checked Inbox/Today, causing duplicates when Things 3 routed tasks to projects or other lists
- **Fixed Things 3 "no app to open URL scheme" errors** — `NSWorkspace.shared.open(url)` return value is now checked and throws a clear error instead of silently failing
- **Fixed Things 3 tag changes not syncing** (#32) — `updateTask()` was not including tags in the URL scheme parameters, so tag/project changes from Obsidian never propagated to Things 3
- **Fixed Settings UX for default list vs project routing** (#33) — Added contextual help text explaining how the default list interacts with TaskNotes project/context routing. The default list is now clearly labeled as a fallback

### New Features
- **Obsidian Tasks global filter** (#36) — New "Global filter" field in Advanced settings. Only syncs tasks whose line contains the specified text (e.g., `#task`), matching the Obsidian Tasks plugin's global filter setting

### Technical Changes
- `Things3Destination.createTask()` rewritten to use AppleScript instead of URL scheme for reliable task ID retrieval
- `Things3Destination.updateTask()` now sends tags in URL scheme params
- New `Things3Error.urlSchemeNotHandled` error case for URL scheme failures
- New `updateTaskTags(withId:tags:)` helper for setting tags after AppleScript creation
- New `formatAppleScriptDate()` helper for AppleScript date literals
- Removed `findTaskIdByTitle()` — no longer needed with AppleScript-based creation
- `SyncConfiguration.globalFilter` property added with full encode/decode support
- `ObsidianTasksSource.scanTasks()` applies global filter post-scan

---

## v3.6.0 (February 2026)

### Bug Fixes
- **Fixed crash on launch** — `@ObservedObject` in MenuBarView caused the updater to be recreated on every SwiftUI redraw, crashing the app after a few seconds. Changed to `@StateObject` for stable ownership
- **Fixed tag writeback not forwarding tags** — `ObsidianTasksSource.updateTaskMetadata()` was not passing `newTags` to the underlying `ObsidianService`, silently dropping tag changes
- **Fixed TaskNotes projects not creating Reminders folders** — YAML values with quotes (e.g., `project: "My Project"`) kept literal quote characters, causing list creation to fail. Now strips YAML quotes during frontmatter parsing (#28)
- **Fixed auto-sync on first launch** — App was triggering a sync immediately after Reminders permission was granted, before the user completed onboarding. Now waits until onboarding is complete (#25)
- **Fixed Reset Sync State inconsistency** — The dashboard and Advanced settings had different Reset buttons with different behaviors. Both now use a confirmation dialog and perform a comprehensive reset: clears sync state mappings, sync log, debug log, and resets first-sync flag (#29, #30)

### New Features
- **Sync stop/cancel button** — Cancel a running sync at any time from the main window header or menu bar dropdown. Uses cooperative cancellation with checks at key sync points (#26)
- **Icon tooltips** — All sync status icons (created, updated, deleted, completions, metadata) now show descriptive tooltips on hover. Menu bar status dot also explains its color meaning (#31)
- **Redesigned Settings** — Split the cluttered Advanced tab into separate tabs: General, List Mappings, TaskNotes (conditional), and Advanced. TaskNotes configuration gets its own dedicated tab with organized sections for Integration, Status Mapping, Field Mapping, and List/Folder Source (#24)

### Technical Changes
- `MenuBarView` uses `@StateObject` instead of `@ObservedObject` for `UpdaterService.shared`
- `SyncManager` gains `currentSyncTask` tracking and `cancelSync()` method
- `SyncEngine` gains `_cancellationRequested` flag with `NSLock`-based thread safety and `requestCancellation()`/`isCancelled` API
- `SyncError.syncCancelled` added for clean cancellation reporting
- `TaskNotesSource.parseTaskNotesFile()` strips YAML single/double quotes from frontmatter values
- `SettingsView` split into `GeneralSettingsView`, `ListMappingsSettingsView`, `TaskNotesSettingsView`, `AdvancedSettingsView`
- New `FieldMappingRow` helper view for individual field mapping display
- Reset confirmation dialog shared between dashboard and advanced settings
- `.help()` tooltips added to all `StatBadge` and menu bar sync result icons

---

## v3.5.1 (February 2026)

### Bug Fixes
- **Auto-update now works on app launch** — The update checker was only initialized when the About window was opened. It now starts automatically when the app launches and checks every 24 hours (#23)
- **Update download works in sandboxed builds** — Replaced `Process()`-based DMG mount/install (blocked by sandbox) with browser-based download. Clicking "Download Update" opens the DMG in your browser for drag-install
- **Update notification in menu bar** — When an update is available, it now shows directly in the menu bar dropdown (no need to open the About view)
- **Fixed deprecated notification API** — Replaced removed `NSUserNotification` with modern `UNUserNotificationCenter` via `NotificationService`

---

## v3.5.0 (February 2026)

### New Features
- **Configurable field mapping for TaskNotes** — Map your YAML frontmatter field names to Remindian properties. If your TaskNotes uses custom fields (e.g., `deadline` instead of `due`, `importance` instead of `priority`), configure the mapping in Settings > Advanced > TaskNotes > Field Mapping (#19)
- **Project/context as Reminders list** — Choose which TaskNotes field determines the Reminders list/folder: `tags` (default), `project`, or `context`. Supports wikilinks (e.g., `project: [[My Project]]` → "My Project" list). Configurable in Settings > Advanced > TaskNotes > List/Folder Source (#20)
- **GoodTask tag writeback** — Tag changes in Reminders (e.g., via GoodTask's Kanban board) sync back to Obsidian `#tags`. Enable in Settings > General > Sync tag changes (#17)
- **Exclude Reminders lists** — Blacklist specific Reminders lists from sync (e.g., Groceries, Shared). Easier to manage than the whitelist when you only want to skip a few lists. Configure in Settings > Advanced > Reminders List Filtering (#21)

### Bug Fixes
- Fixed: Task completed in Obsidian (`- [x]`) was being reverted to incomplete on next sync when Reminders still showed it as incomplete. Source of truth (Obsidian) now correctly wins — Reminders is updated to match (#16)
- Fixed: Settings window too small and couldn't be resized — now resizable with scroll support in Advanced tab (#18)

### Technical Changes
- `TaskNotesFieldMapping` struct for configurable YAML field names (title, status, priority, due, scheduled, completedDate, tags, project, context)
- `SyncConfiguration` gains `taskNotesFieldMapping`, `taskNotesListField`, `excludedRemindersLists`, `enableTagWriteback` fields
- `TaskNotesSource` uses `fieldMapping` for all YAML read/write operations instead of hardcoded field names
- `TaskNotesSource` uses `listField` to determine `targetList` from project/context/tags/custom field
- `MtnCliTask` and `TaskNotesApiTask` gain `project`/`context` fields and `listField` parameter
- `stripWikilinks()` helper removes `[[` and `]]` brackets from field values
- `SyncEngine` completion sync direction fixed: when `oTask.isCompleted && !rTask.isCompleted`, sets `taskForReminders.isCompleted = true`
- `SyncEngine` filters excluded Reminders lists in both Step 2 (fetch) and Step 5 (creation)
- `MetadataChanges.newTags` enables tag writeback; `applyTagChange()` added to `ObsidianService`
- Settings window uses `minWidth`/`minHeight` with `idealWidth`/`idealHeight` for resizable layout

---

## v3.4.0 (February 2026)

### New Features
- **Custom status mapping for TaskNotes** — Configure which status values mean "completed" (e.g., `done`, `completed`, `cancelled`, `archived`, `shipped`). Also set custom status values for marking tasks complete/incomplete from Reminders. Configurable in Settings > Advanced > TaskNotes (#10)
- **Support for + prefix in list mappings** — Tasks tagged with `+Project` now map to Reminders lists just like `#tag`. Both `#` and `+` prefixes are supported (#14)

### Bug Fixes
- Fixed: List items with wikilinks (e.g., `- [[Sarah]] coming to stay`) were incorrectly parsed as tasks and created Reminders. Now only proper checkbox items (`- [ ]` / `- [x]`) are recognized (#13)

### Improvements (cherry-picked from [PR #8](https://github.com/Santofer/Remindian/pull/8) by [@tparsons9](https://github.com/tparsons9))
- **Flexible API response parsing** — HTTP API now supports wrapped responses (`{ success, data: [...] }`) and collection envelopes (`{ data: { tasks: [...] } }`), improving compatibility with different TaskNotes plugin versions
- **Better HTTP error handling** — API calls now check HTTP status codes and provide detailed error messages with response snippets
- **Smarter notification permissions** — Checks authorization status before prompting; logs detailed errors for denied or failed permission requests
- **Source/destination refresh before sync** — Ensures latest config settings (API URL, status mapping, etc.) are always used

### Technical Changes
- `SyncConfiguration` gains `taskNotesCompletedStatuses`, `taskNotesOpenStatus`, `taskNotesDoneStatus` fields
- Task checkbox detection now uses strict prefix matching (`- [ ] ` or `- [x] `) instead of loose `- [` prefix
- Tag regex updated from `#[\w-]+` to `[#+][\w-]+` to support both prefixes
- `remindersListForTag()` strips both `#` and `+` prefixes when matching
- `TaskNotesSource` uses configurable status mapping instead of hardcoded values
- `MtnCliTask.toSyncTask()` and `TaskNotesApiTask.toSyncTask()` accept `completedStatuses` parameter
- `TaskNotesApiEnvelope` and `TaskNotesApiTaskCollection` models added for flexible JSON decoding
- `NotificationService.requestPermission()` checks `getNotificationSettings` before requesting
- `SyncManager.performSync()` calls `updateSourceAndDestination()` to pick up config changes

---

## v3.3.0 (February 2026)

### New Features
- **Universal Binary (Intel + Apple Silicon)** — DMG now includes both arm64 and x86_64 architectures, fixing compatibility with Intel Macs (#7)
- **Launch at Login** — Option to automatically start Remindian when you log in (Settings > Appearance & Shortcuts)
- **Skip old completed tasks** — Configurable age limit to prevent syncing thousands of old completed tasks. Choose 7/30/90/180/365 days (#11)
- **Reminders list filtering** — Only sync specific Reminders lists (e.g., "Work, Personal") instead of all lists. Great for excluding shared lists like Groceries (#12)
- **Task link in Reminders** — Adds an `obsidian://` deep link in Reminders notes so you can jump directly to the task file (#9)

### Bug Fixes
- Fixed: DMG not working on Intel Macs — was arm64-only (#7)

### Technical Changes
- Build configuration now uses `ARCHS = $(ARCHS_STANDARD)` for universal binary output
- `SMAppService.mainApp` used for launch-at-login (macOS 13+)
- `SyncConfiguration` gains `launchAtLogin`, `maxCompletedTaskAgeDays`, `syncedRemindersLists`, `addTaskLinkToReminders` fields
- `SyncEngine` filters completed tasks by age before sync
- `SyncEngine` filters destination tasks by allowed Reminders lists
- `applyToReminder()` now optionally adds `obsidian://open` URL to notes

---

## v3.2.0 (February 2026)

### New Features
- **TaskNotes CLI integration (`mtn`)** — Sync tasks using the [mdbase-tasknotes](https://github.com/callumalpass/mdbase-tasknotes) CLI tool. Works completely standalone without Obsidian open. Install with `npm install -g mdbase-tasknotes`
- **TaskNotes integration mode picker** — Choose between CLI (mtn), Direct Files, or HTTP API in Settings
- **Auto-updater** — Checks GitHub Releases for new versions automatically (every 24 hours). Downloads, mounts DMG, replaces the app, and relaunches — all without opening a browser
- **Buy Me a Coffee** — Support the project directly from the About page

### Technical Changes
- `TaskNotesSource` now supports 3 integration modes: CLI (`mtn list --json`), file-based (direct YAML parsing), and HTTP API
- CLI mode uses `Process` to invoke `mtn` with auto-detection of the binary path
- All CLI operations: scan (`mtn list --json`), complete (`mtn complete`), update (`mtn update`), create (`mtn create`)
- File-based mode updated to match mdbase-tasknotes field names (`scheduled` instead of `start`, `completedDate`, `title` in frontmatter)
- `SyncConfiguration` gains `taskNotesIntegrationMode` field (backward compatible, defaults to `cli`)
- `UpdaterService` checks GitHub Releases API, downloads DMG, mounts with `hdiutil`, replaces app bundle, and relaunches
- About page redesigned with update status, progress bar, and Buy Me a Coffee button

---

## v3.1.0-beta (February 2026)

### New Features
- **Things 3 integration** — Sync your tasks to [Things 3](https://culturedcode.com/things/) instead of (or in addition to) Apple Reminders. Reads tasks via AppleScript, creates/updates via `things://` URL scheme
- **TaskNotes integration** — Use the [TaskNotes](https://github.com/nicolo/obsidian-tasknotes) Obsidian plugin as a task source. Parses YAML frontmatter files (one file per task) with support for status, priority, due/start dates, tags, and recurrence
- **Modular architecture** — New `TaskSource` / `TaskDestination` protocol system. The sync engine is now source/destination agnostic, making it easy to add more backends in the future
- **Source & Destination picker** — Choose your task source (Obsidian Tasks or TaskNotes) and destination (Apple Reminders or Things 3) in Settings and in the onboarding wizard
- **FileWatcher self-change filtering** — Writes made by Remindian itself no longer trigger a redundant re-sync (prevents feedback loops)
- **Safety abort** — Sync aborts automatically if the source task count drops more than 50% compared to existing mappings (protects against vault unmounted, scan failures, etc.)
- **Content-hash task IDs** — Task IDs no longer include line numbers, making them stable across line reordering in Obsidian files
- **Unit test suite** — 34 automated tests covering task parsing, deduplication, TaskNotes parsing, and configuration management

### Technical Changes
- `SyncEngine` now takes `TaskSource` and `TaskDestination` protocols instead of direct service instances
- `SyncManager` uses factory methods to create source/destination at runtime based on user settings
- `Things3Destination` handles reading (AppleScript), creating (URL scheme), updating (URL scheme + auth token), and deleting (AppleScript)
- `TaskNotesSource` parses YAML frontmatter and supports both file-based scanning and HTTP API (localhost:7117)
- `RemindersDestination` wraps EventKit behind the `TaskDestination` protocol
- `ObsidianTasksSource` wraps `ObsidianService` behind the `TaskSource` protocol
- `FileWatcherService` now maintains a `selfModifiedFiles` set with 3-second auto-expiry for change filtering
- Added `NSAppleEventsUsageDescription` to Info.plist for Things 3 AppleScript access
- Onboarding wizard expanded to 6 steps (new "Choose Your Setup" step)
- Settings view updated with Source & Destination section and conditional fields

---

## v3.0.0-beta (February 2026) — Remindian

**App renamed from Obsync to Remindian.**

### New Features
- **Due date writeback** — Changes to due dates in Reminders sync back to Obsidian (`📅`)
- **Start date writeback** — Changes to start dates in Reminders sync back to Obsidian (`🛫`)
- **Priority writeback** — Changes to priority in Reminders sync back to Obsidian (`⏫`/`🔼`/`🔽`)
- **New task writeback** — Tasks created in Reminders are appended to an Obsidian inbox file
- **Recurrence writeback** — Completing a recurring task in Reminders creates the next occurrence in Obsidian with correctly computed dates
- **FSEvents file watcher** — Real-time sync triggered by vault file changes (optional)
- **Onboarding wizard** — Guided setup on first launch with folder filtering and tag mapping configuration
- **Folder whitelist** — Optionally scan only specific vault folders instead of the entire vault
- **Cross-file deduplication** — Detects duplicate tasks across files (e.g. Inbox.md + original) and syncs only one copy
- **About page** — In-app version info, author credits, update check link
- **Config persistence fix** — Settings (exclusions, mappings, whitelist) now save correctly when modified
- **Consistent menu bar font** — All menu items use the same system font size

### Bug Fixes
- **Fixed emoji encoding corruption** — `applyDateChange()` rewritten to only replace date digits (YYYY-MM-DD), preserving original emoji bytes verbatim
- **Fixed FE0F variation selector handling** — All emoji regex patterns now include `\u{FE0F}?` to handle optional Unicode variation selectors
- **Fixed recurrence text leaking into titles** — Both emoji-based (`🔁`) and plain-text (`every month on the 1st when done`) recurrence rules are now stripped from task titles
- **Fixed recurrence writeback line-shift corruption** — Line offset tracking prevents subsequent writebacks in the same file from targeting wrong lines after a recurrence insertion
- **Fixed double completion writeback** — Guard prevents writing `[x]` to already-completed tasks
- **Fixed delete+recreate cycle** — Removed mutable fields from `generateObsidianId()`; task IDs now use `filePath + title + tags + lineNumber` only
- **Fixed duplicate deletion during migration** — `relinkedRemindersIds` tracking prevents the same reminder from being deleted by stale mappings
- **Fixed recurring task ID collision** — Added `lineNumber` to ID components to disambiguate completed + uncompleted copies
- **Fixed backup errors during bulk sync** — File-exists check before backup to skip redundant backups within the same second
- **Fixed newline handling** — Changed all `components(separatedBy: .newlines)` to `components(separatedBy: "\n")`
- **Fixed settings tab visibility** — Increased window size and made General tab scrollable
- **Fixed folder exclusion matching** — Now matches by folder name, relative path, and path prefix
- **Fixed graceful file skip** — Unreadable files (broken symlinks, permissions) are skipped with a warning instead of failing the entire sync

### Technical Changes
- Sync state version bumped to v7 (stable IDs)
- v6 → v7 migration preserves existing mappings for graceful re-linking
- Score-based re-linking in `(.none, .some)` case with title + targetList + filePath matching
- Reconnect logic in `(.some, .none)` case checks existing reminders before recreating
- Step 5 deduplication builds title index of unmatched reminders to prevent duplicates after sync state reset
- Bundle identifier changed from `com.obsync.app` to `com.remindian.app`
- Application Support folder changed from `Obsync` to `Remindian`

---

## v2.0.0 (February 2026)

### New Features
- **Completion writeback** — Marking a task complete in Reminders surgically updates the Obsidian file (`- [x]` + `✅ YYYY-MM-DD`)
- **Recurrence handling** — Completing a recurring task creates a new uncompleted task with updated dates above the completed one
- **Metadata writeback** — Due date, start date, and priority changes from Reminders written back to Obsidian (atomic, surgical edits)
- **Dry run mode** — Full sync logic executes without making changes; reports what would change
- **Automatic file backups** — Every Obsidian file backed up before modification (`~/Library/Application Support/Remindian/backups/`)
- **Audit log** — Append-only log of every file modification with before/after content
- **Sync mutex** — NSLock prevents concurrent sync operations
- **Vault path validation** — Verifies vault exists and contains `.obsidian` directory
- **Line content verification** — Safety check before writing ensures file hasn't changed externally
- **Security-scoped bookmarks** — Vault access persists across app restarts in sandbox
- **Global hotkey** — Cmd+Shift+Option+S to trigger sync from any app (Carbon RegisterEventHotKey)
- **macOS notifications** — Sync errors and status updates via UNUserNotificationCenter
- **Sync history** — Last 200 sync operations with expandable detail view
- **Tag-based list mapping** — `#tag` → Reminders list with auto-capitalization fallback
- **Custom app icons** — Light, dark, and tinted variants with automatic switching
- **Force dark mode** — Toggle to force entire app UI to dark mode
- **Hide dock icon** — Run as menu bar-only app

### Safety: Disabled Dangerous Methods
The original `updateTask()`, `addTask()`, and `deleteTask()` methods in ObsidianService used `toObsidianLine()` to reconstruct task lines, which destroyed any metadata not explicitly modeled (recurrence markers `🔁`/`🔂`, custom metadata, non-standard formatting). All three are now marked `@available(*, deprecated)` and throw `ObsidianError.unsafeWriteDisabled`.

Replaced by surgical edit methods:
- `markTaskComplete()` — Only modifies `- [ ]` → `- [x]` and appends `✅ YYYY-MM-DD`
- `markTaskIncomplete()` — Reverses the above
- `updateTaskMetadata()` — Only replaces date digits or priority emoji, preserving all surrounding content

### Content-Hash Task IDs
Replaced line-number-based IDs (`filePath:lineNumber`) with content-hash IDs (`filePath + title + tags + lineNumber`). Tasks survive reordering, and the re-linking logic handles ID format migrations gracefully.

---

## v1.0.1 (February 2026)

- Fix: `.newerWins` compile error in SyncConfiguration (changed to `.obsidianWins`)
- Fix: Menu bar icon sizing using NSImage.SymbolConfiguration(pointSize: 14)
- Fix: "Open Settings" button using proper NSWindow approach instead of broken private API

---

## v1.0.0 (February 2026)

First public release. One-way sync from Obsidian Tasks to Apple Reminders.

- Scans Obsidian vault for tasks in Tasks plugin format
- Creates/updates/deletes Apple Reminders to match
- Priority emoji mapping (⏫/🔼/🔽 → Reminders priority levels)
- Due date sync (📅 → Reminders due date)
- Start date and scheduled date stored in Reminders notes
- Excluded folders configuration
- Auto-sync on configurable timer
- Menu bar app with sync status indicator

---

## Architecture

```
SwiftUI Layer: ContentView | SettingsView | MenuBarView | SyncHistoryView | AboutView
                    |
              SyncManager  (@MainActor ObservableObject singleton)
                    |
              SyncEngine   (core sync orchestrator, NSLock mutex)
               /        \
        TaskSource       TaskDestination
        (protocol)        (protocol)
          /    \            /       \
  Obsidian   TaskNotes  Reminders  Things3
  TasksSrc   Source     Destination Destination
     |          |          |           |
  ObsidianSvc  YAML     EventKit   AppleScript
  (vault I/O)  parser   (CRUD)     + URL scheme
       |
  FileBackupService | AuditLog
```

**Technology:** Swift 5, SwiftUI, EventKit, Carbon (hotkeys), UserNotifications, AppleScript (Things 3). No external dependencies.

## Data Storage

All persistent data under `~/Library/Application Support/Remindian/`:

| File | Purpose | Limit |
|------|---------|-------|
| `config.json` | User settings | ~2 KB |
| `sync_state.json` | Task ID mappings + hashes | Grows with task count |
| `sync_log.json` | Sync history | 200 entries |
| `audit.log` | File modification trail | 5 MB (rotates) |
| `backups/` | Pre-modification file copies | 50 per file, 7 days |
| `debug.log` | Debug output | Grows (manual cleanup) |

## Key Invariants

- **Never call `toObsidianLine()` in any write path.** All Obsidian writes must be surgical.
- **Always back up before writing.** Every code path modifying an Obsidian file calls `FileBackupService.backupFile()` first.
- **Always verify line content before writing.** The `lineContentMismatch` check is a critical safety net.
- **Bump `SyncState.stateVersion`** if you change the ID generation algorithm.
- **Completion detection must not be gated by `oChanged`.** The `completionDiffers` check always runs independently.

## Known Limitations

1. Recurrence rules are preserved in Obsidian files but not mapped to native EKRecurrenceRule in Reminders
2. Only "Obsidian Wins" conflict resolution is implemented
3. `toObsidianLine()` still exists as dead code (never called in safe paths)
4. Line number-based writeback can fail if file is modified between scan and write (safety check catches this)
5. Not notarized — requires right-click → Open on first launch
6. Tags used only for list mapping; not synced to Reminders tags (EventKit limitation)
