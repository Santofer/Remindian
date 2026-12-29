import Foundation
import EventKit

/// Bidirectional converter between Obsidian Tasks recurrence rule strings and
/// `EKRecurrenceRule` (the native Apple Reminders recurrence model).
///
/// Obsidian Tasks plugin grammar we handle:
///   - `🔁 every day`                            → daily, interval 1
///   - `🔁 every N days`                         → daily, interval N
///   - `🔁 every week`                           → weekly, interval 1
///   - `🔁 every N weeks`                        → weekly, interval N
///   - `🔁 every month`                          → monthly, interval 1
///   - `🔁 every N months`                       → monthly, interval N
///   - `🔁 every month on the Nth`               → monthly, interval 1, daysOfTheMonth=[N]
///   - `🔁 every year`                           → yearly, interval 1
///   - `🔁 every N years`                        → yearly, interval N
///
/// The emoji prefix (🔁 or 🔂, optionally followed by the FE0F variation
/// selector) is optional. A `when done` suffix is preserved on format but
/// does not affect the EKRecurrenceRule (Apple has no equivalent — it always
/// rolls from the completion date).
///
/// Unparseable rules return `nil` on `parse(...)` so the caller can fall back
/// to the text-only completion-driven model rather than producing a bogus
/// EKRecurrenceRule. See #57 Phase B.
enum RecurrenceConverter {

    // MARK: - Parse: Obsidian string → EKRecurrenceRule

    /// Parse an Obsidian Tasks recurrence rule string. Returns `nil` for
    /// grammars we don't handle yet (callers should keep their text copy
    /// and continue with the Phase-A completion-driven flow).
    static func parse(ruleText: String) -> EKRecurrenceRule? {
        let normalized = normalize(ruleText)
        guard !normalized.isEmpty else { return nil }

        // Extract leading "every [N] <unit>" pattern. The rest of the line may
        // carry extra info (e.g. "on the 15th") that we handle below.
        let regex = try? NSRegularExpression(
            pattern: #"^every\s+(?:(\d+)\s+)?(day|days|week|weeks|month|months|year|years)\b(.*)$"#,
            options: [.caseInsensitive]
        )
        guard let regex = regex else { return nil }
        let range = NSRange(normalized.startIndex..., in: normalized)
        guard let match = regex.firstMatch(in: normalized, options: [], range: range),
              match.numberOfRanges >= 4 else {
            return nil
        }

        let interval: Int = {
            guard let intervalRange = Range(match.range(at: 1), in: normalized),
                  let n = Int(normalized[intervalRange]) else { return 1 }
            return max(1, n)
        }()

        guard let unitRange = Range(match.range(at: 2), in: normalized) else { return nil }
        let unit = String(normalized[unitRange]).lowercased()
        let tail = Range(match.range(at: 3), in: normalized)
            .map { String(normalized[$0]) } ?? ""

        let frequency: EKRecurrenceFrequency
        switch unit {
        case "day", "days":     frequency = .daily
        case "week", "weeks":   frequency = .weekly
        case "month", "months": frequency = .monthly
        case "year", "years":   frequency = .yearly
        default: return nil
        }

        // Parse tail modifiers (currently: "on the Nth" for monthly).
        // NSNumber instances are what EKRecurrenceRule expects.
        var daysOfTheMonth: [NSNumber]? = nil
        if frequency == .monthly {
            if let dom = parseDayOfMonth(from: tail) {
                daysOfTheMonth = [NSNumber(value: dom)]
            }
        }

        return EKRecurrenceRule(
            recurrenceWith: frequency,
            interval: interval,
            daysOfTheWeek: nil,
            daysOfTheMonth: daysOfTheMonth,
            monthsOfTheYear: nil,
            weeksOfTheYear: nil,
            daysOfTheYear: nil,
            setPositions: nil,
            end: nil
        )
    }

    // MARK: - Format: EKRecurrenceRule → Obsidian string

