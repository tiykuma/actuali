import Foundation
import Testing
@testable import Actuali

struct VietnameseCaptureTests {
    // MARK: - Amounts

    @Test(arguments: [
        ("50k", 50000), ("50 nghìn", 50000), ("35 ngàn", 35000), ("50.000đ", 50000), ("50,000 VND", 50000),
        ("1tr2", 1_200_000), ("1 triệu 250 nghìn", 1_250_000), ("1 triệu 2", 1_200_000),
        ("2 củ rưỡi", 2_500_000), ("1,5 triệu", 1_500_000), ("3.500.000đ", 3_500_000),
    ])
    func amounts(text: String, expected: Int) {
        #expect(VietnameseText.firstAmount(in: text)?.value == expected)
    }

    // MARK: - Spoken and typed entries

    private let accounts = ["Cash", "MB", "Vietcombank", "MoMo"].map {
        Account(id: $0, name: $0, type: .checking, offBudget: false, closed: false, sortOrder: 0, balance: 0)
    }

    @Test(arguments: [
        ("ăn trưa 50k bằng MoMo", 50000, "ăn trưa", "MoMo", "", false),
        ("hôm qua ăn phở 50 nghìn ở quán Thìn bằng MB", 50000, "quán Thìn", "MB", "ăn phở", false),
        ("đổ xăng 1,5 triệu bằng tiền mặt", 1_500_000, "đổ xăng", "Cash", "", false),
        ("trả nợ anh Tú 500k qua MB", 500_000, "nợ anh Tú", "MB", "", false),
        ("35.000 đồng trà đá tiền mặt", 35000, "trà đá", "Cash", "", false),
        ("nhận 2 củ rưỡi từ mẹ vào MB", 2_500_000, "mẹ", "MB", "", true),
        ("mẹ cho 500k vào Vietcombank", 500_000, "mẹ", "Vietcombank", "", true),
    ])
    func entries(text: String, amount: Int, payee: String, account: String, notes: String, isIncome: Bool) {
        let draft = TransactionTextParser.draft(text, accounts: accounts, categories: [])
        #expect(draft.amountCents == amount * 100)
        #expect(draft.payee == payee)
        #expect(draft.accountId == account)
        #expect(draft.notes == notes)
        #expect(draft.isIncome == isIncome)
        #expect(Calendar.current.isDateInYesterday(draft.date) == text.contains("hôm qua"))
    }

    // MARK: - Notifications

    @Test(arguments: [
        ("SD TK 0123456789 -50,000VND luc 19-12-2026 10:20:30. SD 133,308VND. Ref MBVCB.123456789.NGUYEN THI A chuyen tien", 50000, false, "NGUYEN THI A"),
        ("TK 03xxx789|GD: -1,250,000VND 19/12/26 10:20|SD: 549,400VND|ND: HIGHLANDS COFFEE QR 8812736", 1_250_000, false, "HIGHLANDS COFFEE"),
        ("(TPBank): 19/12/26;10:20 TK: xxxx12345 PS:+50.000VND SD: 133.000VND ND: Grab", 50000, true, "Grab"),
        ("Bạn đã thanh toán thành công 45.000đ cho Circle K lúc 10:20", 45000, false, "Circle K"),
        ("Bạn vừa nhận được 100.000đ từ Nguyễn Văn An. Lời nhắn: tiền cơm -200.000đ", 100_000, true, "Nguyễn Văn An"),
    ])
    func notifications(text: String, amount: Int, isIncome: Bool, payee: String) {
        let found = BankNotificationParser.parse(text)
        #expect(found?.amount == amount)
        #expect(found?.isIncome == isIncome)
        #expect(found?.payee == payee)
    }

