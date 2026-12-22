import SwiftUI

/// The banks whose notifications are logged: one rule each, all the user's own.
struct BankRulesView: View {
    @EnvironmentObject private var budgetStore: BudgetStore
    @State private var rules: [BankRule] = []
    @State private var unread: [String] = []
    @State private var editing: BankRule?
    @AppStorage(OwnNames.key) private var ownNames = ""
    @State private var keywords: [PayeeKeyword] = []
    @State private var editingKeyword: PayeeKeyword?

    var body: some View {
        List {
            Section {
                ForEach(rules) { rule in
                    Button {
                        editing = rule
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: rule.keywords)
                            Text(verbatim: budgetStore.accounts.first { $0.id == rule.accountId }?.name ?? String(localized: "Pick an account"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("bankRules.rule.\(rule.id)")
                }
                .onDelete { offsets in
                    rules.remove(atOffsets: offsets)
                    save()
                }
                Button {
                    editing = BankRule()
                } label: {
                    Label(String(localized: "Add Bank"), systemImage: "plus")
                }
                .accessibilityIdentifier("bankRules.add")
            } footer: {
                Text(String(localized: "Each rule says which notifications are a bank's, how to read the amount, and which account it goes to. In Shortcuts, pass the app name and body to Log Bank Notification and leave its account empty."))
            }

            Section {
                TextField(String(localized: "Your Name"), text: $ownNames)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                    .accessibilityIdentifier("bankRules.ownNames")
            } header: {
                Text(String(localized: "Own Transfers"))
            } footer: {
                Text(String(localized: "Your full name as banks write it. When two of your banks report the same amount going out and coming in under this name within 30 minutes, it becomes one transfer."))
            }

            Section {
                ForEach(keywords) { entry in
                    Button {
                        editingKeyword = entry
                    } label: {
                        LabeledContent {
                            Text(verbatim: entry.payee)
                        } label: {
                            Label {
                                Text(verbatim: entry.keyword)
                            } icon: {
                                Image(systemName: "text.magnifyingglass")
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("bankRules.keyword.\(entry.id)")
                }
                .onDelete { offsets in
                    keywords.remove(atOffsets: offsets)
                    PayeeKeyword.save(keywords, budgetId: budgetStore.currentBudgetId)
                }
                Button {
                    editingKeyword = PayeeKeyword()
                } label: {
                    Label(String(localized: "Add Keyword"), systemImage: "plus")
                }
                .accessibilityIdentifier("bankRules.addKeyword")
            } header: {
                Text(String(localized: "Payees by Keyword"))
            } footer: {
                Text(String(localized: "When a notification contains a keyword, such as momo-cashin, its payee is set, before any payee regex. Without a match and without a payee regex, the payee is left empty."))
            }

            if !unread.isEmpty {
                Section {
                    ForEach(unread, id: \.self) { text in
                        Button {
                            var rule = BankRule()
                            rule.sample = text
                            rule.fillIn(from: text)
                            editing = rule
                        } label: {
                            Text(verbatim: text)
                                .font(.footnote)
                                .lineLimit(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        offsets.map { unread[$0] }.forEach { UnreadNotifications.remove($0) }
                        reload()
                    }
                } header: {
                    Text(String(localized: "Not Recognized"))
                } footer: {
                    Text(String(localized: "Received but not logged, because no rule could read them. Tap one to make a rule from it. Kept on this device only."))
                }
            }
        }
        .navigationTitle(String(localized: "Bank Notifications"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .sheet(item: $editingKeyword, onDismiss: reload) { entry in
            PayeeKeywordEditor(entry: entry)
                .environmentObject(budgetStore)
        }
        .sheet(item: $editing) { rule in
            BankRuleEditor(rule: rule) { saved in
                if let index = rules.firstIndex(where: { $0.id == saved.id }) {
                    rules[index] = saved
                } else {
                    rules.append(saved)
                }
                save()
            }
            .environmentObject(budgetStore)
        }
    }

    private func reload() {
        rules = BankRule.load(budgetId: budgetStore.currentBudgetId)
        keywords = PayeeKeyword.load(budgetId: budgetStore.currentBudgetId)
        // One a rule has since learned to read needs nothing more.
        unread = UnreadNotifications.load().filter { BankRule.match($0, in: rules) == nil }
    }

    private func save() {
        BankRule.save(rules, budgetId: budgetStore.currentBudgetId)
        reload()
    }
}

private struct BankRuleEditor: View {
    @EnvironmentObject private var budgetStore: BudgetStore
    @Environment(\.dismiss) private var dismiss
    @State var rule: BankRule
    let onSave: (BankRule) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "Paste a notification"), text: $rule.sample, axis: .vertical)
                        .lineLimit(3...10)
                        .font(.footnote)
                        .accessibilityIdentifier("bankRule.sample")
                    Button(String(localized: "Fill In from Sample")) {
                        rule.fillIn(from: rule.sample)
                    }
                    .disabled(rule.sample.isEmpty)
                    .accessibilityIdentifier("bankRule.fillIn")
                } header: {
                    Text(String(localized: "Sample"))
                } footer: {
                    Text(String(localized: "Fills in only the fields below that are empty."))
                }

                Section {
                    TextField(String(localized: "Keywords"), text: $rule.keywords)
                        .accessibilityIdentifier("bankRule.keywords")
                    Picker(String(localized: "Account"), selection: $rule.accountId) {
                        Text(String(localized: "None")).tag("")
                        ForEach(budgetStore.accounts.filter { !$0.closed || $0.id == rule.accountId }) { account in
                            Text(verbatim: account.name).tag(account.id)
                        }
                    }
                    .accessibilityIdentifier("bankRule.account")
                } header: {
                    Text(String(localized: "Bank"))
                } footer: {
                    Text(String(localized: "Words that appear in this bank's notifications, separated by commas. Add its short names too, so transfers between your own accounts are recognized. For two accounts at one bank, use the last digits of each."))
                }

                Section {
                    pattern(String(localized: "Amount Regex"), text: $rule.amountPattern, id: "bankRule.amount")
                    TextField(String(localized: "Income Words"), text: $rule.incomeWords)
                        .accessibilityIdentifier("bankRule.incomeWords")
                } header: {
                    Text(String(localized: "Amount"))
                } footer: {
                    Text(String(localized: "Put the sign and the number in groups, like ([+-])([\\d.,]+). Income words are only used when the regex captures no sign."))
                }

                Section {
                    pattern(String(localized: "Payee Regex"), text: $rule.payeePattern, id: "bankRule.payee")
                    pattern(String(localized: "Notes Regex"), text: $rule.notesPattern, id: "bankRule.notes")
                } header: {
                    Text(String(localized: "Optional"))
                } footer: {
                    Text(String(localized: "The first group is used. Left empty, they are worked out from the text."))
                }

                if !rule.sample.isEmpty {
                    result
                }
            }
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .navigationTitle(String(localized: "Bank Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save")) {
                        onSave(rule.cleaned())
                        dismiss()
                    }
                    .disabled(!rule.cleaned().isComplete)
                    .accessibilityIdentifier("bankRule.save")
                }
            }
        }
    }

    private func pattern(_ title: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(title, text: text, axis: .vertical)
                .font(.callout.monospaced())
                .accessibilityIdentifier(id)
            if !BankRule.isValid(text.wrappedValue), !text.wrappedValue.isEmpty {
                Text(String(localized: "This regex isn't valid."))
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    /// What the rule makes of the sample, as it is edited.
    private var result: some View {
        Section(String(localized: "Result")) {
            if let match = BankRule.match(rule.sample, in: [rule.cleaned()]) {
                LabeledContent(
                    match.found.isIncome ? String(localized: "Income") : String(localized: "Expense"),
                    value: budgetStore.formatCurrency(match.found.amount * 100)
                )
                .accessibilityIdentifier("bankRule.result")
                if !match.found.payee.isEmpty {
                    LabeledContent(String(localized: "Payee"), value: MerchantNormalizer.normalize(match.found.payee))
                }
                if !match.found.memo.isEmpty {
                    LabeledContent(String(localized: "Notes"), value: match.found.memo)
                }
            } else {
                Label(String(localized: "This rule doesn't read the sample. Check the keywords and the amount regex."), systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }
}

/// One keyword and the payee it stands for.
struct PayeeKeywordEditor: View {
    @EnvironmentObject private var budgetStore: BudgetStore
    @Environment(\.dismiss) private var dismiss
    @State var entry: PayeeKeyword
    /// Called with the payee once saved.
    var onSave: (String) -> Void = { _ in }

    private var suggestions: [String] {
        let typed = String(VietnameseText.fold(entry.payee.trimmingCharacters(in: .whitespaces)))
        guard !typed.isEmpty else { return [] }
        return budgetStore.payees
            .filter { $0.transferAccountId == nil && !$0.tombstone }
            .map(\.name)
            .filter { String(VietnameseText.fold($0)).contains(typed) && $0 != entry.payee }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "Keyword"), text: $entry.keyword)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("payeeKeyword.keyword")
                } footer: {
                    Text(String(localized: "Part of the notification text, such as momo-cashin or ap-cashin."))
                }
                Section {
                    TextField(String(localized: "Payee"), text: $entry.payee)
                        .accessibilityIdentifier("payeeKeyword.payee")
                    ForEach(suggestions, id: \.self) { name in
                        Button {
                            entry.payee = name
                        } label: {
                            Label {
                                Text(verbatim: name)
                            } icon: {
                                Image(systemName: "person")
                            }
                        }
                    }
                }
            }
            .navigationTitle(String(localized: "Payee by Keyword"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save")) {
                        entry.keyword = entry.keyword.trimmingCharacters(in: .whitespaces)
                        entry.payee = entry.payee.trimmingCharacters(in: .whitespaces)
                        PayeeKeyword.add(entry, budgetId: budgetStore.currentBudgetId)
                        onSave(entry.payee)
                        dismiss()
                    }
                    .disabled(!entry.isComplete)
                    .accessibilityIdentifier("payeeKeyword.save")
                }
            }
        }
    }
}
