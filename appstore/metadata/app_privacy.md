# App Privacy questionnaire (App Store Connect)

**Answer: "No, we do not collect data from this app" — the label will read "Data Not Collected".**

Reasoning:
1. Checked every `URLSession` / `URL(string:)` use in `Obsync/`: the only hosts are the user-chosen services (Todoist, TickTick, Asana, Linear APIs, TickTick OAuth), a user-entered TaskNotes API URL, and `api.github.com` in `UpdaterService.swift`. None is a server of ours; the developer receives nothing.
2. No analytics, crash-reporting, advertising or attribution SDK; no account system; no identifiers, usage data or diagnostics are sent to the developer.
3. Notes and tasks are processed on device. They leave the Mac only for the destination the user connects, using the user's own token; that is the user's relationship with that service, not collection by us (data is not retained by the developer or sent to us).
4. Tracking: No. Third-party SDKs: none.
5. IMPORTANT, action needed before submission: `UpdaterService` checks GitHub Releases at launch and every 24 h and opens a DMG download. It is not disabled in a store build. It must be compiled out of the Mac App Store build (guideline 2.4.5: apps must not self-update or download outside the store). Once removed, the app has no network traffic at all with Reminders as destination. Even if left, it sends no user data, so the questionnaire answer would not change.

In-app purchases (tips) are handled by Apple and give the developer no personal data.