    /// Generate an Obsidian-style rule string from an `EKRecurrenceRule`.
    /// Returns a canonical form prefixed with 🔁 so round-trips are stable.
    /// Returns `nil` for shapes we can't express in the plugin's grammar
    /// (e.g. set positions, complex byday rules).
    static func format(rule: EKRecurrenceRule) -> String? {
        let interval = max(1, rule.interval)

        switch rule.frequency {
        case .daily:
            return "🔁 " + (interval == 1 ? "every day" : "every \(interval) days")

        case .weekly:
            // We don't yet serialize daysOfTheWeek — if set, fall back to generic
            // "every N weeks" text. The plugin will still keep the rule on screen
            // via our verbatim text preservation in Phase A.
            return "🔁 " + (interval == 1 ? "every week" : "every \(interval) weeks")

        case .monthly:
            if let days = rule.daysOfTheMonth, let first = days.first, interval == 1 {
                return "🔁 every month on the \(ordinal(first.intValue))"
            }
            return "🔁 " + (interval == 1 ? "every month" : "every \(interval) months")

        case .yearly:
            return "🔁 " + (interval == 1 ? "every year" : "every \(interval) years")

        @unknown default:
            return nil
        }
    }

    // MARK: - Equality helpers

    /// Compare two Obsidian rule strings semantically (after normalization
    /// + parse + reformat). Used by the re-linking logic to match a reminder
    /// to its Obsidian twin when the IDs don't line up yet.
    static func rulesAreEquivalent(_ a: String?, _ b: String?) -> Bool {
        let na = a.map(normalize) ?? ""
        let nb = b.map(normalize) ?? ""
        if na.isEmpty && nb.isEmpty { return true }
        if na == nb { return true }
        guard let ra = parse(ruleText: na), let rb = parse(ruleText: nb) else {
            return false
        }
        return ra.frequency == rb.frequency
            && ra.interval == rb.interval
            && (ra.daysOfTheMonth ?? []) == (rb.daysOfTheMonth ?? [])
    }

    // MARK: - Private helpers

    /// Strip emoji prefix + FE0F variation selector + "when done" suffix.
    /// Collapse whitespace so regex matching is predictable.
    private static func normalize(_ raw: String) -> String {
        var s = raw
        // Strip 🔁/🔂 optionally followed by FE0F.
        s = s.replacingOccurrences(of: "🔁\u{FE0F}", with: "")
        s = s.replacingOccurrences(of: "🔂\u{FE0F}", with: "")
        s = s.replacingOccurrences(of: "🔁", with: "")
        s = s.replacingOccurrences(of: "🔂", with: "")
        // Strip "when done" — we don't have an EKRecurrenceRule field for it,
        // and Apple always rolls from the completion date anyway.
        if let whenRange = s.range(of: "when done", options: [.caseInsensitive]) {
            s.removeSubrange(whenRange)
        }
        // Collapse whitespace.
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.contains("  ") {
            s = s.replacingOccurrences(of: "  ", with: " ")
        }
        return s.lowercased()
    }

    /// Extract the day-of-month number from strings like "on the 15th" or
    /// "on the 1st". Returns `nil` if no match.
    private static func parseDayOfMonth(from text: String) -> Int? {
        guard let regex = try? NSRegularExpression(
            pattern: #"\bon\s+the\s+(\d+)(?:st|nd|rd|th)?\b"#,
            options: [.caseInsensitive]
        ) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2,
              let dayRange = Range(match.range(at: 1), in: text),
              let day = Int(text[dayRange]) else { return nil }
        guard (1...31).contains(day) else { return nil }
        return day
    }

    /// Render an ordinal suffix: 1 → "1st", 2 → "2nd", 3 → "3rd", 4 → "4th"…
    /// 11/12/13 all get "th".
    private static func ordinal(_ n: Int) -> String {
        let mod100 = n % 100
        if (11...13).contains(mod100) { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }
}

// MARK: - RepeatRule

/// A complete repeat rule, for sources that store real RRULEs (TaskNotes).
///
/// The Obsidian Tasks text above can only say "every N units", so weekdays, "last
/// Friday" and end dates get lost in it. This keeps them, in both directions.
///
/// Rules that Reminders accepts but then ends after one occurrence are not
/// `isNative`: they go out as one-off reminders and Remindian moves them on.
/// Anything else it can't hold exactly is refused (nil) instead of approximated:
/// repeating on the wrong days is worse than not repeating.
struct RepeatRule: Equatable, Codable {
    enum Frequency: String, Codable {
        case daily = "DAILY", weekly = "WEEKLY", monthly = "MONTHLY", yearly = "YEARLY"
    }
    /// `nth` 0 = every such weekday; 2 = the 2nd; -1 = the last. `day` 1 = Sunday.
    struct Weekday: Equatable, Hashable, Codable {
        var nth = 0
        var day: Int
    }

