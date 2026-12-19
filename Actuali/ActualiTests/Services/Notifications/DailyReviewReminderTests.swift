import Foundation
import Testing
import UserNotifications
@testable import Actuali

struct DailyReviewReminderTests {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "DailyReviewReminderTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @Test func remindsAtNineInTheEveningUnlessChanged() throws {
        try withDefaults { defaults in
            let trigger = try #require(DailyReviewReminder.request(waiting: 3, defaults: defaults)?.trigger as? UNCalendarNotificationTrigger)
            #expect(trigger.repeats)
            #expect(trigger.dateComponents.hour == 21)
            #expect(trigger.dateComponents.minute == 0)

            defaults.set(7 * 60 + 45, forKey: DailyReviewReminder.minutesKey)
            let moved = try #require(DailyReviewReminder.request(waiting: 3, defaults: defaults)?.trigger as? UNCalendarNotificationTrigger)
            #expect(moved.dateComponents.hour == 7)
            #expect(moved.dateComponents.minute == 45)
        }
    }

    @Test func bothSwitchesAreHonored() throws {
        try withDefaults { defaults in
            let waiting = DailyReviewReminder.request(waiting: 3, defaults: defaults)?.content.body
            let empty = DailyReviewReminder.request(waiting: 0, defaults: defaults)?.content.body
            #expect(waiting?.contains("3") == true)
            #expect(empty != nil)
            #expect(empty != waiting)

            defaults.set(false, forKey: DailyReviewReminder.whenEmptyKey)
            #expect(DailyReviewReminder.request(waiting: 0, defaults: defaults) == nil)
            #expect(DailyReviewReminder.request(waiting: 3, defaults: defaults) != nil)

            defaults.set(false, forKey: DailyReviewReminder.enabledKey)
            #expect(DailyReviewReminder.request(waiting: 3, defaults: defaults) == nil)
        }
    }

    @Test func tappingItOpensWhatIsWaiting() {
        #expect(NotificationRouter.route(categoryIdentifier: DailyReviewReminder.categoryIdentifier, userInfo: [:]) == .uncategorized)
    }
}
