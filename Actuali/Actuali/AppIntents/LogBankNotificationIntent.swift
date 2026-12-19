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

    /// Empty means the bank the notification names, then the Default Account.
    @Parameter(title: LocalizedStringResource("Account"))
    var account: AccountEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Log bank notification \(\.$text) to \(\.$account)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let found = BankNotificationParser.parse(text) else { return .result() }
        let key = "\(account?.id ?? "")|\(text)"
        guard RecentNotifications.claim(key) else { return .result() }
        do {
            try await log(found)
        } catch {
            RecentNotifications.release(key)
            throw error
        }
        return .result()
    }

    @MainActor
    private func log(_ found: BankNotificationParser.Transaction) async throws {
        let store = BudgetStore.shared
        await store.ensureBudgetReady()
        let open = await store.accountsForIntent().filter { !$0.closed }
        func named(_ text: String) -> String? {
            BankNotificationParser.account(namedIn: text, accounts: open.map { ($0.id, $0.name) })
        }
        func numbered(_ number: String) -> String? {
            BankNotificationParser.account(number: number, mappings: store.cardAccountMappings)
        }
        // One automation can cover every bank: the notification says which.
        let own = account?.id ?? named(found.head)
            ?? VietnameseText.groups(#"\btk(?: vcb)?:? ?([\dx*]{4,})"#, in: found.head)?.text[1].flatMap(numbered)

        if let transfer = found.transfer, transfer.isOwn, let own,
           let other = found.isIncome
           ? named(transfer.fromBank) ?? numbered(transfer.fromNumber)
           : named(transfer.toBank) ?? numbered(transfer.toNumber),
           other != own, let ownAccount = open.first(where: { $0.id == own }),
           let otherAccount = open.first(where: { $0.id == other }) {
            let (from, to) = found.isIncome ? (otherAccount, ownAccount) : (ownAccount, otherAccount)
            let pair = "transfer|\(from.id)|\(to.id)|\(found.amount)"
            // Both banks report it. Whichever comes second finds the first.
            guard !RecentNotifications.settle("\(pair)|\(found.isIncome ? "out" : "in")") else { return }
            // Left before writing, as the other bank can report while this runs.
            let side = "\(pair)|\(found.isIncome ? "in" : "out")"
            RecentNotifications.expect(side)
            do {
                try await store.createTransfer(
                    fromAccountId: from.id, toAccountId: to.id, amountCents: found.amount * 100,
                    date: Transaction.yyyymmdd(from: found.date ?? Date()), notes: found.memo, cleared: true
                )
            } catch {
                _ = RecentNotifications.settle(side)
                throw error
            }
            await store.flushPendingSync()
            await TransactionLogNotifier.notifySuccess(
                payee: "\(from.name) → \(to.name)", amountCents: found.amount * 100, currencyCode: store.currencyCode,
                narrowSymbol: store.useNarrowCurrencySymbol, numberFormat: store.numberFormat
            )
            return
        }

        var log = LogTransactionIntent()
        log.account = open.first { $0.id == own }.map { AccountEntity(id: $0.id, name: $0.name) } ?? account
        log.amount = String(found.amount)
        log.payee = found.payee
        log.notes = found.memo
        log.date = found.date
        log.isIncome = found.isIncome
        if !found.isIncome, let category = await store.pickedCategory(
            payee: found.payee, notes: found.memo, cents: found.amount * 100, accountId: own, date: found.date
        ) {
            log.category = CategoryEntity(id: category.id, name: category.name)
        }
        _ = try await log.perform(using: store)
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
    // ponytail: identical text within two minutes is a repeat. Bank texts carry
    // a time or balance, so two real payments only collide on sparse wallet texts.
    static let window: TimeInterval = 120

    @MainActor
    static func claim(_ text: String, now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        var recent = load(defaults).filter { abs(now.timeIntervalSince1970 - $0.value) < window }
        let isNew = recent[hash(text)] == nil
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
