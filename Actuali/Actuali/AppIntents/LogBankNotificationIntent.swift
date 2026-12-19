import AppIntents
import CryptoKit
import Foundation

/// Logs a bank or e-wallet notification straight to one account. Made for
/// iOS 27's "When I receive a notification" automation, one per banking app,
/// so it stays silent when the notification isn't a completed transaction.
struct LogBankNotificationIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Bank Notification"
    static let description = IntentDescription(
        LocalizedStringResource("Log a completed payment or transfer from the text of a Vietnamese bank or e-wallet notification. Codes, offers and failed payments are ignored."),
        categoryName: LocalizedStringResource("Transactions")
    )
    static let openAppWhenRun = false

    @Parameter(title: LocalizedStringResource("Notification Text"))
    var text: String

    /// Empty means the account of the Bank Notifications rule that reads it.
    @Parameter(title: LocalizedStringResource("Account"))
    var account: AccountEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Log bank notification \(\.$text) to \(\.$account)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = BudgetStore.shared
        await store.ensureBudgetReady()
        let rules = BankRule.load(budgetId: store.currentBudgetId)
        let match = BankRule.match(text, in: rules)
        // Without a rule, only a shortcut that names its account may guess.
        guard let found = match?.found ?? (account == nil ? nil : BankNotificationParser.parse(text)),
              let own = account?.id ?? match?.rule.accountId else {
            UnreadNotifications.add(text)
            return .result()
        }
        let key = RecentNotifications.key(for: text, accountId: own)
        // A text with a date also has the time and balance, so it can't recur.
        guard RecentNotifications.claim(key, within: found.date == nil ? 30 : RecentNotifications.longestWindow) else {
            return .result()
        }
        do {
            try await RecentNotifications.inTurn {
                try await log(found, own: own, categoryId: match?.rule.categoryId, rules: rules, store: store)
            }
        } catch {
            RecentNotifications.release(key)
            throw error
        }
        return .result()
    }

    @MainActor
    private func log(
        _ found: BankNotificationParser.Transaction, own: String, categoryId: String?,
        rules: [BankRule], store: BudgetStore
    ) async throws {
        let open = await store.accountsForIntent().filter { !$0.closed }
        let cents = (found.isIncome ? 1 : -1) * found.amount * 100
        let isOwn = found.isOwn(names: UserDefaults.standard.string(forKey: OwnNames.key) ?? "")
        if isOwn, let ownAccount = open.first(where: { $0.id == own }) {
            // Both banks report it. Whichever comes second finds the first.
            guard !RecentNotifications.settle("\(own)|\(cents)") else { return }
            let known = found.transfer.flatMap { transfer in
                found.isIncome
                    ? BankRule.accountId(bank: transfer.fromBank, number: transfer.fromNumber, in: rules)
                    : BankRule.accountId(bank: transfer.toBank, number: transfer.toNumber, in: rules)
            }.flatMap { $0 == own ? nil : $0 }
            var other = known
            if let half = HalfTransfer.take(completing: cents, in: own, other: known, budgetId: store.currentBudgetId),
               try await store.completeTransfer(half, with: own) {
                other = half.accountId
            } else if let known, open.contains(where: { $0.id == known }) {
                // Left before writing, as the other bank can report while this runs.
                let side = "\(known)|\(-cents)"
                RecentNotifications.expect(side)
                do {
                    try await store.createTransfer(
                        fromAccountId: found.isIncome ? known : own, toAccountId: found.isIncome ? own : known,
                        amountCents: abs(cents), date: Transaction.yyyymmdd(from: found.date ?? Date()),
                        notes: found.memo, cleared: true
                    )
                } catch {
                    _ = RecentNotifications.settle(side)
                    throw error
                }
            } else {
                other = nil
            }
            if let otherAccount = open.first(where: { $0.id == other }) {
                let (from, to) = found.isIncome ? (otherAccount, ownAccount) : (ownAccount, otherAccount)
                await store.flushPendingSync()
                await TransactionLogNotifier.notifySuccess(
                    payee: "\(from.name) → \(to.name)", amountCents: abs(cents), currencyCode: store.currencyCode,
                    narrowSymbol: store.useNarrowCurrencySymbol, numberFormat: store.numberFormat
                )
                return
            }
        }

        // Half of an own transfer gets no payee, whose history would bring a
        // category: moving money is neither spending nor income.
        let payee = isOwn ? "" : BankRule.knownPayee(
            found.payee, among: store.payees.filter { $0.transferAccountId == nil && !$0.tombstone }.map(\.name)
        )
        var log = LogTransactionIntent()
        // Even if since closed: that has to fail loudly, not land in another account.
        log.account = AccountEntity(id: own, name: open.first { $0.id == own }?.name ?? "")
        log.amount = String(found.amount)
        log.payee = payee
        log.notes = found.memo
        log.date = found.date
        log.isIncome = found.isIncome
        if !isOwn, !found.isIncome, let category = await store.pickedCategory(
            payee: payee, notes: found.memo, cents: found.amount * 100, accountId: own, date: found.date,
            defaultId: categoryId
        ) {
            log.category = CategoryEntity(id: category.id, name: category.name)
        }
        let id = UUID().uuidString
        log.transactionId = id
        _ = try await log.perform(using: store)
        if isOwn {
            HalfTransfer.remember(HalfTransfer(
                transactionId: id, budgetId: store.currentBudgetId, accountId: own, cents: cents, at: Date()
            ))
        }
    }
}

