import Foundation

/// Reads a Vietnamese bank or e-wallet balance notification. Deterministic on
/// purpose: these are logged without review, so anything that isn't clearly a
/// completed transaction (codes, offers, failures, requests) returns nil.
enum BankNotificationParser {
    struct Transaction: Equatable {
        var amount: Int
        var isIncome: Bool
        /// Empty when the text names nobody.
        var payee: String
        /// The transfer description, without balances or account numbers.
        var memo: String
        var date: Date?
        /// What comes before the memo, accents removed: the bank's own words,
        /// so the only part that can say whose notification it is.
        var head = ""
        var transfer: Transfer?
    }

    /// "CT tu 0123 NGUYEN VAN A toi 0456 NGUYEN VAN A tai MB", as interbank
    /// transfers end their memo on both sides.
    struct Transfer: Equatable {
        var fromNumber, fromName, toNumber, toName, toBank: String
        /// Known only from the sending bank's prefix on the reference.
        var fromBank = ""

        /// Same holder on both ends: money moved, not spent or earned.
        var isOwn: Bool {
            !fromName.isEmpty && fromName == toName
        }
    }

    static func parse(_ text: String, calendar: Calendar = .current) -> Transaction? {
        let original = Array(text.precomposedStringWithCanonicalMapping)
        let folded = String(VietnameseText.fold(text))
        // "-50,000VND", "PS:+1.000.000 VND", "GD: -50.000d". The sign must not
        // follow a digit or letter, or dates and masked accounts would match.
        let signed = #"(?<![\p{L}\d])([+-])\s?(\d{1,3}(?:[.,]\d{3})+|\d+(?=\s?(?:vnd|dong|d)\b))(?:[.,]\d{2})?(?![\d])"#
        let memo = memo(in: folded, original: original)
        // The memo is the other party's free text: never take the amount or direction from it.
        let head = memo.map { String(folded.prefix($0.start)) } ?? folded

        if matches(#"khong thanh cong|that bai|tu choi|bi huy|failed|declined|\botp\b[^.]{0,30}\d{4,8}\b"#, head) {
            return nil
        }

        var found: (amount: Int, isIncome: Bool)?
        var start = 0
        while let match = VietnameseText.groups(signed, in: head, from: start) {
            start = match.range.upperBound
            guard !isBalance(head, before: match.range.lowerBound),
                  let value = Int((match.text[2] ?? "").filter(\.isNumber)), value > 0 else { continue }
            found = (value, match.text[1] == "+")
            break
        }
        if found == nil {
            found = unsigned(in: head)
        }
        guard let found else { return nil }

        let transfer = memo.flatMap { readTransfer(in: String(VietnameseText.fold($0.text))) }
        let party = transfer.map { found.isIncome ? $0.fromName : $0.toName }
            ?? readParty(in: head, original: original, isIncome: found.isIncome)
        let description = message(of: memo?.text ?? "")
        return Transaction(
            amount: found.amount,
            isIncome: found.isIncome,
            payee: party.isEmpty ? payee(fromMemo: description) : party,
            memo: description,
            date: date(in: head, calendar: calendar),
            head: head,
            transfer: transfer
        )
    }

    private static func readTransfer(in folded: String) -> Transfer? {
        let name = #"(\p{L}[\p{L} ]*?)"#
        guard let match = VietnameseText.groups(
            #"\bct tu (\d{6,}) "# + name + #" toi (\d{6,}) "# + name + #" tai ([\p{L}\d ]+)"#, in: folded
        ) else { return nil }
        let parts = match.text.map { ($0 ?? "").trimmingCharacters(in: .whitespaces) }
        return Transfer(
            fromNumber: parts[1], fromName: parts[2].uppercased(),
            toNumber: parts[3], toName: parts[4].uppercased(), toBank: parts[5],
            fromBank: folded.hasPrefix("mbvcb") ? "vcb" : ""
        )
    }

