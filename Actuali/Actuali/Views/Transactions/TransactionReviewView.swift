import SwiftUI

/// What the edit form needs to be one step of a review.
struct TransactionReviewStep {
    enum Move {
        case back, forward
        /// Ticked: done with, category or not.
        case approve
        /// Crossed: left as it was, to come back to.
        case postpone
    }

    let position: Int
    let count: Int
    let canGoBack: Bool
    let canGoForward: Bool
    let move: (Move) -> Void
}

/// The transactions waiting for review one after another, each in the full
/// edit form.
struct TransactionReviewView: View {
    @EnvironmentObject private var budgetStore: BudgetStore
    @Environment(\.dismiss) private var dismiss
    @State var session: ReviewSession
    @State private var current: Transaction?

    var body: some View {
        Group {
            if let current {
                AddTransactionView(editing: current, review: TransactionReviewStep(
                    position: session.index + 1, count: session.ids.count,
                    canGoBack: session.canGoBack, canGoForward: session.canGoForward, move: move
                ))
                .id(current.id)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: session.currentId) { await load() }
    }

    private func move(_ move: TransactionReviewStep.Move) {
        guard let id = session.currentId else { return }
        switch move {
        case .back:
            session.goBack()
        case .forward:
            session.goForward()
        case .approve, .postpone:
            ReviewedTransactions.set(move == .approve, id: id, budgetId: budgetStore.currentBudgetId)
            if !session.decide() {
                dismiss()
            }
        }
    }

    /// Read afresh, as going back has to show what was just saved.
    private func load() async {
        guard let id = session.currentId else { return }
        let transaction = try? await budgetStore.databaseForLogger?.fetchTransaction(id: id)
        guard !Task.isCancelled else { return }
        // Deleted, or paired into a transfer by the other bank's report.
        guard let transaction, transaction.transferId == nil else {
            if !session.decide() {
                dismiss()
            }
            return
        }
        current = transaction
    }
}
