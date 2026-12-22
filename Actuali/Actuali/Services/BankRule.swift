import Foundation

/// How one bank's notifications are read and where they go, as set up in
/// Settings. None ship with the app: formats differ and change, so each is the
/// user's own to add and fix.
struct BankRule: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    /// Comma separated. Any one of them in the bank's part of the text means
    /// it is this bank's; they also name it in transfers ("tai MB").
    var keywords = ""
    var accountId = ""
    /// Captures the amount, and before it the sign where the bank writes one.
    var amountPattern = ""
    /// Comma separated words that mean money came in, for banks without a sign.
    var incomeWords = ""
    /// Optional. Without a payee pattern, or when it finds nothing, the payee
    /// stays empty: a guess would make a new payee from every memo. Without a
    /// notes pattern the note is the memo, codes and numbers removed.
    var payeePattern = ""
    var notesPattern = ""
    /// The notification the rule was written against, kept to test changes on.
    var sample = ""

    // MARK: - Reading

    static func isValid(_ pattern: String) -> Bool {
        (try? NSRegularExpression(pattern: pattern)) != nil
    }

    var isComplete: Bool {
        !Self.words(keywords).isEmpty && !accountId.isEmpty && !amountPattern.isEmpty
            && [amountPattern, payeePattern, notesPattern].allSatisfy { $0.isEmpty || Self.isValid($0) }
    }

    func read(_ text: String) -> BankNotificationParser.Transaction? {
        guard !BankNotificationParser.isRejected(text), let captured = Self.capture(amountPattern, in: text) else { return nil }
        let sign = captured.first { ["+", "-"].contains($0) }
        guard let number = captured.first(where: { $0.contains(where: \.isNumber) }) else { return nil }
        // "50,000.00": đồng never have the cents some banks still print.
        let whole = number.replacingOccurrences(of: #"(?<=\d{3})[.,]\d{2}$"#, with: "", options: .regularExpression)
        guard let amount = Int(whole.filter(\.isNumber)), amount > 0 else { return nil }
        let head = BankNotificationParser.head(of: text)
        let isIncome = sign.map { $0 == "+" } ?? Self.words(incomeWords).contains { Self.offset(of: $0, in: head) != nil }
        var found = BankNotificationParser.describe(text, amount: amount, isIncome: isIncome)
        found.party = found.payee
        found.payee = payeePattern.isEmpty ? "" : Self.capture(payeePattern, in: text)?.first ?? ""
        if !notesPattern.isEmpty {
            found.memo = Self.capture(notesPattern, in: text)?.first ?? ""
        }
        return found
    }

    /// The rule whose bank the text names first, of those that can read it.
    static func match(_ text: String, in rules: [BankRule]) -> (rule: BankRule, found: BankNotificationParser.Transaction)? {
        let head = BankNotificationParser.head(of: text)
        return rules
            .compactMap { rule in rule.offset(in: head).map { (rule, $0) } }
            .sorted { $0.1 < $1.1 }
            .lazy
            .compactMap { rule, _ in rule.read(text).map { (rule, $0) } }
            .first
    }

    /// The account of a bank or account number named in a transfer.
    static func accountId(bank: String, number: String, in rules: [BankRule]) -> String? {
        let named = Set(rules.filter { $0.offset(in: String(VietnameseText.fold(bank))) != nil }.map(\.accountId))
        if named.count == 1 {
            return named.first
        }
        // Two accounts at one bank, or a bank nobody named: digits decide.
        let numbered = Set(rules.filter { rule in
            words(rule.keywords).contains { $0.count >= 4 && $0.allSatisfy(\.isNumber) && number.hasSuffix($0) }
        }.map(\.accountId))
        return numbered.count == 1 ? numbered.first : nil
    }

    /// The payee already in the budget that a bank means. Banks drop accents, so
    /// "NGUYEN VAN AN" is "Nguyễn Văn An", unless several names fit.
    static func knownPayee(_ name: String, among names: [String]) -> String {
        if names.contains(where: { $0.lowercased() == name.lowercased() }) || !name.allSatisfy(\.isASCII) {
            return name
        }
        let plain = VietnameseText.fold(name)
        let matches = names.filter { VietnameseText.fold($0) == plain }
        return matches.count == 1 ? matches[0] : name
    }

    private func offset(in foldedText: String) -> Int? {
        Self.words(keywords).compactMap { Self.offset(of: $0, in: foldedText) }.min()
    }

    static func offset(of word: String, in foldedText: String) -> Int? {
        let plain = NSRegularExpression.escapedPattern(for: String(VietnameseText.fold(word)))
        // Digits may follow a mask ("xxxx1234"), so only their end is a boundary.
        let start = word.first?.isNumber == true ? "" : #"(?<![\p{L}\d])"#
        return VietnameseText.groups(start + plain + #"(?![\p{L}\d])"#, in: foldedText)?.range.lowerBound
    }

    static func words(_ list: String) -> [String] {
        list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// The groups a pattern captured, or the whole match when it has none.
    private static func capture(_ pattern: String, in text: String) -> [String]? {
        guard !pattern.isEmpty, let match = VietnameseText.groups("(?i)" + pattern, in: text.precomposedStringWithCanonicalMapping) else { return nil }
        let groups = match.text.count > 1 ? Array(match.text.dropFirst()) : match.text
        return groups.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    // MARK: - Writing one

    /// A first draft from a pasted notification: the words just before the
    /// signed amount, with their digits left open. Fills only what is empty.
    mutating func fillIn(from text: String) {
        let text = text.precomposedStringWithCanonicalMapping
        if amountPattern.isEmpty {
            if let match = VietnameseText.groups(#"((?:\S+[^\S\n]+)?\S*?)\s*[+-]\s?\d{1,3}(?:[.,]\d{3})+"#, in: text) {
                let before = NSRegularExpression.escapedPattern(for: match.text[1] ?? "")
                    .replacingOccurrences(of: #"(?:\\\*|[xX])*\d(?:\\\*|[\dxX])*"#, with: #"[\\dxX*]+"#, options: .regularExpression)
                    .replacingOccurrences(of: #"\s+"#, with: #"\\s+"#, options: .regularExpression)
                amountPattern = before + #"\s*([+-])\s*([\d.,]+)"#
            } else {
                amountPattern = #"(\d{1,3}(?:[.,]\d{3})+)\s*(?:đ|₫|VND)"#
                if incomeWords.isEmpty {
                    incomeWords = "nhận"
                }
            }
        }
        if keywords.isEmpty {
            let first = text.split(separator: "\n").first.map(String.init) ?? ""
            if let bracketed = VietnameseText.groups(#"^\W*\(([^)]+)\)"#, in: first)?.text[1] {
                keywords = bracketed
            } else if text.contains("\n"), !first.contains(where: \.isNumber) {
                keywords = first
            }
        }
    }

    /// iOS turns typed quotes and dashes into curly ones, which no bank prints.
    func cleaned() -> BankRule {
        func plain(_ pattern: String) -> String {
            [("\u{2018}", "'"), ("\u{2019}", "'"), ("\u{201C}", "\""), ("\u{201D}", "\""), ("\u{2013}", "-"), ("\u{2014}", "--")]
                .reduce(pattern) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        }
        var rule = self
        rule.amountPattern = plain(amountPattern)
        rule.payeePattern = plain(payeePattern)
        rule.notesPattern = plain(notesPattern)
        return rule
    }

    // MARK: - Storage

    // ponytail: on this device only, since notifications arrive on one phone.
    // Move beside Card & Account Mappings' synced preference if a second needs them.
    static func load(budgetId: String?, defaults: UserDefaults = .standard) -> [BankRule] {
        guard let budgetId, let data = defaults.data(forKey: "bankRules.\(budgetId)") else { return [] }
        return (try? JSONDecoder().decode([BankRule].self, from: data)) ?? []
    }

    static func save(_ rules: [BankRule], budgetId: String?, defaults: UserDefaults = .standard) {
        guard let budgetId, let data = try? JSONEncoder().encode(rules) else { return }
        defaults.set(data, forKey: "bankRules.\(budgetId)")
    }
}

/// Payees named by what a notification says, such as "momo-cashin" for MoMo,
/// as wallets and shops put their own code in the memo instead of a name.
struct PayeeKeyword: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var keyword = ""
    var payee = ""

    var isComplete: Bool {
        !keyword.trimmingCharacters(in: .whitespaces).isEmpty && !payee.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// The payee of the first keyword in the text, case and accents aside.
    static func payee(for text: String, in keywords: [PayeeKeyword]) -> String? {
        let folded = String(VietnameseText.fold(text))
        return keywords.first { entry in
            let keyword = String(VietnameseText.fold(entry.keyword.trimmingCharacters(in: .whitespaces)))
            return !keyword.isEmpty && folded.contains(keyword)
        }?.payee.trimmingCharacters(in: .whitespaces)
    }

    /// A keyword to start from: the memo's first word with letters, which is
    /// where wallets put their code.
    static func draft(from memo: String) -> String {
        memo.split(whereSeparator: \.isWhitespace).first { $0.contains(where: \.isLetter) }.map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:\"'()"))
        } ?? memo
    }

    // ponytail: on this device, like the rules they go with.
    static func load(budgetId: String?, defaults: UserDefaults = .standard) -> [PayeeKeyword] {
        guard let budgetId, let data = defaults.data(forKey: "payeeKeywords.\(budgetId)") else { return [] }
        return (try? JSONDecoder().decode([PayeeKeyword].self, from: data)) ?? []
    }

    static func save(_ keywords: [PayeeKeyword], budgetId: String?, defaults: UserDefaults = .standard) {
        guard let budgetId, let data = try? JSONEncoder().encode(keywords) else { return }
        defaults.set(data, forKey: "payeeKeywords.\(budgetId)")
    }

    /// Adds or, for a keyword already there, replaces.
    static func add(_ entry: PayeeKeyword, budgetId: String?, defaults: UserDefaults = .standard) {
        let fold = { (keyword: String) in String(VietnameseText.fold(keyword.trimmingCharacters(in: .whitespaces))) }
        var keywords = load(budgetId: budgetId, defaults: defaults).filter {
            $0.id != entry.id && fold($0.keyword) != fold(entry.keyword)
        }
        keywords.append(entry)
        save(keywords, budgetId: budgetId, defaults: defaults)
    }
}

/// The user's own name, by which money moved between their accounts is told
/// from money spent or earned.
enum OwnNames {
    static let key = "bankNotificationOwnNames"
}

/// One side of an own transfer whose other account the bank didn't say. It is
/// logged as an ordinary transaction until the other bank reports it too.
struct HalfTransfer: Codable, Equatable {
    var transactionId: String
    var budgetId: String?
    var accountId: String
    /// Signed, negative when money left `accountId`.
    var cents: Int
    var at: Date

    private static let key = "halfBankTransfers"

    static func remember(_ half: HalfTransfer, defaults: UserDefaults = .standard) {
        save(load(half.at, defaults) + [half], defaults)
    }

    /// Takes the side that `cents` in `accountId` completes: the same amount
    /// the other way in another account, `other` if that is known.
    static func take(
        completing cents: Int, in accountId: String, other: String?, budgetId: String?,
        now: Date = Date(), defaults: UserDefaults = .standard
    ) -> HalfTransfer? {
        var halves = load(now, defaults)
        guard let index = halves.firstIndex(where: {
            $0.cents == -cents && $0.accountId != accountId && $0.budgetId == budgetId
                && (other == nil || $0.accountId == other)
        }) else { return nil }
        let half = halves.remove(at: index)
        save(halves, defaults)
        return half
    }

    private static func load(_ now: Date, _ defaults: UserDefaults) -> [HalfTransfer] {
        let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([HalfTransfer].self, from: $0) } ?? []
        return saved.filter { abs(now.timeIntervalSince($0.at)) < RecentNotifications.transferWindow }
    }

    private static func save(_ halves: [HalfTransfer], _ defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(halves), forKey: key)
    }
}

/// Notifications no rule could read, kept so one can be written from the real
/// text. They hold balances, so they stay on this device and only the latest.
enum UnreadNotifications {
    private static let key = "unreadBankNotifications"
    static let limit = 20

    static func load(defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    static func add(_ text: String, defaults: UserDefaults = .standard) {
        // No amount, nothing to log; and codes aren't kept at all.
        guard text.contains(where: \.isNumber), !BankNotificationParser.isRejected(text) else { return }
        let others = load(defaults: defaults).filter { $0 != text }
        defaults.set(Array(([text] + others).prefix(limit)), forKey: key)
    }

    static func remove(_ text: String, defaults: UserDefaults = .standard) {
        defaults.set(load(defaults: defaults).filter { $0 != text }, forKey: key)
    }
}