    private(set) var frequency: Frequency
    private(set) var interval = 1
    private(set) var weekdays: [Weekday] = []
    private(set) var monthDays: [Int] = []   // -1 = last day of the month
    private(set) var months: [Int] = []
    private(set) var positions: [Int] = []   // BYSETPOS
    private(set) var weeks: [Int] = []       // BYWEEKNO, ISO weeks
    /// Last day it can fall on, `yyyyMMdd`.
    private(set) var lastDay: String?

    private static let codes = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]
    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    // MARK: RRULE

    /// Parse TaskNotes' `DTSTART:20270110;FREQ=MONTHLY;BYDAY=2SA;COUNT=6`.
    ///
    /// - `COUNT` becomes the date of the final occurrence, counted from DTSTART.
    ///   Handing Reminders a count would restart it at every sync.
    /// - `UNTIL` is read as a day, which is how TaskNotes treats it.
    init?(rrule raw: String, fromCompletion: Bool = false) {
        var parts: [String: String] = [:]
        var start: Date?
        for piece in raw.uppercased().components(separatedBy: CharacterSet(charactersIn: ";\n")) {
            var p = piece.trimmingCharacters(in: .whitespaces)
            if p.hasPrefix("RRULE:") { p = String(p.dropFirst(6)) }
            if p.isEmpty { continue }
            if p.hasPrefix("DTSTART") {
                start = p.components(separatedBy: CharacterSet(charactersIn: ":=")).last.flatMap { Self.date(String($0.prefix(8))) }
                continue
            }
            let kv = p.components(separatedBy: "=")
            guard kv.count == 2, parts[kv[0]] == nil else { return nil }
            parts[kv[0]] = kv[1]
        }
        guard let f = parts.removeValue(forKey: "FREQ").flatMap(Frequency.init(rawValue:)),
              let n = Int(parts.removeValue(forKey: "INTERVAL") ?? "1"), n > 0 else { return nil }
        frequency = f
        interval = n
        let weekStart = parts.removeValue(forKey: "WKST") ?? "MO"

        func numbers(_ key: String, _ valid: ClosedRange<Int>) -> [Int]? {
            guard let text = parts.removeValue(forKey: key) else { return [] }
            let items = text.components(separatedBy: ",").map { Int($0) }
            guard !items.isEmpty, items.allSatisfy({ $0.map { $0 != 0 && valid.contains($0) } ?? false }) else { return nil }
            return items.compactMap { $0 }
        }
        guard let md = numbers("BYMONTHDAY", -31...31), let mo = numbers("BYMONTH", 1...12),
              let sp = numbers("BYSETPOS", -366...366), let wn = numbers("BYWEEKNO", 1...53) else { return nil }
        monthDays = md; months = mo; positions = sp; weeks = wn
        if let text = parts.removeValue(forKey: "BYDAY") {
            for item in text.components(separatedBy: ",") {
                guard let i = Self.codes.firstIndex(of: String(item.suffix(2))) else { return nil }
                let prefix = String(item.dropLast(2))
                guard let nth = prefix.isEmpty ? 0 : Int(prefix), abs(nth) <= 53, prefix.isEmpty || nth != 0 else { return nil }
                weekdays.append(Weekday(nth: nth, day: i + 1))
            }
        }
        let until = parts.removeValue(forKey: "UNTIL")
        let count = parts.removeValue(forKey: "COUNT")
        guard parts.isEmpty, until == nil || count == nil, normalize() else { return nil }
        if frequency == .weekly, interval > 1, weekdays.count > 1, weekStart != "MO" { return nil }

        // "Monthly" from the 31st skips short months in an RRULE, but Reminders
        // clamps to the 28th and then stays there. Name the day, so both agree.
        if !fromCompletion, let start = start, weekdays.isEmpty, monthDays.isEmpty, weeks.isEmpty,
           frequency == .monthly || frequency == .yearly {
            let c = Self.calendar.dateComponents([.month, .day], from: start)
            if c.day! > 28 {
                monthDays = [c.day!]
                if frequency == .yearly, months.isEmpty { months = [c.month!] }
            }
        }

        if let until = until {
            guard Self.date(String(until.prefix(8))) != nil else { return nil }
            lastDay = String(until.prefix(8))
        } else if let count = count {
            // Counting from completion has no fixed last date.
            guard !fromCompletion, let n = Int(count), n > 0, let start = start,
                  let last = occurrence(n, start: start) else { return nil }
            lastDay = Self.text(last)
        }
    }

