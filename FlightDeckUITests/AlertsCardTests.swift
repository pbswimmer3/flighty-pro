import XCTest

/// The card on My Flights that asks about alerts, and both of its buttons.
///
/// iOS asks only once, so this needs an app that was just installed. Its name puts it before the other tests.
final class AlertsCardTests: XCTestCase {
    private let app = XCUIApplication()

    override func tearDown() {
        app.terminate()
        SimulatorFiles.forgetFlights()
    }

    func testNotNowAndTurnOn() throws {
        continueAfterFailure = false
        app.launchArguments = ["-hasSeenWelcome", "YES"]
        try app.open(with: [SavedFlight.tomorrow(9001)])
        let card = app.staticText("Get boarding and landing alerts")
        guard card.waitForExistence(timeout: 10) else { throw XCTSkip("the app has asked before: remove it from the simulator first") }

        app.buttons["Not Now"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.button("DL 9001,").waitForExistence(timeout: 30))
        XCTAssertFalse(card.waitForExistence(timeout: 5), "the card came back")

        // As if Not Now had never been pressed.
        app.launchArguments += ["-alertsPromptDismissed", "NO"]
        app.terminate()
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        app.buttons["Turn On"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "iOS doesn't ask")
        allow.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 10))

        app.tabBars.buttons["Settings"].tap()
        XCTAssertEqual(app.switches["Flight Alerts"].value as? String, "1")
        let count = app.staticText("Scheduled alerts, ")
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertNotEqual(count.label, "Scheduled alerts, 0")
    }
}
