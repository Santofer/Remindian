# App Store Connect checklist

| Field | Value |
|---|---|
| App name | Remindian |
| Primary category | Productivity |
| Secondary category (suggested) | Utilities |
| Price | Free |
| In-App Purchases | Three consumable tips (small / medium / large). Create them as Consumable, with a display name and description each; add a review screenshot of the tip screen. Not mentioned anywhere in the listing. |
| Copyright | © 2026 Amine Benboubker |
| Support URL | https://remindian.app/support/ |
| Marketing URL | https://remindian.app |
| Privacy Policy URL | https://remindian.app/privacy/ |
| Minimum macOS | 13.0 |
| Localizations | en-US (primary), fr-FR, zh-Hans |

## Age rating questionnaire
All "None" / "No": cartoon or fantasy violence, realistic violence, sexual content or nudity, profanity or crude humor, horror/fear themes, alcohol/tobacco/drugs, mature/suggestive themes, simulated gambling, medical/treatment information, contests, unrestricted web access (No), gambling (No), user-generated content (No), messaging/chat (No). Expected rating: 4+.

## Export compliance
Uses only standard HTTPS/TLS and OS-provided cryptography, no proprietary or non-standard encryption. Answer "Yes" to "uses encryption" then "exempt" (qualifies for the exemption under Category 5 Part 2 because it only calls OS crypto/TLS). Set `ITSAppUsesNonExemptEncryption` = NO in Info.plist to skip the prompt on every build. France: no declaration needed for this exempt use.

## Mac screenshots (1 to 10 per locale; JPEG or PNG, no alpha)
Accepted sizes (16:10): 1280 x 800, 1440 x 900, 2560 x 1600, 2880 x 1800.
Suggested set: menu bar popover, pinned tasks window, settings with mappings, note and Reminders side by side, sync preview. Capture one set per locale (en-US, fr-FR, zh-Hans).

## Before submission
- Remove `UpdaterService` (self-update) from the store build.
- Review notes: paste `review_notes.md`; no demo account.
- App Privacy: Data Not Collected (see `app_privacy.md`).
- Things 3 mention is one separate sentence in each description, easy to delete if Apple objects.
