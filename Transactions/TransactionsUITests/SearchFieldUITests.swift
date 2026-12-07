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
        app.launch()

        let field = app.textFields["Sök"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        if pinned {
            // Scrolled far down by hand, as a user would: the bar pins, and the search then shrinks the list
            // under a deep scroll position.
            for _ in 0..<3 { app.swipeUp(velocity: .fast) }
            sleep(2)
        }
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "No keyboard")
        // A fresh simulator's keyboard can still be animating in (or showing its first-use tip) and drop the first
        // letters; type once the field reports focus.
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed, "The field never got focus")
        sleep(1)
        field.typeText("Pizza")
        XCTAssertEqual(field.value as? String, "Pizza", "The field didn't keep the text")
        XCTAssertTrue(app.staticTexts["Restaurang · Pizza"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Livsmedel · Willys"].exists, "The list isn't filtered")

        // A tap above the keyboard, outside the bar, lets go of the keyboard.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)).tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed, "The keyboard stayed")
    }
}
