import Foundation
import Testing
import UIKit
@testable import Actuali

@MainActor
struct CategoryIconTests {
    @Test func everySymbolExists() {
        let offered = CategoryIcons.groups.flatMap(\.symbols)
        #expect(offered.filter { UIImage(systemName: $0) == nil } == [])
        #expect(Set(offered).count == offered.count)
    }

    @Test(arguments: [
        ("Ăn uống", "fork.knife"), ("Cà phê", "cup.and.saucer.fill"), ("Tiền điện", "bolt.fill"), ("Điện thoại", "iphone"),
        ("Nhà cửa", "house.fill"), ("Con cái", "figure.and.child.holdinghands"), ("Di chuyển", "bus.fill"), ("Groceries", "cart.fill"),
        ("Hiếu hỉ", "envelope.open.fill"), ("General", "square.grid.2x2.fill"), ("Xyz", "tag.fill"),
    ])
    func aNameSuggestsItsIcon(name: String, symbol: String) {
        let icon = CategoryIcons.suggested(for: name)
        #expect(icon.symbol == symbol)
        #expect(UIImage(systemName: icon.symbol) != nil)
        #expect(icon == CategoryIcons.suggested(for: name))
    }

    @Test func aLeadingEmojiIsTheIcon() {
        #expect(CategoryIcons.emoji(in: "🍜 Ăn uống") == "🍜")
        #expect(CategoryIcons.nameWithoutEmoji("🍜 Ăn uống") == "Ăn uống")
        #expect(CategoryIcons.nameWithoutEmoji("🍜") == "🍜")
        #expect(CategoryIcons.emoji(in: "1 năm") == nil)
        #expect(CategoryIcons.nameWithoutEmoji("Ăn uống") == "Ăn uống")
    }

    @Test func aChosenIconIsKeptAndReset() {
        let icon = CategoryIcon(symbol: "star.fill", color: "red")
        let data = CategoryIcons.setting(icon, for: "a", in: Data())
        #expect(CategoryIcons.load(data) == ["a": icon])
        #expect(CategoryIcons.load(CategoryIcons.setting(nil, for: "a", in: data)).isEmpty)
    }

    @Test func iconsAreFoundInVietnameseToo() {
        #expect(CategoryIcons.available(matching: "thú cưng").first?.symbols.contains("dog.fill") == true)
        #expect(CategoryIcons.available(matching: "airplane").flatMap(\.symbols).contains("airplane"))
        #expect(CategoryIcons.available(matching: "zzzz").isEmpty)
    }
}
