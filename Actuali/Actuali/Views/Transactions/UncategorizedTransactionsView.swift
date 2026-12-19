import SwiftUI

/// Every transaction still needing a category, for triage (GH #26). Mirrors
/// the WebUI's "uncategorized" pseudo-account: on-budget accounts only, split
/// children included, transfers excluded unless the other side is off-budget.
/// Tapping a row opens a category picker; picking one saves immediately. The
/// `uncategorizedTapAction` setting swaps that for the full editor (GH #260).
struct UncategorizedTransactionsView: View {
    @EnvironmentObject var budgetStore: BudgetStore

    @State private var transactions: [Transaction] = []
    @State private var suggestions: [String: Category] = [:]
    @State private var searchText = ""
    @State private var loaded = false
    @State private var categorizing: Transaction?
    @State private var pickedCategoryId: String?
    @State private var editingTransaction: Transaction?
    @State private var isSelecting = false
    @State private var selectedIds: Set<String> = []
    @State private var isAdding = false
    @State private var reloadCount = 0
    @State private var asked: Set<String> = []
    @State private var reviewed: Set<String> = []
    @State private var session: ReviewSession?

    private var filteredTransactions: [Transaction] {
        if searchText.isEmpty {
            return transactions
        }
        let matcher = TransactionSearchMatcher(searchText)
        return transactions.filter { matcher.matches($0) }
    }

    private var waiting: [Transaction] {
        filteredTransactions.filter { !reviewed.contains($0.id) }
    }

    /// Gone over and left without a category: kept in sight, not asked about.
    private var settled: [Transaction] {
        filteredTransactions.filter { reviewed.contains($0.id) }
    }