    /// The RRULE, without DTSTART.
    var rrule: String {
        var s = "FREQ=\(frequency.rawValue)"
        func list(_ key: String, _ v: [String]) { if !v.isEmpty { s += ";\(key)=" + v.joined(separator: ",") } }
        if interval > 1 { s += ";INTERVAL=\(interval)" }
        list("BYMONTH", months.map(String.init))
        list("BYWEEKNO", weeks.map(String.init))
        list("BYMONTHDAY", monthDays.map(String.init))
        list("BYDAY", weekdays.map { ($0.nth == 0 ? "" : String($0.nth)) + Self.codes[$0.day - 1] })
        list("BYSETPOS", positions.map(String.init))
        if let lastDay = lastDay { s += ";UNTIL=\(lastDay)" }
        return s
    }

    /// What TaskNotes stores: the rule plus the day it starts.
    func taskNotesValue(start: Date) -> String { "DTSTART:\(Self.text(start));\(rrule)" }

    // MARK: EventKit

    /// Whether Reminders repeats this by itself. Checked on macOS 15.7: a week
    /// number, or "the 20th Monday of the year", is accepted and then ends after
    /// the first check-off.
    var isNative: Bool { weeks.isEmpty && !(frequency == .yearly && months.isEmpty && !weekdays.isEmpty) }

    init?(rule: EKRecurrenceRule, due: Date?) {
        guard (rule.daysOfTheYear ?? []).isEmpty, (rule.weeksOfTheYear ?? []).isEmpty else { return nil }
        switch rule.frequency {
        case .daily: frequency = .daily
        case .weekly: frequency = .weekly
        case .monthly: frequency = .monthly
        case .yearly: frequency = .yearly
        @unknown default: return nil
        }
        interval = max(1, rule.interval)
        weekdays = (rule.daysOfTheWeek ?? []).map { Weekday(nth: $0.weekNumber, day: $0.dayOfTheWeek.rawValue) }
        monthDays = (rule.daysOfTheMonth ?? []).map(\.intValue)
        months = (rule.monthsOfTheYear ?? []).map(\.intValue)
        positions = (rule.setPositions ?? []).map(\.intValue)
        guard normalize() else { return nil }
        if let end = rule.recurrenceEnd {
            if let date = end.endDate {
                lastDay = Self.text(date)
            } else {
                guard let due = due, let last = occurrence(end.occurrenceCount, start: due) else { return nil }
                lastDay = Self.text(last)
            }
        }
    }

    var eventKitRule: EKRecurrenceRule {
        func n(_ v: [Int]) -> [NSNumber]? { v.isEmpty ? nil : v.map { NSNumber(value: $0) } }
        // The last second of the last day, so an occurrence at any time on it counts.
        let end = lastDay.flatMap(Self.date)
            .flatMap { Self.calendar.date(byAdding: .day, value: 1, to: $0) }
            .map { EKRecurrenceEnd(end: $0.addingTimeInterval(-1)) }
        let f: EKRecurrenceFrequency = [.daily: .daily, .weekly: .weekly, .monthly: .monthly, .yearly: .yearly][frequency]!
        return EKRecurrenceRule(
            recurrenceWith: f, interval: interval,
            daysOfTheWeek: weekdays.isEmpty ? nil : weekdays.map {
                let day = EKWeekday(rawValue: $0.day)!
                return $0.nth == 0 ? EKRecurrenceDayOfWeek(day) : EKRecurrenceDayOfWeek(day, weekNumber: $0.nth)
            },
            daysOfTheMonth: n(monthDays), monthsOfTheYear: n(months),
            weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: n(positions), end: end)
    }

    // MARK: Text

