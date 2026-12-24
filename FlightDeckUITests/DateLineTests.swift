import XCTest

/// Honolulu to Tokyo and back, on the three maps that draw a flight.
///
/// Through build 11 the maps of such a flight showed Africa. GreatCircleTests checks the numbers.
/// A map doesn't tell a test what it shows, so these open all three and take pictures to look at.
final class DateLineTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-hasSeenWelcome", "YES"]
    }

    /// The other tests expect an empty list.
    override func tearDown() {
        app.terminate()
        SimulatorFiles.forgetFlights()
    }

    private func flight(_ number: Int, _ from: String, _ to: String, days: Double) -> [String: Any] {
        SavedFlight.leaving(Date(timeIntervalSinceNow: days * 24 * 3600), number, from: from, to: to, for: 8)
    }

    func testTheMapsOfAFlight() throws {
        try app.open(with: [flight(9001, "HNL", "NRT", days: 2), flight(9002, "NRT", "HNL", days: 4)])
        for (number, route) in [(9001, "HNL to NRT"), (9002, "NRT to HNL")] {
            app.button("DL \(number),").tap()
            let map = app.button("See traffic at")
            XCTAssertTrue(map.waitForExistence(timeout: 15))
            sleep(6)
            picture("\(route), flight page")
            // In the middle of the map, not on its words.
            map.tap()
            let whole = app.buttons["Route"]
            XCTAssertTrue(whole.waitForExistence(timeout: 15), "the map doesn't open")
            whole.tap()
            sleep(6)
            picture("\(route), big map")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["Flight actions"].waitForExistence(timeout: 10))
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["My Flights"].waitForExistence(timeout: 10))
        }
    }

    func testTheLogbooksMap() throws {
        try app.open(with: [flight(9001, "HNL", "NRT", days: -9), flight(9002, "NRT", "HNL", days: -5)])
        app.tabBars.buttons["Logbook"].tap()
        XCTAssertTrue(app.staticText("Map of 2 airports").waitForExistence(timeout: 10))
        sleep(6)
        picture("both, Logbook")
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
