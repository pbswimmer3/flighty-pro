import StoreKitTest
import XCTest

/// The app the way people get it: started without a single launch argument, on
/// a new phone and later with everything already in it, also after an update.
///
/// Each part needs the app left the way the other one leaves it, so they run
/// only when asked: `scripts/update-test.sh` does it all.
final class UpdateTests: XCTestCase {
    private var app: XCUIApplication!
    private var part: String { ProcessInfo.processInfo.environment["FD_PART"] ?? "" }

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "\(part) \(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func card(_ words: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func store() throws -> SKTestSession {
        try SKTestSession(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Config/FlightDash.storekit"))
    }

    private func scroll(to element: XCUIElement) {
        for _ in 0..<12 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.exists && element.isHittable)
    }

    private func assertNothingMadeUp() {
        for number in ["DL 482", "Sample"] {
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", number)).firstMatch.exists, "\(number) is on the page")
        }
    }

    /// One flight ten days from now and one three weeks ago.
    private var confirmation: String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "EEEE, MMMM d, yyyy"
        let next = format.string(from: Date(timeIntervalSinceNow: 10 * 86_400)), last = format.string(from: Date(timeIntervalSinceNow: -21 * 86_400))
        return """
        \(last)
        Flight B6 915
        New York (JFK) 8:15 AM
        San Francisco (SFO) 11:45 AM
        \(next)
        Flight UA 123
        San Francisco (SFO) 8:15 AM
        New York (JFK) 4:45 PM

        """
    }

    func testAFirstStartWithoutLaunchArguments() throws {
        try XCTSkipUnless(["old", "new"].contains(part))
        let store = try store()
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        app.launch()
        XCTAssertTrue(app.staticTexts["Welcome to Flight Dash"].waitForExistence(timeout: 30))
        picture("01 first start")
        app.buttons["Add a Flight"].tap()

        // One by number.
        let number = app.textFields.firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 10))
        // Build 10 showed made-up flights in everyone's list. Never again.
        if part == "new" { assertNothingMadeUp() }
        number.tap()
        number.typeText("AS900")
        app.buttons["Find Flight"].tap()
        let found = card("HNL to SEA")
        XCTAssertTrue(found.waitForExistence(timeout: 15))
        found.tap()
        let add = app.navigationBars["Add Flight"].buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(card("AS 900").waitForExistence(timeout: 15))

        // Two from an email, one of them long flown.
        app.buttons["Add Flight"].firstMatch.tap()
        let paste = app.buttons["Paste Confirmation"]
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
        scroll(to: paste)
        paste.tap()
        let box = app.textViews["Confirmation text"]
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        box.tap()
        box.typeText(confirmation)
        app.buttons["Find Flights"].tap()
        XCTAssertTrue(app.staticTexts["UA 123"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["B6 915"].exists)
        picture("02 two from an email")
        app.navigationBars.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add'")).firstMatch.tap()
        XCTAssertTrue(card("UA 123").waitForExistence(timeout: 15))
        picture("03 list")

        // A setting that isn't the usual one.
        app.tabBars.buttons["Settings"].tap()
        let turnOn = app.buttons["Turn On Flight Alerts"]
        if turnOn.waitForExistence(timeout: 5) {
            turnOn.tap()
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
            if allow.waitForExistence(timeout: 10) { allow.tap() }
        }
        let checkIn = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Check-in'")).firstMatch
        XCTAssertTrue(checkIn.waitForExistence(timeout: 10))
        XCTAssertEqual(checkIn.value as? String, "1")
        checkIn.switches.firstMatch.tap()
        XCTAssertEqual(checkIn.value as? String, "0")

        // And Plus.
        let plus = card("Flight Dash Plus")
        scroll(to: plus)
        plus.tap()
        let buy = app.buttons["Buy for $14.99"]
        XCTAssertTrue(buy.waitForExistence(timeout: 20))
        buy.tap()
        XCTAssertTrue(app.staticTexts["You have Plus. Thank you."].waitForExistence(timeout: 20))
        picture("04 plus")
        app.buttons["Close"].firstMatch.tap()
        sleep(3)   // written to the phone
    }

    func testALaterStartHasEverything() throws {
        try XCTSkipUnless(["updated", "again"].contains(part))
        let store = try store()   // what was bought is still there
        app.launch()
        XCTAssertTrue(card("AS 900").waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["Welcome to Flight Dash"].exists)
        picture("05 list")
        XCTAssertTrue(card("UA 123").exists)
        assertNothingMadeUp()
        card("AS 900").tap()
        XCTAssertTrue(app.staticTexts["Usual times, not confirmed"].waitForExistence(timeout: 20))
        picture("06 flight")
        app.navigationBars.buttons.firstMatch.tap()

        app.tabBars.buttons["Logbook"].tap()
        let past = card("Past Flights")
        XCTAssertTrue(past.waitForExistence(timeout: 10))
        XCTAssertTrue(past.label.contains("1 flown"), past.label)
        picture("07 logbook")
        assertNothingMadeUp()

        app.tabBars.buttons["Settings"].tap()
        let checkIn = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Check-in'")).firstMatch
        XCTAssertTrue(checkIn.waitForExistence(timeout: 10))
        XCTAssertEqual(checkIn.value as? String, "0")
        let plus = card("Flight Dash Plus")
        scroll(to: plus)
        XCTAssertTrue(plus.label.contains("On"), plus.label)
        picture("08 settings")
        for tab in ["Odds", "Airports", "Flights"] {
            app.tabBars.buttons[tab].tap()
            XCTAssertEqual(app.state, .runningForeground)
        }
        XCTAssertEqual(store.allTransactions().count, 1, "bought twice, or lost")
    }
}
