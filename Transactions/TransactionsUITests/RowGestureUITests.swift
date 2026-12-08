import XCTest

/// Rows in the feed: a vertical drag that starts on a row scrolls the list without opening the editor, a plain tap
/// opens it. The user's own rows ("Jag") open editable, the partner's read-only.
final class RowGestureUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-exampleData", "YES", "-initialTab", "overview", "-AppleLanguages", "(sv)", "-AppleLocale", "sv_SE"]
        app.launch()
    }

    private var editor: XCUIElement { app.navigationBars["Redigera"] }

    func testDragOnRowScrollsWithoutOpeningEditor() {
        let first = app.staticTexts["November 2026"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        let before = first.frame.minY

        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))

        XCTAssertFalse(editor.waitForExistence(timeout: 2), "A drag opened the editor")
        XCTAssertLessThan(first.frame.minY, before - 50, "The list didn't scroll")
    }

    func testTapOpensEditor() {
        let title = app.staticTexts["Livsmedel · ICA Maxi"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
    }

    func testPartnersTransactionOpensReadOnly() {
        let title = app.staticTexts["Livsmedel · Willys"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        XCTAssertTrue(app.navigationBars["Transaktion"].waitForExistence(timeout: 3), "Kim's transaction isn't read-only")
        XCTAssertFalse(app.buttons["Spara"].exists)
    }
}
