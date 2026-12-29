import XCTest

/// The FAA lists airports as closed that only small visitors are kept out of. See BadNetwork for what it says here:
/// Klamath Falls is closed for four more hours, Los Angeles is open for airlines.
final class ClosedAirportPageTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        app.launchArguments = ["-hasSeenWelcome", "YES", "-FDNetwork", "closures"]
    }

    override func tearDown() {
        app.terminate()
        SimulatorFiles.forgetFlights()
    }

    func testTheFlightsPage() throws {
        func leaving(in hours: Double, _ number: Int, from: String) -> [String: Any] {
            SavedFlight.leaving(Date(timeIntervalSinceNow: hours * 3600), number, from: from, to: "SFO", for: 1.5)
        }
        try app.open(with: [leaving(in: 2, 9001, from: "LAX"), leaving(in: 2.2, 9002, from: "LMT"), leaving(in: 6, 9003, from: "LMT")])
        for (number, isClosed) in [(9001, false), (9002, true), (9003, false)] {
            let card = app.button("DL \(number),")
            for _ in 0..<6 where !(card.exists && card.isHittable) { app.scrollDown() }
            card.tap()
            XCTAssertTrue(app.navigationBars["DL \(number)"].waitForExistence(timeout: 15))
            // Nothing but the FAA answers, so one of these two is there once all answers are in.
            let done = app.staticText(isClosed ? "Airport Closed at" : "Couldn't check everything")
            _ = done.waitForExistence(timeout: 15)
            let reasons = app.button("what's driving this")
            for _ in 0..<8 where !(reasons.exists && reasons.isHittable) { app.scrollDown() }
            if app.button("Show what's driving this").exists { reasons.tap() }
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "flight-\(number)"
            picture.lifetime = .keepAlways
            add(picture)
            XCTAssertEqual(app.staticText("Airport Closed at").exists, isClosed, "DL \(number)")
            XCTAssertEqual(app.staticText("The field is closed").exists, isClosed, "the forecast of DL \(number)")
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    func testTheAirportsPage() throws {
        for (code, isClosed) in [("LAX", false), ("LMT", true)] {
            try app.open(with: [])
            app.tabBars.buttons["Airports"].tap()
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 10))
            search.tap()
            search.typeText(code)
            let row = app.button("\(code),")
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            XCTAssertEqual(row.label.contains("1 alert"), isClosed, row.label)
            row.tap()
            XCTAssertTrue(app.staticText(isClosed ? "Airport Closed" : "Normal operations").waitForExistence(timeout: 15), code)
        }
    }
}