    /// For display and change detection. Plain rules read exactly like the
    /// Obsidian Tasks text, so they compare equal to what older versions stored.
    var text: String {
        let unit = [Frequency.daily: "day", .weekly: "week", .monthly: "month", .yearly: "year"][frequency]!
        var s = "🔁 " + (interval == 1 ? "every \(unit)" : "every \(interval) \(unit)s")
        let symbols = Self.calendar.weekdaySymbols, monthNames = Self.calendar.monthSymbols
        func ordinal(_ n: Int) -> String {
            if n == -1 { return "last" }
            let a = abs(n), suffix = (11...13).contains(a % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][a % 10] ?? "th"
            return "\(a)\(suffix)" + (n < 0 ? " to last" : "")
        }
        if !months.isEmpty { s += " in " + months.map { monthNames[$0 - 1] }.joined(separator: ", ") }
        if !weeks.isEmpty { s += " in week " + weeks.map(String.init).joined(separator: ", ") }
        if !positions.isEmpty { s += " on the " + positions.map(ordinal).joined(separator: ", ") + " of" }
        if !monthDays.isEmpty { s += " on the " + monthDays.map { ordinal($0) + ($0 < 0 ? " day" : "") }.joined(separator: ", ") }
        if !weekdays.isEmpty {
            s += " on " + weekdays.map { ($0.nth == 0 ? "" : "the \(ordinal($0.nth)) ") + symbols[$0.day - 1] }.joined(separator: ", ")
        }
        if let d = lastDay { s += " until \(d.prefix(4))-\(d.dropFirst(4).prefix(2))-\(d.suffix(2))" }
        return s
    }

    // MARK: Comparing

    /// Same repeat, given the due date. Reminders' own "Weekly" on a Sunday task
    /// and `BYDAY=SU` mean the same thing.
    func isEquivalent(to other: RepeatRule, due: Date?) -> Bool { folded(due) == other.folded(due) }

    private func folded(_ due: Date?) -> RepeatRule {
        guard let due = due, positions.isEmpty, weeks.isEmpty else { return self }
        let c = Self.calendar.dateComponents([.weekday, .day, .month], from: due)
        var r = self
        switch frequency {
        case .daily: break
        case .weekly: if weekdays == [Weekday(day: c.weekday!)] { r.weekdays = [] }
        case .monthly: if months.isEmpty, monthDays == [c.day!] { r.monthDays = [] }
        case .yearly:
            if weekdays.isEmpty, months.isEmpty || months == [c.month!], monthDays.isEmpty || monthDays == [c.day!] {
                r.months = []; r.monthDays = []
            }
        }
        return r
    }

    // MARK: Dates

    func isOver(after due: Date) -> Bool { lastDay.map { Self.text(due) > $0 } ?? false }

    /// The first occurrence after `start`, itself taken as one.
    func next(after start: Date) -> Date? {
        let day = Self.calendar.startOfDay(for: start)
        return days(from: day).first { $0 > day && occurs(on: $0, start: day) }.flatMap { isOver(after: $0) ? nil : $0 }
    }

    private func occurrence(_ n: Int, start: Date) -> Date? {
        let day = Self.calendar.startOfDay(for: start)
        var seen = 0
        for d in days(from: day) where occurs(on: d, start: day) {
            seen += 1
            if seen == n { return d }
        }
        return nil
    }

    private func days(from start: Date) -> LazyMapSequence<ClosedRange<Int>, Date> {
        let cal = Self.calendar
        return (0...36_525).lazy.map { cal.date(byAdding: .day, value: $0, to: start)! }  // a century
    }

