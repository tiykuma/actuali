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
        func claim(_ text: String, within window: TimeInterval = 30, after: TimeInterval = 0) -> Bool {
            RecentNotifications.claim(text, within: window, now: now.addingTimeInterval(after), defaults: defaults)
        }
        #expect(claim("a"))
        #expect(!claim("a", after: 5))
        #expect(claim("b"))
        #expect(!claim("b", within: 3600, after: 300))
        #expect(claim("a", after: 300))
        RecentNotifications.release("a", defaults: defaults)
        #expect(claim("a", after: 301))
    }

    @Test func twoAutomationsForOneNotificationShareAKey() {
        let body = "TK 03xxx789|GD: -2,000VND 20/12/26 00:13 |SD: 480,803VND|DEN: TRAN THI MAI - PSP123|ND: TRAN THI MAI chuyen tien"
        func key(_ text: String, _ account: String = "mb") -> String {
            RecentNotifications.key(for: text, accountId: account)
        }
        #expect(key(body) == key("MB Bank\nThông báo biến động số dư\n" + body))
        #expect(key(body) != key(body, "tp"))
        #expect(key(body) != key(body.replacingOccurrences(of: "480,803", with: "478,803")))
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

    // MARK: - Which account, and transfers between one's own

    private let tpbankIn = "(TPBank): 19/12/26;22:47\nTK: xxxx4567890\nPS:+3.000VND\nSD: 3.027VND\nSD KHA DUNG: 3.027VND\nND: MBVCB.11122233344.1234ABCDEFGH.TRAN THI MAI chuyen tien.CT tu 1012345678 TRAN THI MAI toi 00987654321 TRAN THI MAI tai TPBANK\nSO GD: 31"
    private let vcbOut = "Số dư TK VCB 1012345678 -1,000 VND lúc 19-12-2026 22:45:57. Số dư 142,308 VND. Ref MBVCB.11122233345.123456.TRAN THI MAI chuyen tien.CT tu 1012345678 TRAN THI MAI toi 0987654321 TRAN THI MAI tai MB"
    private let rules = [
        BankRule(keywords: "TPBank", accountId: "tp", amountPattern: #"PS:\s*([+-])([\d.]+)"#),
        BankRule(keywords: "VCB, Vietcombank, MBVCB", accountId: "vcb", amountPattern: #"TK VCB\s+\d+\s+([+-])([\d,]+)"#),
        BankRule(keywords: "MB", accountId: "mb", amountPattern: #"GD:\s*([+-])([\d,]+)"#),
        BankRule(keywords: "MoMo", accountId: "momo", amountPattern: #"([\d.]+)đ"#, incomeWords: "nhận"),
    ]

    @Test func aRuleReadsItsOwnBankAndKeepsNumbersOutOfNotes() throws {
        let incoming = try #require(BankRule.match(tpbankIn, in: rules))
        #expect(incoming.rule.accountId == "tp")
        #expect(incoming.found.amount == 3000)
        #expect(incoming.found.isIncome)
        // No payee regex: unsure names stay out of the payee.
        #expect(incoming.found.payee == "")
        #expect(incoming.found.party == "TRAN THI MAI")
        #expect(incoming.found.memo == "TRAN THI MAI chuyen tien")
        let source = try #require(incoming.found.transfer)
        #expect(source.isOwn)
        #expect(BankRule.accountId(bank: source.fromBank, number: source.fromNumber, in: rules) == "vcb")

        let outgoing = try #require(BankRule.match(vcbOut, in: rules))
        #expect(outgoing.rule.accountId == "vcb")
        #expect(outgoing.found.amount == 1000)
        #expect(!outgoing.found.isIncome)
        let target = try #require(outgoing.found.transfer)
        #expect(BankRule.accountId(bank: target.toBank, number: target.toNumber, in: rules) == "mb")
    }

    @Test func withoutASignIncomeWordsDecide() {
        #expect(BankRule.match("MoMo\nBạn vừa nhận được 100.000đ từ Nam", in: rules)?.found.isIncome == true)
        #expect(BankRule.match("MoMo\nBạn đã thanh toán 45.000đ cho Circle K", in: rules)?.found.isIncome == false)
    }

    @Test func nothingIsReadWithoutARuleForIt() {
        #expect(BankRule.match(tpbankIn, in: []) == nil)
        #expect(BankRule.match("BIDV\nPS:+3.000VND", in: rules) == nil)
        #expect(BankRule.match("TPBank\nPS:-3.000VND giao dịch không thành công", in: rules) == nil)
        #expect(BankRule.match("TPBank\nƯu đãi đến 50.000đ", in: rules) == nil)
    }

    @Test func customPayeeAndNotesWinAndTwoAccountsSplitByDigits() {
        let two = [("7890", "a"), ("1111", "b")].map {
            BankRule(keywords: $0.0, accountId: $0.1, amountPattern: #"PS:\s*([+-])([\d.]+)"#, payeePattern: #"SO GD: (\d+)"#, notesPattern: "khong co")
        }
        let match = BankRule.match(tpbankIn, in: two)
        #expect(match?.rule.accountId == "a")
        #expect(match?.found.payee == "31")
        #expect(match?.found.memo == "")
    }

    @Test func aDraftFromASampleReadsThatSample() {
        for (sample, amount) in [
            (tpbankIn, 3000), (vcbOut, 1000), ("MB Bank\nTK 03xxx789|GD: -1,250,000VND 19/12/26 10:20|SD: 549,400VND", 1_250_000),
            ("MoMo\nBạn đã thanh toán 45.000đ cho Circle K", 45000),
        ] {
            var rule = BankRule()
            rule.fillIn(from: sample)
            #expect(BankRule.isValid(rule.amountPattern))
            #expect(rule.read(sample)?.amount == amount, "\(rule.amountPattern)")
        }
        var kept = BankRule(keywords: "x", amountPattern: "y")
        kept.fillIn(from: tpbankIn)
        #expect(kept.keywords == "x")
        #expect(kept.amountPattern == "y")
    }

    @Test func rulesAndUnreadTextsAreStored() throws {
        let suite = "VietnameseCaptureTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        BankRule.save(rules, budgetId: "b", defaults: defaults)
        #expect(BankRule.load(budgetId: "b", defaults: defaults) == rules)
        #expect(BankRule.load(budgetId: "other", defaults: defaults).isEmpty)
        UnreadNotifications.add("GD 5.000", defaults: defaults)
        UnreadNotifications.add("GD 5.000", defaults: defaults)
        UnreadNotifications.add("Ma OTP 123456", defaults: defaults)
        #expect(UnreadNotifications.load(defaults: defaults) == ["GD 5.000"])
        UnreadNotifications.remove("GD 5.000", defaults: defaults)
        #expect(UnreadNotifications.load(defaults: defaults).isEmpty)
    }

    @Test func aRuleSavedWithADefaultCategoryStillLoads() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","keywords":"MB","accountId":"mb","amountPattern":"x","incomeWords":"","payeePattern":"","notesPattern":"","sample":"","categoryId":"c"}"#
        let rule = try JSONDecoder().decode(BankRule.self, from: Data(old.utf8))
        #expect(rule.keywords == "MB")
    }

    @Test func mbNamesTheOtherPartyOutsideTheNote() {
        let rule = BankRule(
            keywords: "MB, 03xxx789", accountId: "mb", amountPattern: #"GD:\s*([+-])\s*([\d.,]+)"#,
            payeePattern: #"(?:DEN|TU):\s*([^|]+?)\s*-\s*\d|ND:\s*([^|]+)"#,
            notesPattern: #"ND:\s*(?:MBCT\s+)?([^|]+?)(?:\s+\w+/\d+)?\s*$"#
        )
        let text = "Thông báo biến động số dư\nTK 03xxx789|GD: -3,000VND 20/12/26 00:05 |SD: 484,803VND|DEN: TRAN THI MAI - 00987654321|ND: MBCT TRAN THI MAI chuyen tien S2ABCDEF/012345"
        let found = BankRule.match(text, in: [rule])?.found
        #expect(found?.amount == 3000)
        #expect(found?.isIncome == false)
        #expect(found?.payee == "TRAN THI MAI")
        #expect(found?.memo == "TRAN THI MAI chuyen tien")
    }

    @Test func aBanksUnaccentedPayeeFindsTheKnownOne() {
        let known = ["Nguyễn Văn An", "Lân", "Lan Anh", "Lần"]
        #expect(BankRule.knownPayee("NGUYEN VAN AN", among: known) == "Nguyễn Văn An")
        #expect(BankRule.knownPayee("LAN", among: known) == "LAN")
        #expect(BankRule.knownPayee("Nguyên Văn An", among: known) == "Nguyên Văn An")
        #expect(BankRule.knownPayee("lan anh", among: known) == "lan anh")
        #expect(BankRule.knownPayee("", among: known) == "")
    }

    @Test func ownNameIsTheOtherPartysNotTheSendersNote() {
        func found(_ payee: String, _ memo: String, income: Bool) -> BankNotificationParser.Transaction {
            .init(amount: 2000, isIncome: income, payee: payee, memo: memo)
        }
        let me = "Trần Thị Mai, MAI TRAN"
        #expect(found("TRAN THI MAI", "", income: false).isOwn(names: me))
        #expect(found("Tran Thi Mai", "", income: true).isOwn(names: me))
        #expect(found("", "MBCT TRAN THI MAI chuyen tien", income: true).isOwn(names: me))
        #expect(!found("LE VAN NAM", "TRAN THI MAI chuyen tien", income: false).isOwn(names: me))
        #expect(!found("TRAN THI MAIA", "", income: true).isOwn(names: me))
        #expect(!found("TRAN THI MAI", "", income: true).isOwn(names: ""))
    }

    @Test func theSecondBankFindsTheFirstOnesHalf() throws {
        let suite = "VietnameseCaptureTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        func take(_ cents: Int, _ account: String, other: String? = nil, budget: String? = "b", after: TimeInterval = 60) -> String? {
            HalfTransfer.take(
                completing: cents, in: account, other: other, budgetId: budget,
                now: now.addingTimeInterval(after), defaults: defaults
            )?.transactionId
        }
        for id in ["t1", "t2"] {
            HalfTransfer.remember(
                HalfTransfer(transactionId: id, budgetId: "b", accountId: "mb", cents: -200_000, at: now), defaults: defaults
            )
        }
        #expect(take(200_000, "mb") == nil)
        #expect(take(-200_000, "momo") == nil)
        #expect(take(300_000, "momo") == nil)
        #expect(take(200_000, "momo", other: "vcb") == nil)
        #expect(take(200_000, "momo", budget: "other") == nil)
        #expect(take(200_000, "momo") == "t1")
        #expect(take(200_000, "momo", after: 4000) == nil)
        #expect(take(200_000, "momo", other: "mb") == "t2")
        #expect(take(200_000, "momo") == nil)
    }

    @Test func keywordsNamePayeesFirstMatchWins() throws {
        let keywords = [PayeeKeyword(keyword: "momo-cashin", payee: "MoMo"), PayeeKeyword(keyword: " AP-CASHIN ", payee: "Shopee ")]
        #expect(PayeeKeyword.payee(for: "ND: MOMO-CASHIN 0987 Nap tien", in: keywords) == "MoMo")
        #expect(PayeeKeyword.payee(for: "ND: ap-cashin.12345", in: keywords) == "Shopee")
        #expect(PayeeKeyword.payee(for: "ND: chuyen tien", in: keywords) == nil)
        #expect(PayeeKeyword.payee(for: "anything", in: [PayeeKeyword(keyword: " ", payee: "X")]) == nil)
        #expect(PayeeKeyword.draft(from: "MOMO-CASHIN 0987654 nap tien") == "MOMO-CASHIN")
        #expect(PayeeKeyword.draft(from: "12345 ap-cashin") == "ap-cashin")

        let suite = "VietnameseCaptureTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        PayeeKeyword.add(keywords[0], budgetId: "b", defaults: defaults)
        PayeeKeyword.add(PayeeKeyword(keyword: "MoMo-CashIn", payee: "Ví MoMo"), budgetId: "b", defaults: defaults)
        #expect(PayeeKeyword.load(budgetId: "b", defaults: defaults).map(\.payee) == ["Ví MoMo"])
        #expect(PayeeKeyword.load(budgetId: "c", defaults: defaults).isEmpty)
    }

    @Test func aTransferToSomeoneElseIsNotOnesOwn() throws {
        let other = vcbOut.replacingOccurrences(of: "0987654321 TRAN THI MAI", with: "0987654321 LE VAN NAM")
        let found = try #require(BankRule.match(other, in: rules)?.found)
        #expect(found.transfer?.isOwn == false)
        #expect(found.payee == "")
        #expect(found.party == "LE VAN NAM")
    }

    @Test @MainActor func theTwoSidesOfATransferPairOnce() throws {
        let suite = "VietnameseCaptureTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        #expect(!RecentNotifications.settle("x|out", now: now, defaults: defaults))
        RecentNotifications.expect("x|out", now: now, defaults: defaults)
        RecentNotifications.expect("x|out", now: now, defaults: defaults)
        #expect(RecentNotifications.settle("x|out", now: now.addingTimeInterval(60), defaults: defaults))
        #expect(RecentNotifications.settle("x|out", now: now.addingTimeInterval(61), defaults: defaults))
        #expect(!RecentNotifications.settle("x|out", now: now.addingTimeInterval(62), defaults: defaults))
        RecentNotifications.expect("x|out", now: now, defaults: defaults)
        #expect(!RecentNotifications.settle("x|out", now: now.addingTimeInterval(4000), defaults: defaults))
    }
}
