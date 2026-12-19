import XCTest

/// Going over what is waiting for a category one transaction at a time.
final class TransactionReviewUITests: XCTestCase {
    /// The build prints these, so the layout can be checked without Xcode.
    @MainActor
    private func printScreen(_ name: String) {
        let image = XCUIScreen.main.screenshot().image
        let size = CGSize(width: 420, height: 420 * image.size.height / image.size.width)
        let small = UIGraphicsImageRenderer(size: size, format: { $0.scale = 1; return $0 }(UIGraphicsImageRendererFormat()))
            .jpegData(withCompressionQuality: 0.6) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        print("SCREEN \(name) \(small.base64EncodedString())")
    }

    @MainActor
    func testTickingWithoutACategoryIsReviewedAndCrossingIsNot() {
        let app = XCUIApplication()
        app.launchArguments = ["-loadDemoData", "-seedUncategorized", "-initialTab", "1", "-uncategorizedTapAction", "transactionEditor"]
        app.launch()

        let bar = app.descendants(matching: .any).matching(identifier: "budgetUncategorized").firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 30))
        bar.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Whole Foods'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        printScreen("waiting")

        row.tap()
        let position = app.staticTexts["review.position"]
        XCTAssertTrue(position.waitForExistence(timeout: 10))
        XCTAssertEqual(position.label, "1 of 1")
        XCTAssertFalse(app.buttons["addTransaction.save"].exists)
        XCTAssertFalse(app.buttons["review.back"].isEnabled)
        printScreen("review")

        // Crossed: still waiting.
        app.buttons["review.postpone"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["All Reviewed"].exists)

        // Ticked without a category: settled, but still listed as such.
        row.tap()
        XCTAssertTrue(app.buttons["review.approve"].waitForExistence(timeout: 10))
        app.buttons["review.approve"].tap()
        XCTAssertTrue(app.staticTexts["All Reviewed"].waitForExistence(timeout: 10))
        XCTAssertTrue(row.exists)
        printScreen("done")
    }

    @MainActor
    func testPickingInTheGridSavesOnTick() {
        let app = XCUIApplication()
        app.launchArguments = ["-loadDemoData", "-seedUncategorized", "-initialTab", "1", "-uncategorizedTapAction", "transactionEditor"]
        app.launch()

        let bar = app.descendants(matching: .any).matching(identifier: "budgetUncategorized").firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 30))
        bar.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Whole Foods'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let cell = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'categoryGrid.'")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10))
        cell.tap()
        XCTAssertTrue(cell.isSelected)
        printScreen("picked")
        app.buttons["review.approve"].tap()
        XCTAssertTrue(app.staticTexts["All Reviewed"].waitForExistence(timeout: 10))
        XCTAssertFalse(row.exists)
    }
}