    private func occurs(on date: Date, start: Date) -> Bool {
        let cal = Self.calendar
        let d = cal.dateComponents([.year, .month, .day, .weekday], from: date)
        let s = cal.dateComponents([.year, .month, .day, .weekday], from: start)
        let elapsed = cal.dateComponents([.day], from: start, to: date).day!
        switch frequency {
        case .daily:
            return elapsed % interval == 0 && (weekdays.isEmpty || weekdays.contains { $0.day == d.weekday })
        case .weekly:
            let weeks = (elapsed + (s.weekday! + 5) % 7) / 7   // weeks start on Monday
            guard weeks % interval == 0 else { return false }
            return weekdays.isEmpty ? d.weekday == s.weekday : weekdays.contains { $0.day == d.weekday }
        case .monthly:
            guard ((d.year! - s.year!) * 12 + d.month! - s.month!) % interval == 0,
                  months.isEmpty || months.contains(d.month!) else { return false }
        case .yearly where !weeks.isEmpty:
            var iso = Calendar(identifier: .iso8601)
            iso.timeZone = cal.timeZone
            let w = iso.dateComponents([.weekOfYear, .yearForWeekOfYear], from: date)
            let first = iso.component(.yearForWeekOfYear, from: start)
            return (w.yearForWeekOfYear! - first) % interval == 0 && weeks.contains(w.weekOfYear!)
                && (weekdays.isEmpty ? d.weekday == s.weekday : weekdays.contains { $0.day == d.weekday })
        case .yearly where months.isEmpty && !weekdays.isEmpty:
            guard (d.year! - s.year!) % interval == 0 else { return false }
            let n = cal.ordinality(of: .day, in: .year, for: date)!, length = cal.range(of: .day, in: .year, for: date)!.count
            return weekdays.contains {
                $0.day == d.weekday && ($0.nth == 0 || $0.nth == (n - 1) / 7 + 1 || $0.nth == -((length - n) / 7 + 1))
            }
        case .yearly:
            guard (d.year! - s.year!) % interval == 0,
                  months.isEmpty ? d.month == s.month : months.contains(d.month!) else { return false }
        }
        let length = cal.range(of: .day, in: .month, for: date)!.count
        func matches(_ day: Int) -> Bool {
            if !monthDays.isEmpty, !monthDays.contains(day), !monthDays.contains(day - length - 1) { return false }
            if weekdays.isEmpty { return !monthDays.isEmpty || day == s.day! }
            let weekday = ((d.weekday! - 1 + day - d.day!) % 7 + 7) % 7 + 1
            return weekdays.contains {
                $0.day == weekday && ($0.nth == 0 || $0.nth == (day - 1) / 7 + 1 || $0.nth == -((length - day) / 7 + 1))
            }
        }
        guard matches(d.day!) else { return false }
        if positions.isEmpty { return true }
        let all = (1...length).filter(matches)
        let i = all.firstIndex(of: d.day!)!
        return positions.contains(i + 1) || positions.contains(i - all.count)
    }

    // MARK: Helpers

    /// Put equal rules in one form, and refuse combinations that Reminders
    /// doesn't hold or that mean something else there.
    private mutating func normalize() -> Bool {
        months = Set(months).sorted()
        monthDays = Set(monthDays).sorted()
        positions = Set(positions).sorted()
        weekdays = Set(weekdays).sorted { ($0.day, $0.nth) < ($1.day, $1.nth) }

        weeks = Set(weeks).sorted()
        if frequency == .daily, !weekdays.isEmpty, interval == 1 {   // "every weekday"
            frequency = .weekly
        }
        // YEARLY;BYMONTHDAY=9 without a month means the 9th of every month.
        if frequency == .yearly, months.isEmpty, !monthDays.isEmpty {
            guard interval == 1, weeks.isEmpty else { return false }
            frequency = .monthly
        }
        if weekdays.count == 1, weekdays[0].nth == 0, positions.count == 1, abs(positions[0]) <= 5 {
            weekdays[0].nth = positions[0]
            positions = []
        }
        // "Friday the 13th" is fine; picking the nth of those is not.
        if !weekdays.isEmpty, !monthDays.isEmpty, !positions.isEmpty || weekdays.contains(where: { $0.nth != 0 }) { return false }
        if !weeks.isEmpty {
            return frequency == .yearly && months.isEmpty && monthDays.isEmpty && positions.isEmpty && weekdays.allSatisfy { $0.nth == 0 }
        }
        // The 20th Monday only exists in a year, the 6th not even in a month.
        if !(frequency == .yearly && months.isEmpty), weekdays.contains(where: { abs($0.nth) > 5 }) { return false }
        if !positions.isEmpty, weekdays.isEmpty && monthDays.isEmpty { return false }
        switch frequency {
        case .daily: return months.isEmpty && monthDays.isEmpty && positions.isEmpty && weekdays.allSatisfy { $0.nth == 0 }
        case .weekly: return months.isEmpty && monthDays.isEmpty && positions.isEmpty && weekdays.allSatisfy { $0.nth == 0 }
        case .monthly: return months.isEmpty || interval == 1
        case .yearly: return positions.isEmpty || months.count == 1
        }
    }

    private static func text(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year!, c.month!, c.day!)
    }

    private static func date(_ text: String) -> Date? {
        guard text.count == 8, let n = Int(text) else { return nil }
        let c = DateComponents(year: n / 10_000, month: n / 100 % 100, day: n % 100)
        guard let d = calendar.date(from: c), Self.text(d) == text else { return nil }
        return d
    }
}
