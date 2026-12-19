import Foundation
import Testing
@testable import Actuali

struct SpokenTransactionTests {
    @Test(arguments: [("ví MoMo", "MoMo"), ("thẻ MB", "MB"), ("tài khoản Vietcombank", "Vietcombank"), ("tiền mặt", "Cash"), ("BIDV", "BIDV"), ("ví", "ví")])
    func accountIsFoundInWhatWasSaid(spoken: String, hint: String) {
        #expect(SpokenTransaction.accountHint(spoken) == hint)
    }

    @Test func categoryMatchesOnlyWhenItIsClear() {
        let names = ["Ăn uống", "Đi lại", "Ăn vặt", "Nhà cửa"]
        #expect(SpokenTransaction.match("an uong", in: names) == 0)
        #expect(SpokenTransaction.match("Nhà", in: names) == 3)
        #expect(SpokenTransaction.match("ăn", in: names) == nil)
        #expect(SpokenTransaction.match("xăng xe", in: names) == nil)
        #expect(SpokenTransaction.match("", in: names) == nil)
    }

    @Test(arguments: [
        ("10k bim bim", 10000, "bim bim"), ("20k trà sữa", 20000, "trà sữa"), ("gà rán 40 nghìn", 40000, "gà rán"),
        ("1tr2 giày", 1_200_000, "giày"), ("10000 bim bim", 10000, "bim bim"), ("50.000đ, xăng", 50000, "xăng"),
    ])
    func aListEntryIsItsAmountAndName(spoken: String, amount: Int, name: String) {
        let item = SpokenTransaction.item(spoken)
        #expect(item?.cents == amount * 100)
        #expect(item?.name == name)
    }

    @Test func anEntryWithoutAnAmountIsRefused() {
        #expect(SpokenTransaction.item("trà sữa") == nil)
        #expect(SpokenTransaction.item("2 trà sữa") == nil)
    }

    @Test func dollarsAreNeverSavedAsDong() {
        #expect(SpokenTransaction.isForeign("USD", budgetCurrency: "VND"))
        #expect(!SpokenTransaction.isForeign("vnd", budgetCurrency: "VND"))
        #expect(!SpokenTransaction.isForeign(nil, budgetCurrency: "VND"))
        #expect(!SpokenTransaction.isForeign("", budgetCurrency: "VND"))
    }

    @Test func questionReadsBackWhatWillBeSaved() throws {
        let now = Date()
        #expect(SpokenTransaction.question(amount: "60.000đ", payee: "Grab", account: "MoMo", isIncome: false, date: now, vietnamese: true) == "Chi 60.000đ, Grab, MoMo. Lưu nhé?")
        let past = try #require(Calendar.current.date(from: DateComponents(year: 2025, month: 3, day: 4, hour: 12)))
        #expect(SpokenTransaction.question(amount: "1đ", payee: "", account: "MB", isIncome: true, date: past, vietnamese: true) == "Nhận 1đ, MB, ngày 4 tháng 3. Lưu nhé?")
    }
}
