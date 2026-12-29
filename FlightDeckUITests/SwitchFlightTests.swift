import XCTest

/// One flight's page is open when an alert, a widget or a link opens another flight.
///
/// Nothing may go along: not the seat being typed, the aircraft, the weather or a question on screen.
final class SwitchFlightTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    /// Two hours on its way from San Francisco to New York. Its aircraft is made up; see BadNetwork.
    private var first = SavedFlight.leaving(Date(timeIntervalSinceNow: -2 * 3600), 9001, from: "SFO", to: "JFK")

    override func setUp() {
        continueAfterFailure = false
        first["callSign"] = "DAL9001"
        app.launchArguments = ["-hasSeenWelcome", "YES", "-FDNetwork", "DL9001"]
    }

    override func tearDown() {
        app.terminate()
        SimulatorFiles.forgetFlights()
    }

    func testAHalfTypedSeatStaysWithItsFlight() throws {
        let second = SavedFlight.tomorrow(9002, from: "BOS", to: "MIA")
        try app.open(with: [first, second])
        openFirst()
        typeHalfASeat()
        open(second)
        try checkSeats()
    }

    /// The same by tapping an alert while the first page is open.
    func testAnAlertForAnotherFlight() throws {
        try app.open(with: [])
        app.tabBars.buttons["Settings"].tap()
        let turnOn = app.buttons["Turn On Flight Alerts"]
        if turnOn.waitForExistence(timeout: 5) {
            turnOn.tap()
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 10) { allow.tap() }
        }
        // "DL 9002 is due to depart", in a minute and a half.
        try app.open(with: [first, SavedFlight.leaving(Date(timeIntervalSinceNow: 90), 9002, from: "BOS", to: "MIA", for: 3)])
        openFirst()
        typeHalfASeat()
        let banner = springboard.descendants(matching: .any)["NotificationShortLookView"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 100), "no alert")
        banner.tap()
        XCTAssertTrue(app.navigationBars["DL 9002"].waitForExistence(timeout: 10))
        try checkSeats()
    }

    func testTheAircraftAndTheWeatherStayWithTheirFlight() throws {
        let tomorrow = SavedFlight.tomorrow(9002, from: "BOS", to: "MIA")
        // The same route ten minutes later, so the first aircraft could pass for this one's.
        var rightBehind = SavedFlight.leaving(Date(timeIntervalSinceNow: -110 * 60), 9003, from: "SFO", to: "JFK")
        rightBehind["callSign"] = "DAL9003"
        try app.open(with: [first, tomorrow, rightBehind])
        openFirst()
        XCTAssertTrue(app.button("Track live").waitForExistence(timeout: 30), "the made-up aircraft isn't there")
        XCTAssertTrue(app.staticText("99°F").waitForExistence(timeout: 10), "the made-up weather isn't there")

        continueAfterFailure = true
        open(tomorrow)
        XCTAssertFalse(app.button("Track live").exists, "DL 9002 has DL 9001's aircraft")
        XCTAssertFalse(app.staticText("99°F").exists, "Boston has San Francisco's weather")

        // From the big map, which lies over the first page.
        open(first)
        XCTAssertTrue(app.button("Track live").waitForExistence(timeout: 30))
        app.button("Track live").tap()
        XCTAssertTrue(app.buttons["Zoom in"].waitForExistence(timeout: 15))
        open(rightBehind)
        XCTAssertFalse(app.button("Track live").exists, "DL 9003 has DL 9001's aircraft")
        // Long enough for the next look at where the aircraft is.
        sleep(20)
        XCTAssertFalse(app.button("Track live").exists, "DL 9003 got DL 9001's aircraft")

        let saved = try savedFlights()
        XCTAssertEqual(saved["9001"]?["registration"] as? String, "N9001X")
        for number in ["9002", "9003"] {
            XCTAssertNil(saved[number]?["registration"], "DL \(number) was saved with DL 9001's aircraft")
            XCTAssertNil(saved[number]?["actualDeparture"], "DL \(number) was saved with DL 9001's times")
        }
    }

    /// "Remove DL 9001?" must not become "Remove DL 9002?".
    func testTheQuestionBeforeRemovingGoesAway() throws {
        let second = SavedFlight.tomorrow(9002, from: "BOS", to: "MIA")
        try app.open(with: [first, second])
        openFirst()
        app.buttons["Flight actions"].tap()
        app.buttons["Remove Flight"].tap()
        XCTAssertTrue(app.staticTexts["Remove DL 9001?"].waitForExistence(timeout: 10))
        open(second)
        XCTAssertFalse(app.staticText("Remove DL").exists, "the question is still open, now about the other flight")
    }

    // MARK: - Steps

    private func openFirst() {
        app.button("DL 9001,").tap()
        XCTAssertTrue(app.buttons["Flight actions"].waitForExistence(timeout: 15))
    }

    private func open(_ flight: [String: Any]) {
        app.follow("flightdash://flight/\(flight["id"]!)")
        XCTAssertTrue(app.navigationBars["DL \(flight["flightNumber"]!)"].waitForExistence(timeout: 15))
        sleep(2)
    }

    private var seat: XCUIElement { app.textFields.matching(NSPredicate(format: "placeholderValue == 'Add'")).firstMatch }

    private func typeHalfASeat() {
        for _ in 0..<15 where !(seat.exists && seat.isHittable) { app.scrollDown() }
        seat.tap()
        seat.typeText("14C")
    }

    private func checkSeats() throws {
        continueAfterFailure = true
        for _ in 0..<15 where !(seat.exists && seat.isHittable) { app.scrollDown() }
        XCTAssertNotEqual(seat.value as? String, "14C", "the seat is on the other flight's page")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["My Flights"].waitForExistence(timeout: 10))
        let saved = try savedFlights()
        XCTAssertEqual(saved["9001"]?["seat"] as? String, "14C", "the seat isn't saved for its own flight")
        XCTAssertNil(saved["9002"]?["seat"], "the seat is saved for the other flight")
    }

    /// What the app has written down, by flight number.
    private func savedFlights() throws -> [String: [String: Any]] {
        sleep(1)
        let data = try Data(contentsOf: XCTUnwrap(SimulatorFiles.savedFlights))
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        return Dictionary(uniqueKeysWithValues: all.map { ($0["flightNumber"] as! String, $0) })
    }
}