    @Test(arguments: [
        "Ma OTP 123456 cho giao dich 500,000VND tai SHOPEE. Khong chia se.",
        "Ưu đãi hot! Giảm đến 50.000đ khi thanh toán bằng MoMo",
        "Giao dịch không thành công -50,000VND",
        "Thanh toán hóa đơn điện 350.000đ đến hạn ngày 20/12/2026",
        "Đăng nhập mới lúc 19-12-2026",
        "Số dư tài khoản: 549,400VND",
    ])
    func ignoresWhatIsNotATransaction(text: String) {
        #expect(BankNotificationParser.parse(text) == nil)
    }

    @Test @MainActor func aRepeatedNotificationIsClaimedOnce() throws {
        let suite = "VietnameseCaptureTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        #expect(RecentNotifications.claim("a", now: now, defaults: defaults))
        #expect(!RecentNotifications.claim("a", now: now.addingTimeInterval(5), defaults: defaults))
        #expect(RecentNotifications.claim("b", now: now, defaults: defaults))
        #expect(RecentNotifications.claim("a", now: now.addingTimeInterval(300), defaults: defaults))
        RecentNotifications.release("a", defaults: defaults)
        #expect(RecentNotifications.claim("a", now: now.addingTimeInterval(301), defaults: defaults))
    }

    // MARK: - Bills

    @Test func billTotalIsNotTheColumnHeadingOrCashGiven() async throws {
        let bill = "HIGHLANDS COFFEE\n123 Trần Đại Nghĩa\nHÓA ĐƠN BÁN HÀNG\nNgày: 18/12/2026 09:12\nTên món SL Thành tiền\nPhin sữa đá 1 35.000\nBánh mì 1 25.000\nTổng cộng\n60.000\nTiền khách đưa 100.000"
        let parsed = try await SharedTransaction.parse(bill)
        #expect(parsed.amount == 60000)
        #expect(parsed.payee == "HIGHLANDS COFFEE")
        #expect(parsed.sourceCurrencyCode == "VND")
        #expect(!parsed.isIncome)
    }

    @Test func transferScreenshot() async throws {
        let parsed = try await SharedTransaction.parse("Giao dịch thành công\n250,000 VND\n10:20 19/12/2026\nTên người nhận\nTRAN THI LAN\nSố tài khoản\n0123456789")
        #expect(parsed.amount == 250_000)
        #expect(parsed.payee == "TRAN THI LAN")
        #expect(!parsed.isIncome)
    }

    // MARK: - Categories and whole đồng

    private let offered = [AICategory(id: "a1", name: "Sinh hoạt: Ăn uống"), AICategory(id: "b2", name: "Sinh hoạt: Đi lại")]

    @Test func aPickedCategoryIsOneTheBudgetHas() throws {
        let prompt = try CategoryPickerAI.prompt(for: "Grab", categories: offered)
        #expect(prompt.text.contains("Sinh hoạt: Đi lại"))
        #expect(!prompt.text.contains("b2"))
        #expect(CategoryPickerAI.decode(#"{"category":"Sinh hoạt: Đi lại"}"#, categories: offered) == "b2")
        #expect(CategoryPickerAI.decode(#"{"category":"Invented"}"#, categories: offered) == nil)
        #expect(CategoryPickerAI.decode(#"{"category":"None of these"}"#, categories: offered) == nil)
        #expect(CategoryPickerAI.decode("", categories: offered) == nil)
    }

    @Test func receiptLinesStayInWholeDong() async {
        let order = ReceiptOrder(payee: "", date: nil, totalCents: 10_000_000, items: ["a", "b", "c"].map {
            ReceiptItem(name: $0, amountCents: 1_000_000, categoryId: nil)
        })
        let drafts = await ReceiptImport.drafts(for: [order], accountId: "cash", unit: 100) { _ in [] }
        #expect(drafts.first?.newAccountId == "cash")
        let amounts = drafts.first?.lines.map(\.amountCents) ?? []
        #expect(amounts.reduce(0, +) == 10_000_000)
        #expect(amounts.allSatisfy { $0.isMultiple(of: 100) })
    }
}
