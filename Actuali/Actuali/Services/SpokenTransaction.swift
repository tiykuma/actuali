import Foundation

/// The parts of a Siri request that need checking against the budget before
/// anything is saved. Siri has already understood the sentence.
enum SpokenTransaction {
    /// Siri passes the account as it was said.
    static func accountHint(_ spoken: String) -> String {
        let plain = String(VietnameseText.fold(spoken))
        if VietnameseText.groups(#"\btien mat\b"#, in: plain) != nil {
            return "Cash"
        }
        let words = plain.split(separator: " ").map(String.init)
        // "ví MoMo", "thẻ MB", "tài khoản Vietcombank"
        let filler: Set<String> = ["vi", "the", "tai", "khoan", "ngan", "hang", "app", "bang", "tu"]
        let kept = zip(words, spoken.precomposedStringWithCanonicalMapping.split(separator: " ")).filter { !filler.contains($0.0) }
        return kept.isEmpty ? spoken : kept.map { String($0.1) }.joined(separator: " ")
    }

    /// The one name meant by `spoken`, ignoring case and accents. Nil when
    /// nothing or more than one fits, which leaves categorizing to the
    /// payee's history and the user's rules.
    static func match(_ spoken: String, in names: [String]) -> Int? {
        let wanted = String(VietnameseText.fold(spoken)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        let plain = names.map { String(VietnameseText.fold($0)) }
        let exact = plain.indices.filter { plain[$0].trimmingCharacters(in: .whitespaces) == wanted }
        if !exact.isEmpty {
            return exact.count == 1 ? exact[0] : nil
        }
        guard wanted.count >= 3 else { return nil }
        let partial = plain.indices.filter { plain[$0].contains(wanted) || (plain[$0].count >= 3 && wanted.contains(plain[$0])) }
        return partial.count == 1 ? partial[0] : nil
    }

    /// One entry of a spoken list: "10k bim bim" or "trà sữa 20 nghìn".
    static func item(_ spoken: String) -> (cents: Int, name: String)? {
        let text = spoken.precomposedStringWithCanonicalMapping
        let characters = Array(text)
        guard let amount = VietnameseText.firstAmount(in: text) else { return nil }
        let (cents, overflow) = amount.value.multipliedReportingOverflow(by: 100)
        guard !overflow else { return nil }
        let name = String(characters[..<amount.range.lowerBound]) + " " + String(characters[amount.range.upperBound...])
        let trimmed = name.split(separator: " ").joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-"))
        return (cents, trimmed)
    }

    /// Whether the amount was said in a currency the budget isn't kept in.
    /// "$20" must never be saved as 20 đồng.
    static func isForeign(_ spoken: String?, budgetCurrency: String) -> Bool {
        let code = (spoken ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !code.isEmpty else { return false }
        let budget = budgetCurrency.isEmpty ? "VND" : budgetCurrency.uppercased()
        return code != budget
    }

    static func question(amount: String, payee: String, account: String, isIncome: Bool, date: Date, vietnamese: Bool, calendar: Calendar = .current) -> String {
        var parts = [vietnamese ? (isIncome ? "Nhận \(amount)" : "Chi \(amount)") : (isIncome ? "Received \(amount)" : "Spent \(amount)"), payee, account]
        if !calendar.isDateInToday(date) {
            let day = calendar.component(.day, from: date), month = calendar.component(.month, from: date)
            parts.append(vietnamese ? "ngày \(day) tháng \(month)" : "\(day) \(calendar.monthSymbols[month - 1])")
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ") + (vietnamese ? ". Lưu nhé?" : ". Save it?")
    }
}
