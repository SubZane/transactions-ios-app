import XCTest

/// The day strip on Mina: tapping a day shows only that day, tapping it again shows every day. Neither crashes,
/// whether the day has transactions or not.
final class DayStripUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-exampleData", "YES", "-initialTab", "mine", "-AppleLanguages", "(sv)", "-AppleLocale", "sv_SE"]
        app.launch()
    }

    /// The strip's day buttons, oldest first. Each one's label ends with its number of transactions: "1 transaktion",
    /// "3 transaktioner" (fresh example data has one today).
    private var days: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*, [0-9]+ transaktion(er)?"))
    }

    func testSelectingDaysDoesNotCrash() {
        let today = days.matching(NSPredicate(format: "label BEGINSWITH %@", "Idag")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "No day strip")

        let withTransactions = days.matching(NSPredicate(format: "NOT (label ENDSWITH %@)", ", 0 transaktioner"))
        let candidates = [today, withTransactions.firstMatch, days.element(boundBy: max(days.count - 3, 0))]
        for day in candidates where day.exists && day.isHittable {
            let label = day.label
            day.tap()
            let afterSelecting = app.state
            XCTAssertEqual(afterSelecting, .runningForeground, "The app crashed selecting \(label)")
            day.tap()
            let afterDeselecting = app.state
            XCTAssertEqual(afterDeselecting, .runningForeground, "The app crashed deselecting \(label)")
        }
        XCTAssertTrue(app.staticTexts["Mitt netto"].waitForExistence(timeout: 2))
    }
}
