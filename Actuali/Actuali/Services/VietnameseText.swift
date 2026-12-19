import Foundation

/// Vietnamese money and entry phrases, rewritten into the English form
/// `TransactionTextParser.draft` already reads.
enum VietnameseText {
    /// Lowercased, without diacritics, one output character per input
    /// character so offsets in the result are offsets in the original.
    static func fold(_ text: String) -> [Character] {
        text.precomposedStringWithCanonicalMapping.map { character in
            if character == "đ" || character == "Đ" || character == "₫" {
                return "d"
            }
            let plain = String(character).decomposedStringWithCanonicalMapping.unicodeScalars.first.map(Character.init) ?? character
            return plain.lowercased().first ?? plain
        }
    }

    /// Telltale letters other supported languages don't use, or an everyday
    /// word typed without accents next to a Vietnamese amount.
    static func isVietnamese(_ text: String) -> Bool {
        text.precomposedStringWithCanonicalMapping.unicodeScalars.contains {
            "ăđơưĂĐƠƯ".unicodeScalars.contains($0) || (0x1EA0...0x1EF9).contains($0.value)
        } || (firstAmount(in: text)?.isColloquial ?? false)
    }

    struct Amount: Equatable {
        var value: Int
        /// Character offsets in the canonically composed text.
        var range: Range<Int>
        /// Written with a Vietnamese unit ("50k", "1tr2") rather than as a bare number.
        var isColloquial: Bool
    }

