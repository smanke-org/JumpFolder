import Foundation

/// How many times a day JumpFolder took a dialog to a folder, for HabitLens's heatmap.
/// Only the number per day is kept (never which folders), for the last 400 days.
@MainActor
enum JumpCounts {
    private static let key = "jumpsPerDay"

    static func perDay() -> [String: Int] {
        AppSettings.store.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    static func recordJump(_ date: Date = .now) {
        var days = HabitRecord.trimmed(perDay())
        days[dayKey(date), default: 0] += 1
        AppSettings.store.set(days, forKey: key)
        HabitPublisher.shared.countsDidChange()
    }

    private static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
