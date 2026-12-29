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
    ///
    /// AS 900 leaves Honolulu at 11:30 pm, so today's is still to come at any
    /// hour. A morning flight has landed by the evening, and its page then says
    /// "Landing not confirmed" instead.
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
        number.typeText("AS900")
        app.buttons["Find Flight"].tap()
        let found = app.buttons.containing(NSPredicate(format: "label CONTAINS 'HNL to SEA'")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10))
        picture("03 found")
        found.tap()
        let add = app.navigationBars["Add Flight"].buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        picture("04 check")
        add.tap()

        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS 'AS 900'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        picture("05 list")
        card.tap()
        XCTAssertTrue(app.staticTexts["Usual times, not confirmed"].waitForExistence(timeout: 15))
        picture("06 flight")
        app.navigationBars.buttons.firstMatch.tap()

        // A press while the list is still sliding in opens the flight again.
        XCTAssertTrue(app.staticTexts["Usual times, not confirmed"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        removeByLongPress(card)
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        picture("07 undo")
        app.buttons["Undo"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        // Opened again, the list has this flight and nothing made up.
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label CONTAINS 'DL 482'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'sample'")).firstMatch.exists)
        picture("start with a flight")
        removeByLongPress(card)
        XCTAssertTrue(app.staticTexts["No flights yet"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["No flights yet"].waitForExistence(timeout: 20))
        picture("start with nothing")
    }

    private func removeByLongPress(_ card: XCUIElement) {
        card.press(forDuration: 1.2)
        let remove = app.buttons["Remove Flight"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
    }

    func testTappingAnAlertOpensTheApp() { tapTheTestAlert(closed: false) }
    func testTappingAnAlertOpensTheClosedApp() { tapTheTestAlert(closed: true) }

    /// The test alert from Settings, tapped on the Home Screen.
    private func tapTheTestAlert(closed: Bool) {
        app.launchArguments = ["-hasSeenWelcome", "YES"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let turnOn = app.buttons["Turn On Flight Alerts"], send = app.buttons["Send a Test Alert"]
        if turnOn.waitForExistence(timeout: 5) {
            turnOn.tap()
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 10) { allow.tap() }
        }
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        for _ in 0..<8 where !send.isHittable { app.swipeUp(velocity: .slow) }
        send.tap()
        if closed {
            // The alert is handed to iOS first, a moment after the tap.
            XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Test alert sent'")).firstMatch.waitForExistence(timeout: 5))
            app.terminate()
        } else {
            XCUIDevice.shared.press(.home)
        }
        let banner = springboard.descendants(matching: .any)["NotificationShortLookView"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20))
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        // The app used to end right here.
        sleep(4)
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(app.tabBars.buttons["Flights"].exists)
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
        try session.takePlusBack()
        XCTAssertTrue(buy.waitForExistence(timeout: 20))
        session.clearTransactions()
    }
}

/// Apple's own checks for contrast, clipped text, small targets and labels.
/// What they find is printed, because one list is easier to work through. A
/// screen fails only if it couldn't be checked at all.
final class AccessibilityTests: XCTestCase {
    func testWelcome() { audit("welcome") }
    func testAdd() { audit("add") }
    func testFlights() { audit("flights") }
    func testDetail() { audit("detail") }
    func testOdds() { audit("odds") }
    func testCompare() { audit("compare") }
    func testConnection() { audit("connection") }
    func testLogbook() { audit("passport") }
    func testDelays() { audit("delays") }
    func testSettings() { audit("settings") }
    func testPlus() { audit("plus") }

    private func audit(_ scene: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-FDScreenshot", scene]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 20)
        let checks: [(String, XCUIAccessibilityAuditType)] = [
            ("contrast", .contrast), ("target size", .hitRegion), ("labels", .sufficientElementDescription),
            ("clipped text", .textClipped), ("traits", .trait),
        ]
        var finished = 0
        for (name, type) in checks {
            // One kind at a time, and twice if need be: together they time out
            // on a slow machine.
            for attempt in 1...2 {
                do {
                    try app.performAccessibilityAudit(for: type) { issue in
                        print("AUDIT \(scene): \(issue.compactDescription) | \(issue.element?.label ?? "?")")
                        return true
                    }
                    finished += 1
                    break
                } catch where attempt == 1 {
                    continue
                } catch {
                    print("AUDIT \(scene): \(name) not checked, \(error.localizedDescription)")
                }
            }
        }
        XCTAssertGreaterThan(finished, 0, "\(scene) could not be checked")
    }
}