extension BudgetStore {
    /// Turns the side already logged into a transfer with `accountId`. False
    /// when it was deleted, edited or paired by hand since.
    func completeTransfer(_ half: HalfTransfer, with accountId: String) async throws -> Bool {
        guard let logged = try await databaseForLogger?.fetchTransaction(id: half.transactionId),
              logged.transferId == nil, !logged.isParent,
              logged.accountId == half.accountId, logged.amount == half.cents else { return false }
        try await saveTransaction(TransactionForm(
            accountId: logged.accountId, type: .transfer,
            amount: SplitEntryMath.amountString(fromCents: abs(logged.amount)), payeeName: "",
            transferToAccountId: accountId, notes: logged.notes ?? "",
            date: Transaction.date(fromYYYYMMDD: logged.date), cleared: logged.cleared
        ), editing: logged)
        // Saving leaves the new side uncleared, but here its bank reported it.
        if let database = databaseForLogger,
           let partnerId = try await database.fetchTransaction(id: logged.id)?.transferId,
           let partner = try await database.fetchTransaction(id: partnerId) {
            await setClearedStatus(transactions: [partner], cleared: true)
        }
        return true
    }
}

/// Hands-free twin of `DescribeTransactionIntent`, for "Dictate Text" shortcuts.
/// Without an account in the sentence it falls back to the default account; a
/// failure leaves a notification that opens the prefilled form.
struct LogDescribedTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Described Transaction"
    static let description = IntentDescription(
        LocalizedStringResource("Log a spoken or typed transaction in English or Vietnamese without opening the app."),
        categoryName: LocalizedStringResource("Transactions")
    )
    static let openAppWhenRun = false

    @Parameter(title: LocalizedStringResource("Transaction"), requestValueDialog: "Describe your transaction.")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = BudgetStore.shared
        await store.ensureBudgetReady()
        let draft = TransactionTextParser.draft(text, in: store)
        guard let cents = draft.amountCents, cents > 0 else {
            throw LogTransactionError.invalidAmount(received: text)
        }

        var log = LogTransactionIntent(showConfirmation: true)
        log.cardHint = store.accounts.first { $0.id == draft.accountId }?.name ?? ""
        // Two decimals, so the parser can't read the dot as grouping.
        log.amount = "\(cents / 100).\(String(format: "%02d", cents % 100))"
        log.payee = draft.payee
        log.notes = draft.notes
        log.date = draft.date
        log.isIncome = draft.isIncome
        if let category = store.categoryGroups.flatMap(\.categories).first(where: { $0.id == draft.categoryId }) {
            log.category = CategoryEntity(id: category.id, name: category.name)
        } else if !draft.isIncome, let category = await store.pickedCategory(
            payee: draft.payee, notes: draft.notes, cents: cents, accountId: draft.accountId, date: draft.date
        ) {
            log.category = CategoryEntity(id: category.id, name: category.name)
        }
        return try await log.perform(using: store)
    }
}

