import AppIntents
import Foundation

/// The action Siri AI calls. Siri turns free speech into these fields, so the
/// descriptions are instructions to its model: they are what makes "50k",
/// "1tr2" and a mid-sentence correction come out right.
struct RecordSpokenTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Record Expense or Income"
    static let description = IntentDescription(
        "Saves money the user says they spent, paid or received to their personal budget. Use it whenever the user tells you about a purchase, payment or income, in any wording, in Vietnamese or English, for example: ăn trưa 50k bằng MoMo; 20 nghìn là tiền gửi xe; I paid 45k for coffee. For several things that each have their own amount, use Record Several Expenses instead. It only writes to a budget and never moves money.",
        categoryName: "Transactions"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Amount", description: "The total as a plain number, without separators or currency. In Vietnamese, k, nghìn and ngàn mean thousand, tr, triệu and củ mean million, chục means ten thousand when talking about money, and rưỡi adds half a unit. Examples: 50k is 50000, năm chục is 50000, 1tr2 is 1200000, 2 triệu rưỡi is 2500000. If the user corrects themselves, use only the final amount.")
    var amount: Double

    @Parameter(title: "Payee", description: "The shop or person paid, or who the money came from. Leave empty if nobody is named, and never ask for it.")
    var payee: String?

    @Parameter(title: "Account", description: "The account, bank, e-wallet or cash it was paid with or received into, as the user said it, such as MoMo, MB, Vietcombank, BIDV, TPBank or tiền mặt. Leave empty if the user didn't say; do not guess.")
    var accountName: String?

    @Parameter(title: "Category", description: "The budget category, only if the user names one. Leave empty otherwise.")
    var categoryName: String?

    @Parameter(title: "Notes", description: "What it was for, in the user's words, such as ăn trưa or tiền điện. Leave empty if they didn't say.")
    var notes: String?

    @Parameter(title: "Date", description: "The day it happened, if the user says one, such as yesterday or hôm qua. Leave empty for today.")
    var date: Date?

    @Parameter(title: "Is Income", description: "True only if the user received money. False for anything they paid or spent.", default: false)
    var isIncome: Bool

    @Parameter(title: "Currency", description: "Three-letter currency code, only if the user clearly says a currency, such as USD for dollars or đô. Leave empty otherwise.")
    var currency: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let vietnamese = Locale.preferredLanguages.first?.hasPrefix("vi") ?? false
        func say(_ vi: String, _ en: String) -> IntentDialog {
            IntentDialog(stringLiteral: vietnamese ? vi : en)
        }
        let store = BudgetStore.shared
        await store.ensureBudgetReady()
        guard let budgetId = store.currentBudgetId else { throw LogTransactionError.noBudgetLoaded }
        guard amount.isFinite, amount > 0, let cents = Transaction.cents(fromDollars: amount) else {
            throw $amount.needsValueError(say("Số tiền là bao nhiêu?", "How much was it?"))
        }
        if SpokenTransaction.isForeign(currency, budgetCurrency: store.currencyCode) {
            // Refused rather than asked again: the answer would arrive with the
            // same currency still filled in.
            return .result(dialog: say(
                "Chưa lưu. Ngân sách này không dùng loại tiền đó, hãy nói lại số tiền đã quy đổi.",
                "Not saved. This budget uses another currency, so say it again with the converted amount."
            ))
        }

        let accountId: String? = if let accountName, !accountName.isEmpty {
            await store.resolveAccountId(hint: SpokenTransaction.accountHint(accountName))
        } else {
            store.defaultAccountId(for: budgetId)
        }
        guard let account = await store.accountsForIntent(in: budgetId).first(where: { $0.id == accountId && !$0.closed }) else {
            throw $accountName.needsValueError(say("Bạn trả bằng tài khoản nào?", "Which account was it?"))
        }

        let when = date ?? Date()
        let payee = payee ?? ""
        let notes = notes ?? ""
        let text = CurrencyAmountFormat.string(
            cents: cents, currencyCode: store.currencyCode,
            narrowSymbol: store.useNarrowCurrencySymbol, numberFormat: store.numberFormat
        )
        // Speech is misheard sometimes, so nothing is saved unheard.
        try await requestConfirmation(dialog: IntentDialog(stringLiteral: SpokenTransaction.question(
            amount: text, payee: payee.isEmpty ? notes : payee, account: account.name, isIncome: isIncome, date: when, vietnamese: vietnamese
        )))

        var log = LogTransactionIntent(showConfirmation: true)
        log.account = AccountEntity(id: account.id, name: account.name)
        log.amount = "\(cents / 100).\(String(format: "%02d", cents % 100))"
        log.payee = payee
        log.notes = notes
        log.date = when
        log.isIncome = isIncome
        if let categoryName {
            let categories = await store.categoriesForIntent(in: budgetId).filter { !$0.hidden }
            if let index = SpokenTransaction.match(categoryName, in: categories.map(\.name)) {
                log.category = CategoryEntity(id: categories[index].id, name: categories[index].name)
            }
        }
        _ = try await log.perform(using: store)
        return .result(dialog: say("Đã lưu.", "Saved."))
    }
}