    /// The first spoken or typed amount: "50k", "50 nghìn", "1tr2",
    /// "1 triệu 200 nghìn", "2 củ rưỡi", "1,5 triệu", "50.000đ".
    static func firstAmount(in text: String) -> Amount? {
        let folded = String(fold(text))
        let thousand = "(?:k|nghin|ngan)"
        let million = "(?:tr|trieu|cu)"
        let number = #"(\d+(?:[.,]\d+)*)"#
        // Millions, with an optional remainder: "rưỡi", "200 nghìn", or the
        // shorthand digits in "1tr2" and "1 triệu 250".
        if let match = groups(#"(?<![\d\p{L}])"# + number + #"\s*"# + million + #"(?![a-z])(?:\s*(ruoi)\b|\s*(\d{1,3})\s*"# + thousand + #"\b|\s*(\d{1,3})(?![\d.,]))?"#, in: folded),
           let base = decimal(match.text[1]) {
            var value = base * 1_000_000
            if match.text[2] != nil {
                value += 500_000
            } else if let thousands = match.text[3].flatMap(Double.init) {
                value += thousands * 1000
            } else if let tail = match.text[4], let digits = Double(tail) {
                value += digits * pow(10, Double(6 - tail.count))
            }
            return amount(value, match.range, isColloquial: true)
        }
        if let match = groups(#"(?<![\d\p{L}])"# + number + #"\s*"# + thousand + #"(?![a-z])(?:\s*(ruoi)\b)?"#, in: folded),
           let base = decimal(match.text[1]) {
            return amount(base * 1000 + (match.text[2] == nil ? 0 : 500), match.range, isColloquial: true)
        }
        if let match = groups(#"(?<![\d\p{L}])(\d{1,3}(?:[.,]\d{3})+|\d+)(?:\s*(?:vnd|dong)|d)(?![a-z])"#, in: folded),
           let digits = match.text[1]?.filter(\.isNumber), let value = Double(digits) {
            return amount(value, match.range, isColloquial: true)
        }
        if let match = groups(#"(?<![\d\p{L}/-])(\d{1,3}(?:[.,]\d{3})+|\d{4,})(?![\d/-])"#, in: folded),
           let digits = match.text[1]?.filter(\.isNumber), let value = Double(digits) {
            return amount(value, match.range, isColloquial: false)
        }
        return nil
    }

    /// Rewrites a Vietnamese description into English clause order: amount
    /// first, account last, with what was bought kept apart when a place is
    /// named too. Nil when the text isn't Vietnamese or names no amount.
    static func englishEntry(_ text: String, accounts: [String] = []) -> (text: String, item: String)? {
        guard isVietnamese(text), let money = firstAmount(in: text) else { return nil }
        var characters = Array(text.precomposedStringWithCanonicalMapping)
        if text.contains(/(?i)\b(?:at|using|spent|paid|received|from|for|with)\b/) {
            // English with "50k": only the amount needs rewriting.
            characters.replaceSubrange(money.range, with: String(money.value))
            return (String(characters), "")
        }
        let before = String(fold(String(characters[..<money.range.lowerBound])))
        characters.replaceSubrange(money.range, with: " ")
        var rest = String(characters)

        // "Mẹ cho 500k": someone gave the user money.
        let giver = groups(#"^\s*(?!(?:chuyen|tra|mua|dua|gui|cho|thanh toan|minh|toi|bieu|tang|hom)\b)(\p{L}+(?: \p{L}+){0,3}?) cho(?: minh| toi| em| con)?\s*$"#, in: before)
        let income = giver != nil || groups(#"\b(?:nhan|duoc cho|duoc tang|luong|thu nhap|hoan tien)\b"#, in: before) != nil
        if giver != nil {
            rest = "from " + replace(#"(?<!\p{L})cho(?: minh| toi| em| con)?(?!\p{L})"#, in: rest, with: " ")
        }

        // Taken out first, so a clause can stand anywhere in the sentence.
        var date = ""
        for (pattern, english) in [("hôm qua|tối qua", " yesterday"), ("hôm nay|sáng nay|trưa nay|chiều nay|tối nay", " today")]
            where replaceWords(pattern, in: rest, with: " ") != rest {
            date = english
            rest = replaceWords(pattern, in: rest, with: " ")
        }
        rest = replaceWords("tiền mặt", in: rest, with: " cash ")
        var account = ""
        for name in accounts.sorted(by: { $0.count > $1.count }) where account.isEmpty {
            let plain = NSRegularExpression.escapedPattern(for: String(fold(name)))
            let pattern = #"(?<![\p{L}\d])(?:(?:bang|qua|dung|vao|tu)\s+)?(?:(?:the|tai khoan|vi|app)\s+)*"# + plain + #"(?![\p{L}\d])"#
            if !plain.isEmpty, groups(pattern, in: String(fold(rest))) != nil {
                account = (income ? " into " : " using ") + name
                rest = replace(pattern, in: rest, with: " ")
            }
        }

        // Longest first: "chuyển khoản" must go before "chuyển".
        let replacements: [(String, String)] = [
            ("(?:bằng|qua|dùng)(?: (?:thẻ|tài khoản|ví|app))*", " using "),
            ("vào(?: (?:thẻ|tài khoản|ví))*", income ? " into " : " at "),
            ("từ", income ? " from " : " using "),
            ("ở|tại", " at "),
            ("(?:chuyển khoản|chuyển|trả)(?: tiền)? cho|cho", " to "),
            ("nhận(?: được)?(?: tiền)?", " "),
            ("(?:mình|tôi|em|anh|tao)(?: (?:vừa|đã|mới))?(?= (?:mua|trả|chuyển|ăn|uống|nhận|chi|tiêu))|vừa|hết|mất|chi|tiêu", " "),
            ("mua|trả|thanh toán|chuyển khoản|chuyển tiền|chuyển", " "),
        ]
        for (pattern, english) in replacements {
            rest = replaceWords(pattern, in: rest, with: english)
        }
        rest = rest.split(whereSeparator: \.isWhitespace).joined(separator: " ")

        var item = ""
        if !income, let place = rest.range(of: " at "), !rest[..<place.lowerBound].contains("using ") {
            // "ăn phở at Thìn": the place is the payee, the item a note.
            item = String(rest[..<place.lowerBound])
            rest = String(rest[place.lowerBound...]).trimmingCharacters(in: .whitespaces)
        }
        return ("\(income ? "received " : "")\(money.value) \(rest)\(account)\(date)", item)
    }

    // MARK: - Matching

    /// First match's groups, and the whole match as character offsets.
    static func groups(_ pattern: String, in text: String, from start: Int = 0) -> (text: [String?], range: Range<Int>)? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let from = text.index(text.startIndex, offsetBy: start)
        guard let match = regex.firstMatch(in: text, range: NSRange(from..., in: text)),
              let whole = Range(match.range, in: text) else { return nil }
        let parts = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
        let lower = text.distance(from: text.startIndex, to: whole.lowerBound)
        return (parts, lower..<(lower + text.distance(from: whole.lowerBound, to: whole.upperBound)))
    }

    /// Replaces whole words written with their accents or with none at all, so
    /// "trả" and "tra" match but "trà" (tea) doesn't.
    private static func replaceWords(_ words: String, in text: String, with replacement: String) -> String {
        let pattern = #"(?i)(?<!\p{L})(?:"# + words.precomposedStringWithCanonicalMapping + "|" + String(fold(words)) + #")(?!\p{L})"#
        let composed = text.precomposedStringWithCanonicalMapping
        return composed.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }

    /// Replaces every match of an accent-free pattern, accents in `text` or not.
    private static func replace(_ pattern: String, in text: String, with replacement: String) -> String {
        var characters = Array(text.precomposedStringWithCanonicalMapping)
        var start = 0
        while start < characters.count, let match = groups(pattern, in: String(fold(String(characters))), from: start), !match.range.isEmpty {
            characters.replaceSubrange(match.range, with: replacement)
            start = match.range.lowerBound + replacement.count
        }
        return String(characters)
    }

    /// "1.500" is fifteen hundred; "1,5" and "1.5" are one and a half.
    private static func decimal(_ token: String?) -> Double? {
        guard let token else { return nil }
        if token.wholeRange(of: #"\d{1,3}(?:[.,]\d{3})+"#) {
            return Double(token.filter(\.isNumber))
        }
        return Double(token.replacingOccurrences(of: ",", with: "."))
    }

    private static func amount(_ value: Double, _ range: Range<Int>, isColloquial: Bool) -> Amount? {
        guard value >= 1, value < 1e12 else { return nil }
        return Amount(value: Int(value.rounded()), range: range, isColloquial: isColloquial)
    }
}

private extension String {
    func wholeRange(of pattern: String) -> Bool {
        range(of: "^(?:\(pattern))$", options: .regularExpression) != nil
    }
}
