import Foundation
import UserNotifications
import os

private let reviewLog = Logger(subsystem: "com.mfazz.Actuali", category: "DailyReviewReminder")

/// The daily nudge to go over what was logged and add what wasn't. One
/// repeating notification, replaced whenever the number waiting changes, so
/// it states the last count this device knew.
enum DailyReviewReminder {
    static let enabledKey = "dailyReviewEnabled"
    static let minutesKey = "dailyReviewMinutes"
    static let whenEmptyKey = "dailyReviewWhenEmpty"
    /// 21:00, as minutes after midnight.
    static let defaultMinutes = 21 * 60

    static let identifier = "com.mfazz.Actuali.dailyReview"
    static let categoryIdentifier = "DAILY_REVIEW"

    /// What to have scheduled, or nil for nothing.
    static func request(waiting count: Int, defaults: UserDefaults = .standard) -> UNNotificationRequest? {
        func flag(_ key: String) -> Bool {
            defaults.object(forKey: key) as? Bool ?? true
        }
        guard flag(enabledKey), count > 0 || flag(whenEmptyKey) else { return nil }
        let minutes = defaults.object(forKey: minutesKey) as? Int ?? defaultMinutes
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Daily Review")
        content.body = count > 0
            ? String(localized: "Transactions waiting for a category: \(count)")
            : String(localized: "Nothing is waiting. Did you pay for anything in cash today?")
        content.sound = .default
        content.categoryIdentifier = categoryIdentifier
        return UNNotificationRequest(
            identifier: identifier, content: content,
            trigger: UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: minutes / 60, minute: minutes % 60), repeats: true
            )
        )
    }

    /// Never asks for permission itself: that belongs to the settings switch.
    static func update(
        waiting count: Int, defaults: UserDefaults = .standard,
        center: any NotificationPosting = UNUserNotificationCenter.current()
    ) async {
        guard let request = request(waiting: count, defaults: defaults) else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }
        do {
            try await center.add(request)
        } catch {
            reviewLog.error("Failed to schedule the daily review: \(error.localizedDescription, privacy: .public)")
        }
    }
}
