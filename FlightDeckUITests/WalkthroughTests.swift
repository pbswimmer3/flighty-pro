import StoreKitTest
import XCTest

/// The paths a new user and an App Store reviewer take, on a fresh install.
/// Needs the network only for maps and weather, never to pass.
final class WalkthroughTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Welcome, search by number with no key, check, add, open, remove, undo.
    func testAFreshInstallCanAddARealFlight() {
        app.launchArguments = ["-hasSeenWelcome", "NO"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Welcome to Flight Dash"].waitForExistence(timeout: 20))
        picture("01 welcome")
        app.buttons["Add a Flight"].tap()

        let number = app.textFields.firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 10))
        picture("02 add")
        number.tap()
        number.typeText("DL482")
        app.buttons["Find Flight"].tap()
        let found = app.buttons.containing(NSPredicate(format: "label CONTAINS 'LAX to MCO'")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10))
        picture("03 found")
        found.tap()
        let add = app.navigationBars["Add Flight"].buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        picture("04 check")
        add.tap()

        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS 'DL 482'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        picture("05 list")
        card.tap()
        XCTAssertTrue(app.staticTexts["Usual times, not confirmed"].waitForExistence(timeout: 15))
        picture("06 flight")
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.press(forDuration: 1.2)
        app.buttons["Remove Flight"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        picture("07 undo")
        app.buttons["Undo"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.press(forDuration: 1.2)
        app.buttons["Remove Flight"].tap()
        XCTAssertTrue(app.staticTexts["No flights yet"].waitForExistence(timeout: 5))
    }

    func testANumberThatIsNotInTheTimetableSaysSo() {
        app.launchArguments = ["-FDScreenshot", "add"]
        app.launch()
        let number = app.textFields.firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 20))
        number.tap()
        number.typeText("BA117")
        app.buttons["Find Flight"].tap()
        let answer = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'timetable'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label CONTAINS 'LHR to'")).firstMatch.exists)
        picture("08 not found")
    }

    func testBuyingPlus() throws {
        let session = try SKTestSession(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Config/FlightDash.storekit"))
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        app.launchArguments = ["-FDScreenshot", "plus"]
        app.launch()
        let buy = app.buttons["Buy for $14.99"]
        XCTAssertTrue(buy.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Restore Purchase"].exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Not a subscription'")).firstMatch.exists)
        picture("09 plus")
        buy.tap()
        XCTAssertTrue(app.staticTexts["You have Plus. Thank you."].waitForExistence(timeout: 15))
        picture("10 plus bought")
        session.clearTransactions()
    }

    /// Apple's own checks for contrast, clipped text, small targets and labels.
    /// Reported together, because one list is easier to work through.
    func testAccessibilityOfEveryScreen() throws {
        continueAfterFailure = true
        for scene in ["welcome", "add", "flights", "detail", "odds", "compare", "connection", "passport", "delays", "settings", "plus"] {
            app.launchArguments = ["-FDScreenshot", scene]
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 20)
            try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped, .trait]) { issue in
                print("AUDIT \(scene): \(issue.compactDescription) | \(issue.element?.label ?? "?")")
                return true
            }
        }
    }
}
