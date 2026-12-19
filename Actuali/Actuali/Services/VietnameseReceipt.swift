import Foundation

/// Finds the total, shop and date in text recognized from a Vietnamese bill
/// or a transfer confirmation screenshot. Queued for review, never logged directly.
enum VietnameseReceipt {
    struct Fields: Equatable {
        var amount: Int
        var payee: String?
        var date: Date?
        var isIncome: Bool
    }

    /// Most specific first: "thành tiền" also heads the line-item column.
    private static let totals = [
        #"tong (?:so tien )?thanh toan|khach (?:can|phai) tra|phai thanh toan|can thanh toan"#,
        #"tong cong|tong tien|tong so tien|tong hoa don"#,
        #"so tien(?: giao dich| chuyen)?|thanh tien|tien thanh toan|\btong\b"#,
    ]

    static func fields(in text: String) -> Fields? {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let folded = lines.map { String(VietnameseText.fold($0)) }
        let date = BankNotificationParser.date(in: folded.joined(separator: "\n"), calendar: .current)

        for label in totals {
            // Totals sit at the bottom, below any column heading of the same name.
            for i in folded.indices.reversed() {
                guard let match = VietnameseText.groups(label, in: folded[i]) else { continue }
                // Recognition often puts the price on a line of its own after the label.
                let candidates = [String(folded[i].dropFirst(match.range.upperBound))] + folded.dropFirst(i + 1).prefix(2)
                if let amount = candidates.lazy.compactMap(price).first {
                    return Fields(amount: amount, payee: payee(lines, folded), date: date, isIncome: false)
                }
            }
        }
        if VietnameseText.isVietnamese(text), let transfer = BankNotificationParser.parse(text) {
            return Fields(
                amount: transfer.amount, payee: labelledPayee(lines, folded) ?? (transfer.payee.isEmpty ? nil : transfer.payee),
                date: transfer.date, isIncome: transfer.isIncome
            )
        }
        return nil
    }

    static func price(_ line: String) -> Int? {
        guard let match = VietnameseText.groups(#"(?<![\d/:-])(\d{1,3}(?:[.,\s]\d{3})+|\d{4,9})(?:[.,]00)?(?![\d/:-])"#, in: line),
              let value = Int((match.text[1] ?? "").filter(\.isNumber)), value >= 1000 else { return nil }
        return value
    }

    private static let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;:-|*="))

    private static func labelledPayee(_ lines: [String], _ folded: [String]) -> String? {
        for i in folded.indices {
            guard let label = VietnameseText.groups(#"^\s*(?:ten )?(?:nguoi nhan|nguoi thu huong|don vi ban(?: hang)?|cua hang)\b\s*:?"#, in: folded[i]) else { continue }
            let rest = String(Array(lines[i].precomposedStringWithCanonicalMapping).dropFirst(label.range.upperBound)).trimmingCharacters(in: trim)
            let name = rest.isEmpty && i + 1 < lines.count ? lines[i + 1].trimmingCharacters(in: trim) : rest
            if name.contains(where: \.isLetter) {
                return name
            }
        }
        return nil
    }

    private static func payee(_ lines: [String], _ folded: [String]) -> String? {
        if let name = labelledPayee(lines, folded) {
            return name
        }
        // Otherwise the shop's name heads the bill.
        let notAName = #"hoa don|phieu|bill|receipt|thanh cong|giao dich|dia chi|\bdc\b|\bsdt\b|hotline|\bngay\b|xin chao|wifi|\btel\b|^so\b"#
        return folded.indices.prefix(5).first {
            folded[$0].filter(\.isLetter).count >= 3 && folded[$0].filter(\.isNumber).count < 4
                && VietnameseText.groups(notAName, in: folded[$0]) == nil
                && VietnameseText.groups(totals.joined(separator: "|"), in: folded[$0]) == nil
        }.map { lines[$0].trimmingCharacters(in: trim) }
    }
}

extension VietnameseReceipt {
    static func parse(_ text: String) -> ParsedMessage? {
        guard let fields = fields(in: text) else { return nil }
        return ParsedMessage(
            amount: Double(fields.amount), sourceCurrencyCode: "VND", payee: fields.payee,
            cardHint: nil, date: fields.date, isIncome: fields.isIncome, rawText: ""
        )
    }
}
