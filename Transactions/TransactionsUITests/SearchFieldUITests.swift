import XCTest

/// The search field in the pinned bar takes text, filters the list, and lets go of the keyboard on a tap outside.
final class SearchFieldUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testSearchTakesTextAndTapOutsideDismissesKeyboard() {
        checkSearch(pinned: false)
    }

    func testSearchWhilePinned() {
        checkSearch(pinned: true)
    }

    private func checkSearch(pinned: Bool) {
        let app = XCUIApplication()
        app.launchArguments += ["-exampleData", "YES", "-initialTab", "overview", "-AppleLanguages", "(sv)", "-AppleLocale", "sv_SE"]
        if pinned { app.launchArguments += ["-scrolledToEnd", "YES"] }
        app.launch()

        let field = app.textFields["Sök"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "No keyboard")
        field.typeText("Pizza")
        XCTAssertEqual(field.value as? String, "Pizza", "The field didn't keep the text")
        XCTAssertTrue(app.staticTexts["Restaurang · Pizza"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Livsmedel · Willys"].exists, "The list isn't filtered")

        // A tap above the keyboard, outside the bar, lets go of the keyboard.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)).tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.keyboards.firstMatch)
        waitForExpectations(timeout: 5)
    }
}