    private func transactionRow(_ transaction: Transaction, showDate: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            rowButton(transaction, showDate: showDate)
            if !isSelecting, let suggestion = suggestions[transaction.id] {
                Button {
                    Task { await assignCategory(suggestion.id, to: transaction) }
                } label: {
                    CategorySuggestionLabel(category: suggestion)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("uncategorized.suggestion.\(transaction.id)")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Split children only get the categorize tap: the edit form has no
            // split support, and deleting one leg would break the parent's
            // amount.
            if transaction.parentId == nil, !isSelecting {
                Button(role: .destructive) {
                    Task {
                        await budgetStore.deleteTransaction(transaction)
                        await reload()
                    }
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                Button {
                    editingTransaction = transaction
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                .tint(.yellow)
            }
            if !isSelecting, let suggestion = suggestions[transaction.id] {
                Button {
                    Task { await assignCategory(suggestion.id, to: transaction) }
                } label: {
                    Label("Use Suggestion", systemImage: "checkmark")
                }
                .tint(.green)
                .accessibilityIdentifier("uncategorized.useSuggestion.\(transaction.id)")
            }
        }
    }

    private func rowButton(_ transaction: Transaction, showDate: Bool) -> some View {
        Button {
            if isSelecting {
                if selectedIds.remove(transaction.id) == nil {
                    selectedIds.insert(transaction.id)
                }
            } else if budgetStore.uncategorizedTapAction.opensEditor(for: transaction) {
                // Split children have no form of their own to step through.
                let ids = waiting.filter { $0.parentId == nil }.map(\.id)
                if ids.contains(transaction.id) {
                    session = ReviewSession(ids: ids, startingAt: transaction.id)
                } else {
                    editingTransaction = transaction
                }
            } else {
                pickedCategoryId = nil
                categorizing = transaction
            }
        } label: {
            HStack {
                if isSelecting {
                    Image(systemName: selectedIds.contains(transaction.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(.tint)
                }
                // Split children keep an inert dot: their cleared state follows
                // the parent's.
                TransactionRow(
                    transaction: transaction,
                    showDate: showDate,
                    onToggleCleared: transaction.parentId == nil && !isSelecting ? {
                        Task {
                            await budgetStore.toggleCleared(transaction)
                            await reload()
                        }
                    } : nil
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelecting && selectedIds.contains(transaction.id) ? .isSelected : [])
    }

    var body: some View {
        Group {
            if transactions.isEmpty, loaded {
                allReviewed
            } else {
                List {
                    if !transactions.isEmpty, filteredTransactions.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                    } else if loaded, searchText.isEmpty {
                        Section {
                            if waiting.isEmpty {
                                allReviewed
                            } else {
                                Text("Transactions waiting for review: \(waiting.count)")
                                    .font(.headline)
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                    if budgetStore.transactionDisplayMode == .groupedByDate {
                        ForEach(waiting.groupedByDate()) { group in
                            Section(group.title) {
                                ForEach(group.transactions) { transaction in
                                    transactionRow(transaction, showDate: false)
                                }
                            }
                        }
                    } else {
                        ForEach(waiting) { transaction in
                            transactionRow(transaction, showDate: true)
                        }
                    }
                    if !settled.isEmpty {
                        Section("Reviewed, No Category") {
                            ForEach(settled) { transaction in
                                transactionRow(transaction, showDate: true)
                            }
                        }
                    }
                }
            }
        }
        .readableWidth()
        .navigationTitle("Uncategorized")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search transactions")
        .toolbar {
            if !transactions.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(isSelecting ? "Done" : "Select") {
                        withAnimation { isSelecting.toggle() }
                        selectedIds.removeAll()
                    }
                    .accessibilityIdentifier("uncategorized.select")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isAdding = true
                } label: {
                    Label("Add Transaction", systemImage: "plus")
                }
                .accessibilityIdentifier("uncategorized.add")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting {
                TransactionBulkActionBar(
                    transactions: filteredTransactions, selectedIds: $selectedIds, isSelecting: $isSelecting
                )
            }
        }
        .sheet(isPresented: $isAdding, onDismiss: {
            Task { await reload() }
        }) {
            AddTransactionSheet()
                .environmentObject(budgetStore)
        }
        .task { await reload() }
        // Bulk edits and notifications logged meanwhile change the list too.
        .onChange(of: budgetStore.uncategorizedCount) {
            Task { await reload() }
        }
        .refreshable {
            await budgetStore.sync()
            await reload()
        }
        .sheet(item: $categorizing) { transaction in
            NavigationStack {
                CategoryPickerView(selectedCategoryId: $pickedCategoryId, suggestion: suggestions[transaction.id]) {
                    Task { await assignCategory(pickedCategoryId, to: transaction) }
                }
            }
        }
        .sheet(item: $session, onDismiss: {
            asked.removeAll()
            Task { await reload() }
        }) { session in
            TransactionReviewView(session: session)
                .environmentObject(budgetStore)
        }
        .sheet(item: $editingTransaction, onDismiss: {
            asked.removeAll()
            Task { await reload() }
        }) { transaction in
            AddTransactionView(editing: transaction)
                .environmentObject(budgetStore)
        }
    }

    private var allReviewed: some View {
        ContentUnavailableView {
            Label {
                Text("All Reviewed")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        } description: {
            Text("You've gone over every transaction.")
        } actions: {
            Button("Add Transaction") { isAdding = true }
                .buttonStyle(.bordered)
        }
        .accessibilityIdentifier("uncategorized.allReviewed")
    }

    private func reload() async {
        transactions = await budgetStore.fetchUncategorizedTransactions()
        loaded = true
        let budgetId = budgetStore.currentBudgetId
        ReviewedTransactions.prune(keeping: Set(transactions.map(\.id)), budgetId: budgetId)
        reviewed = ReviewedTransactions.load(budgetId: budgetId)
        await DailyReviewReminder.update(waiting: transactions.count { !reviewed.contains($0.id) })
        if transactions.isEmpty {
            isSelecting = false
        }
        reloadCount += 1
        let current = reloadCount
        let rows = transactions
        let matches = await budgetStore.categorySuggestions(for: rows)
        guard current == reloadCount else { return }
        suggestions.merge(matches) { $1 }
        // The rest are worked out one by one, newest first, as the model on
        // this device takes a moment for each. Asked once while this is open.
        for row in rows.prefix(30) where suggestions[row.id] == nil && !asked.contains(row.id) {
            let found = await budgetStore.suggestedCategory(
                payee: row.payeeName ?? "", notes: row.notes ?? "", isIncome: !row.isOutflow
            )
            guard current == reloadCount else { return }
            asked.insert(row.id)
            suggestions[row.id] = found
        }
    }

    private func assignCategory(_ categoryId: String?, to transaction: Transaction) async {
        guard let categoryId else { return }
        var updated = transaction
        updated.categoryId = categoryId
        updated.categoryName = budgetStore.categoryGroups
            .flatMap(\.categories)
            .first { $0.id == categoryId }?
            .name
        do {
            try await budgetStore.withImpactCue(for: [transaction, updated]) {
                try await budgetStore.updateTransaction(updated, original: transaction)
            }
        } catch {
            budgetStore.error = "Failed to categorize transaction: \(error.localizedDescription)"
        }
        await reload()
    }
}

#Preview {
    NavigationStack {
        UncategorizedTransactionsView()
            .environmentObject(BudgetStore.previewInstance())
    }
}
