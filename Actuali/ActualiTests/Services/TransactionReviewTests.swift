import Foundation
import Testing
@testable import Actuali

struct TransactionReviewTests {
    @Test func decidingGoesOnThenBackToWhatWasSkipped() {
        var session = ReviewSession(ids: ["a", "b", "c", "d"], startingAt: "b")
        #expect(session.index == 1)
        var hasMore = session.decide()
        #expect(hasMore)
        #expect(session.currentId == "c")
        session.goForward()
        #expect(session.currentId == "d")
        #expect(!session.canGoForward)
        hasMore = session.decide()
        #expect(hasMore)
        #expect(session.currentId == "a")
        #expect(!session.canGoBack)
        hasMore = session.decide()
        #expect(hasMore)
        #expect(session.currentId == "c")
        hasMore = session.decide()
        #expect(!hasMore)
    }

    @Test func goingBackToADecidedOneDoesNotLoseThePlace() {
        var session = ReviewSession(ids: ["a", "b", "c"], startingAt: "a")
        _ = session.decide()
        session.goBack()
        #expect(session.currentId == "a")
        let hasMore = session.decide()
        #expect(hasMore)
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
