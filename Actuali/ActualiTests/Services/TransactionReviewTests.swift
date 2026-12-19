import Foundation
import Testing
@testable import Actuali

struct TransactionReviewTests {
    @Test func decidingGoesOnThenBackToWhatWasSkipped() {
        var session = ReviewSession(ids: ["a", "b", "c", "d"], startingAt: "b")
        #expect(session.index == 1)
        #expect(session.decide())
        #expect(session.currentId == "c")
        session.goForward()
        #expect(session.currentId == "d")
        #expect(!session.canGoForward)
        #expect(session.decide())
        #expect(session.currentId == "a")
        #expect(!session.canGoBack)
        #expect(session.decide())
        #expect(session.currentId == "c")
        #expect(!session.decide())
    }

    @Test func goingBackToADecidedOneDoesNotLoseThePlace() {
        var session = ReviewSession(ids: ["a", "b", "c"], startingAt: "a")
        #expect(session.decide())
        session.goBack()
        #expect(session.currentId == "a")
        #expect(session.decide())
        #expect(session.currentId == "b")
    }

    @Test func reviewedOnesAreRememberedPerBudgetUntilCategorized() throws {
        let suite = "TransactionReviewTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for id in ["a", "b", "c"] {
            ReviewedTransactions.set(true, id: id, budgetId: "x", defaults: defaults)
        }
        ReviewedTransactions.set(false, id: "b", budgetId: "x", defaults: defaults)
        #expect(ReviewedTransactions.load(budgetId: "x", defaults: defaults) == ["a", "c"])
        #expect(ReviewedTransactions.load(budgetId: "y", defaults: defaults).isEmpty)
        ReviewedTransactions.prune(keeping: ["c", "z"], budgetId: "x", defaults: defaults)
        #expect(ReviewedTransactions.load(budgetId: "x", defaults: defaults) == ["c"])
    }
}
