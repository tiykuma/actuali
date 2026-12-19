import Foundation

/// Uncategorized transactions the user went over and left that way, so the
/// daily review stops asking about them. Only on this device: a budget has no
/// place for it.
enum ReviewedTransactions {
    private static func key(_ budgetId: String) -> String {
        "reviewedTransactions.\(budgetId)"
    }

    static func load(budgetId: String?, defaults: UserDefaults = .standard) -> Set<String> {
        guard let budgetId else { return [] }
        return Set(defaults.stringArray(forKey: key(budgetId)) ?? [])
    }

    static func set(_ isReviewed: Bool, id: String, budgetId: String?, defaults: UserDefaults = .standard) {
        guard let budgetId else { return }
        var ids = load(budgetId: budgetId, defaults: defaults)
        if isReviewed {
            ids.insert(id)
        } else {
            ids.remove(id)
        }
        defaults.set(ids.sorted(), forKey: key(budgetId))
    }

    /// Forgets those that have a category or are gone.
    static func prune(keeping uncategorized: Set<String>, budgetId: String?, defaults: UserDefaults = .standard) {
        guard let budgetId else { return }
        let ids = load(budgetId: budgetId, defaults: defaults)
        let kept = ids.intersection(uncategorized)
        if kept != ids {
            defaults.set(kept.sorted(), forKey: key(budgetId))
        }
    }
}

/// One pass over the transactions waiting for review, in list order.
struct ReviewSession: Identifiable, Equatable {
    let id = UUID()
    let ids: [String]
    private(set) var index: Int
    /// Ticked or put off during this pass.
    private var decided: Set<String> = []

    init(ids: [String], startingAt id: String) {
        self.ids = ids
        index = ids.firstIndex(of: id) ?? 0
    }

    var currentId: String? {
        ids.indices.contains(index) ? ids[index] : nil
    }

    var canGoBack: Bool {
        index > 0
    }

    var canGoForward: Bool {
        index < ids.count - 1
    }

    mutating func goBack() {
        index -= canGoBack ? 1 : 0
    }

    mutating func goForward() {
        index += canGoForward ? 1 : 0
    }

    /// Goes on to the next one not decided yet, then to any skipped before
    /// it. False when none is left.
    mutating func decide() -> Bool {
        if let currentId {
            decided.insert(currentId)
        }
        let order = Array(ids.indices.dropFirst(index + 1)) + Array(ids.indices.prefix(index))
        guard let next = order.first(where: { !decided.contains(ids[$0]) }) else { return false }
        index = next
        return true
    }
}

extension BudgetStore {
    /// How many uncategorized transactions nobody has gone over yet.
    func waitingReviewCount() async -> Int {
        let reviewed = ReviewedTransactions.load(budgetId: currentBudgetId)
        guard !reviewed.isEmpty else { return uncategorizedCount }
        let ids = await fetchUncategorizedTransactions().map(\.id)
        return ids.count { !reviewed.contains($0) }
    }
}