    /// The memo as its sender wrote it: no reference codes in front, no
    /// account numbers behind. This is what ends up in synced notes.
    private static func message(of memo: String) -> String {
        memo.replacingOccurrences(of: #"(?i)[. ]*\bCT tu \d{6,}.*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^MBVCB(?:\.[A-Z0-9]*\d[A-Z0-9]*)+\."#, with: "", options: .regularExpression)
            .trimmingCharacters(in: trim)
    }

    // MARK: - Accounts

    /// How each bank names itself in its notifications, and how people name
    /// the account. Any other account is recognized by its own name.
    private static let banks = [
        #"\bmb(?: ?bank)?\b|\btk [\dx*]+ ?\| ?gd"#,
        #"\bvietcombank\b|\bvcb\b|\bsd tk \d"#,
        #"\btp ?bank\b"#,
        #"\bbidv\b"#,
        #"\bmomo\b"#,
    ]

    /// The one account `text` is about, by the first bank or account named in
    /// it. Nil when nothing is named, or two accounts share that bank.
    static func account(namedIn text: String, accounts: [(id: String, name: String)]) -> String? {
        let text = String(VietnameseText.fold(text))
        var first: (offset: Int, ids: [String])?
        func consider(_ pattern: String, _ ids: [String]) {
            guard !ids.isEmpty, let offset = VietnameseText.groups(pattern, in: text)?.range.lowerBound,
                  offset < first?.offset ?? .max else { return }
            first = (offset, ids)
        }
        let plain = accounts.map { (id: $0.id, name: String(VietnameseText.fold($0.name))) }
        for bank in banks {
            consider(bank, plain.filter { matches(bank, $0.name) }.map(\.id))
        }
        for account in plain where account.name.count >= 3 && !banks.contains(where: { matches($0, account.name) }) {
            consider(#"\b"# + NSRegularExpression.escapedPattern(for: account.name) + #"\b"#, [account.id])
        }
        return first.flatMap { $0.ids.count == 1 ? $0.ids[0] : nil }
    }

    /// An account by its number, from Card & Account Mappings.
    static func account(number: String, mappings: [String: String]) -> String? {
        let digits = number.filter(\.isNumber)
        guard digits.count >= 4 else { return nil }
        return mappings.filter { $0.key.count >= 4 && $0.key.allSatisfy(\.isNumber) && digits.hasSuffix($0.key) }
            .max { $0.key.count < $1.key.count }?.value
    }

    /// E-wallets write "Bạn đã thanh toán 50.000đ cho …": no sign, so a verb
    /// has to say which way the money went.
    private static func unsigned(in text: String) -> (amount: Int, isIncome: Bool)? {
        let notDone = #"\botp\b|ma xac (?:thuc|nhan)|verification code|yeu cau|nhac |den han|sap |uu dai|khuyen mai|voucher|qua tang|giam (?:ngay|den|toi)|len den|len toi|co hoi|\bmoi ban\b|chua thanh toan|cho xac nhan|dang xu ly"#
        guard !matches(notDone, text) else { return nil }
        let income = #"\bnhan (?:duoc |tien|\d)|ghi co|hoan tien|duoc hoan|nap tien vao vi|cong tien|duoc cong|\breceived\b"#
        let expense = #"thanh toan|giao dich thanh cong|chuyen (?:tien|khoan|\d|thanh cong)|da chuyen|\bmua\b|\brut\b|ghi no|\btru\b|chi tieu|nap tien dien thoai|\bgiam\b|\bpaid\b|\bspent\b"#
        let inAt = VietnameseText.groups(income, in: text)?.range.lowerBound
        let outAt = VietnameseText.groups(expense, in: text)?.range.lowerBound
        guard inAt != nil || outAt != nil else { return nil }
        var start = 0
        while let match = VietnameseText.groups(#"(?<![\p{L}\d.,])(\d{1,3}(?:[.,]\d{3})+|\d+)\s?(?:vnd|dong|d)\b"#, in: text, from: start) {
            start = match.range.upperBound
            guard !isBalance(text, before: match.range.lowerBound),
                  let value = Int((match.text[1] ?? "").filter(\.isNumber)), value > 0 else { continue }
            return (value, (inAt ?? .max) < (outAt ?? .max))
        }
        return nil
    }

    /// Whether the number at `offset` is labelled as a balance, limit or fee.
    private static func isBalance(_ text: String, before offset: Int) -> Bool {
        matches(#"(?:\bsd|\bsdc|\bsdkd|so du|balance|han muc|\bphi)(?:\s(?:cuoi|moi|hien tai|kha dung|kd|la|sau gd|con lai|vi))*\s?:?\s?$"#, String(text.prefix(offset).suffix(40)))
    }

    private static func memo(in folded: String, original: [Character]) -> (start: Int, text: String)? {
        guard let label = VietnameseText.groups(#"(?<![\p{L}\d])(?:nd(?:\s?gd)?|noi dung(?:\s(?:gd|ck|giao dich|chuyen khoan))?|loi nhan|mo ta)\s?[:.]\s?|(?<![\p{L}\d])ref\s?[:.]?\s"#, in: folded) else { return nil }
        var end = original.count
        if let stop = VietnameseText.groups(#"[|\n]|\bsd\s?:|so du\s?:?"#, in: folded, from: label.range.upperBound) {
            end = stop.range.lowerBound
        }
        let text = String(original[label.range.upperBound..<max(end, label.range.upperBound)])
        return (label.range.lowerBound, text.trimmingCharacters(in: trim))
    }

    /// "cho Highlands Coffee lúc 10:20", "từ NGUYEN VAN A", "tại CIRCLE K".
    private static func readParty(in folded: String, original: [Character], isIncome: Bool) -> String {
        let word = isIncome ? "tu" : "cho|tai|den|toi"
        let pattern = #"\b(?:"# + word + #")\s(?:(?:cua hang|nguoi nhan|so)\s)?(\p{L}[^|\n,;:]*?)(?=\s(?:luc|vao|ngay|so tien|thanh cong|voi|qua|bang|tu|cho|so du|ma|voi)\b|\s?[+-]?\d{1,3}(?:[.,]\d{3})+|\s[+-]|\.\s|\.?$|[|\n,;:!])"#
        var start = 0
        while let match = VietnameseText.groups(pattern, in: folded, from: start) {
            start = match.range.lowerBound + 2
            guard let name = match.text[1] else { continue }
            let lower = match.range.lowerBound + (match.text[0] ?? "").count - name.count
            // "TK 123 tại BIDV" is the user's own bank, and "đến ví", "cho bạn" nobody.
            if matches(#"^(?:ban|quy khach|tai khoan|tk|the|vi|so|mb|mbbank|bidv|vietcombank|vcb|tpbank|techcombank|momo|ngan hang)\b"#, name) {
                continue
            }
            return String(original[lower..<(lower + name.count)]).trimmingCharacters(in: trim)
        }
        return ""
    }

    /// Reference codes make every transfer's memo unique, which would add a
    /// new payee each time: drop them and the boilerplate around them.
    static func payee(fromMemo memo: String) -> String {
        let boilerplate: Set<String> = ["chuyen", "tien", "khoan", "ck", "ct", "gd", "tu", "toi", "den", "cho", "thanh", "toan", "tt", "qr", "ibft", "napas", "mbvcb", "ma", "giao", "dich", "ref", "fast", "trace"]
        let words = memo.split(whereSeparator: { $0.isWhitespace || ".,-_/;:".contains($0) })
            .filter { word in
                word.filter(\.isNumber).count < 3 && word.contains(where: \.isLetter)
                    && !boilerplate.contains(String(VietnameseText.fold(String(word))))
            }
        return words.prefix(6).joined(separator: " ")
    }

    static func date(in folded: String, calendar: Calendar) -> Date? {
        guard let match = VietnameseText.groups(#"(?<!\d)(\d{1,2})[/-](\d{1,2})[/-](\d{4}|\d{2})(?!\d)"#, in: folded),
              let day = match.text[1].flatMap({ Int($0) }), let month = match.text[2].flatMap({ Int($0) }),
              let year = match.text[3].flatMap({ Int($0) }) else { return nil }
        let parts = DateComponents(year: year < 100 ? 2000 + year : year, month: month, day: day, hour: 12)
        guard let date = calendar.date(from: parts), calendar.component(.day, from: date) == day,
              calendar.component(.month, from: date) == month else { return nil }
        return date
    }

    private static let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;:-|\""))

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        VietnameseText.groups(pattern, in: text) != nil
    }
}