/// A push and its repeat, or an automation run twice, must not log twice.
enum RecentNotifications {
    private static let key = "recentBankNotifications"
    static let longestWindow: TimeInterval = 3600

    /// One notification, however it was passed on: two automations can word it
    /// differently (with or without the app's name or title) or name the
    /// account in only one, but the numbers are the bank's.
    // ponytail: wallet texts hold little but the amount, so two equal payments
    // within their short window count as one.
    static func key(for text: String, accountId: String) -> String {
        "\(accountId)|\(text.split { !$0.isNumber }.joined(separator: " "))"
    }

    @MainActor
    static func claim(
        _ text: String, within window: TimeInterval, now: Date = Date(), defaults: UserDefaults = .standard
    ) -> Bool {
        var recent = load(defaults).filter { abs(now.timeIntervalSince1970 - $0.value) < longestWindow }
        let isNew = recent[hash(text)].map { abs(now.timeIntervalSince1970 - $0) >= window } ?? true
        if isNew {
            recent[hash(text)] = now.timeIntervalSince1970
        }
        defaults.set(recent, forKey: key)
        return isNew
    }

    @MainActor
    static func release(_ text: String, defaults: UserDefaults = .standard) {
        var recent = load(defaults)
        recent[hash(text)] = nil
        defaults.set(recent, forKey: key)
    }

    @MainActor private static var last: Task<Void, any Error>?

    /// One at a time: both banks can report a transfer in the same second, and
    /// the second has to see what the first wrote.
    @MainActor
    static func inTurn(_ work: @escaping @MainActor () async throws -> Void) async throws {
        let previous = last
        let task = Task { @MainActor in
            _ = await previous?.result
            try await work()
        }
        last = task
        try await task.value
    }

    private static let transfersKey = "recentOwnTransfers"
    // ponytail: half an hour for the other bank to report. Later than that the
    // transfer is entered twice; widening it would merge equal transfers instead.
    static let transferWindow: TimeInterval = 1800

    /// Leaves word that one side of a transfer is entered, for the other side
    /// to find. A list, as the same amount can be moved twice in a row.
    @MainActor
    static func expect(_ side: String, now: Date = Date(), defaults: UserDefaults = .standard) {
        defaults.set(pendingSides(now, defaults) + [["side": hash(side), "at": now.timeIntervalSince1970]], forKey: transfersKey)
    }

    /// Whether the transfer's other side was already entered, using it up.
    @MainActor
    static func settle(_ otherSide: String, now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        var sides = pendingSides(now, defaults)
        guard let index = sides.firstIndex(where: { $0["side"] as? String == hash(otherSide) }) else { return false }
        sides.remove(at: index)
        defaults.set(sides, forKey: transfersKey)
        return true
    }

    private static func pendingSides(_ now: Date, _ defaults: UserDefaults) -> [[String: Any]] {
        (defaults.array(forKey: transfersKey) as? [[String: Any]] ?? []).filter {
            abs(now.timeIntervalSince1970 - ($0["at"] as? Double ?? 0)) < transferWindow
        }
    }

    private static func load(_ defaults: UserDefaults) -> [String: Double] {
        defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
    }

    /// Stable across launches, unlike `Hasher`, and keeps balances out of defaults.
    private static func hash(_ text: String) -> String {
        String(SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined().prefix(24))
    }
}
