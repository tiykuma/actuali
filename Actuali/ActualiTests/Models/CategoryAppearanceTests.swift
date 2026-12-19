import Foundation
import Testing
import UIKit
@testable import Actuali

@MainActor
struct CategoryAppearanceTests {
    @Test(arguments: [
        ("Ăn uống", "fork.knife"), ("Cà phê", "cup.and.saucer.fill"), ("Tiền điện", "bolt.fill"), ("Điện thoại", "iphone"),
        ("Nhà cửa", "house.fill"), ("Con cái", "figure.and.child.holdinghands"), ("Di chuyển", "bus.fill"), ("Groceries", "cart.fill"),
        ("Hiếu hỉ", "envelope.open.fill"), ("General", "square.grid.2x2.fill"), ("Xyz", "tag.fill"), ("Houseware & Cleaning", "bubbles.and.sparkles.fill"), ("Dates & Outings", "heart.fill"),
    ])
    func aNameSuggestsItsIcon(name: String, symbol: String) {
        let icon = CategoryAppearance.suggested(for: name)
        #expect(icon.symbol == symbol)
        #expect(UIImage(systemName: icon.symbol) != nil)
        #expect(icon == CategoryAppearance.suggested(for: name))
    }

    @Test func aLeadingEmojiIsTheIcon() {
        #expect(CategoryAppearance.emoji(in: "🍜 Ăn uống") == "🍜")
        #expect(CategoryAppearance.nameWithoutEmoji("🍜 Ăn uống") == "Ăn uống")
        #expect(CategoryAppearance.nameWithoutEmoji("🍜") == "🍜")
        #expect(CategoryAppearance.emoji(in: "1 năm") == nil)
        #expect(CategoryAppearance.nameWithoutEmoji("Ăn uống") == "Ăn uống")
    }

    @Test func aChosenColorIsKept() {
        let data = CategoryAppearance.choosing("red", for: "a", in: Data())
        #expect(CategoryAppearance.chosenColors(data) == ["a": "red"])
        #expect(CategoryAppearance.chosenColors(CategoryAppearance.choosing("blue", for: "b", in: data)) == ["a": "red", "b": "blue"])
    }
}