/// "10k bim bim, 20k trà sữa, 40k gà rán, MB": a transaction for each, after
/// one question about all of them.
struct RecordSpokenListIntent: AppIntent {
    static let title: LocalizedStringResource = "Record Several Expenses"
    static let description = IntentDescription(
        "Saves several things the user says they paid for, each with its own amount, to their personal budget in one go. Use it whenever the user lists two or more purchases with amounts, in any wording, in Vietnamese or English, for example: chi tiêu 10k bim bim 20k trà sữa 40k gà rán MB Bank. It only writes to a budget and never moves money.",
        categoryName: "Transactions"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Items", description: "One entry for each thing, its amount first and then what it was, such as 10k bim bim, 20k trà sữa, 1tr2 giày. Keep the user's words and units, leave out the account, and never join two things into one entry.")
    var items: [String]

    @Parameter(title: "Account", description: "The account, bank, e-wallet or cash everything was paid with, as the user said it, such as MoMo, MB, Vietcombank, BIDV, TPBank or tiền mặt. Leave empty if the user didn't say; do not guess.")
    var accountName: String?

    @Parameter(title: "Date", description: "The day it happened, if the user says one, such as yesterday or hôm qua. Leave empty for today.")
    var date: Date?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let vietnamese = Locale.preferredLanguages.first?.hasPrefix("vi") ?? false
        func say(_ vi: String, _ en: String) -> IntentDialog {
            IntentDialog(stringLiteral: vietnamese ? vi : en)
        }
        let store = BudgetStore.shared
        await store.ensureBudgetReady()
        guard let budgetId = store.currentBudgetId else { throw LogTransactionError.noBudgetLoaded }
        // All or nothing: a list with one entry dropped would look complete.
        let read = items.map(SpokenTransaction.item)
        guard !read.isEmpty, read.allSatisfy({ $0 != nil }) else {
            throw $items.needsValueError(say("Mình nghe chưa rõ số tiền. Bạn nói lại từng món kèm số tiền nhé?", "I missed an amount. What were the items, each with its amount?"))
        }
        let things = read.compactMap(\.self)

        let accountId: String? = if let accountName, !accountName.isEmpty {
            await store.resolveAccountId(hint: SpokenTransaction.accountHint(accountName))
        } else {
            store.defaultAccountId(for: budgetId)
        }
        guard let account = await store.accountsForIntent(in: budgetId).first(where: { $0.id == accountId && !$0.closed }) else {
            throw $accountName.needsValueError(say("Bạn trả bằng tài khoản nào?", "Which account was it?"))
        }

        let when = date ?? Date()
        func money(_ cents: Int) -> String {
            CurrencyAmountFormat.string(
                cents: cents, currencyCode: store.currencyCode,
                narrowSymbol: store.useNarrowCurrencySymbol, numberFormat: store.numberFormat
            )
        }
        let total = money(things.reduce(0) { $0 + $1.cents })
        let list = things.map { "\($0.name) \(money($0.cents))" }.joined(separator: ", ")
        try await requestConfirmation(dialog: IntentDialog(stringLiteral: SpokenTransaction.question(
            amount: total, payee: list, account: account.name, isIncome: false, date: when, vietnamese: vietnamese
        )))

        for (index, thing) in things.enumerated() {
            var log = LogTransactionIntent(showConfirmation: false)
            log.account = AccountEntity(id: account.id, name: account.name)
            log.amount = "\(thing.cents / 100).\(String(format: "%02d", thing.cents % 100))"
            log.payee = ""
            log.notes = thing.name
            log.date = when
            log.isIncome = false
            do {
                _ = try await log.perform(using: store)
            } catch where index > 0 {
                // Saying it all again would enter the first ones twice.
                return .result(dialog: say(
                    "Chỉ lưu được \(index) trên \(things.count) món đầu. Bạn thêm nốt phần còn lại nhé.",
                    "Only the first \(index) of \(things.count) were saved. Add the rest again."
                ))
            }
        }
        return .result(dialog: say("Đã lưu \(things.count) món.", "Saved \(things.count) items."))
    }
}

// Siri AI's developer preview. The build sets the flag when its SDK has the API
// (iOS 27.3); without it this is an ordinary Shortcuts action.
#if SIRI_AI_PREVIEW
@available(iOS 27.3, *)
extension RecordSpokenTransactionIntent: ToolIntent {}
@available(iOS 27.3, *)
extension RecordSpokenListIntent: ToolIntent {}
#endif
