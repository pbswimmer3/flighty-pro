import StoreKitTest
import XCTest

/// Buttons no other walkthrough presses, and what has to happen after each.
///
/// Pages and questions are watched for five seconds: build 10 had pages that closed by themselves.
/// The lists are written into the app's own saved file, so these need a simulator.
final class ButtonTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-hasSeenWelcome", "YES"]
    }

    /// The other tests expect an empty list.
    override func tearDown() {
        app.terminate()
        SimulatorFiles.forgetFlights()
        SimulatorFiles.forgetFiles()
    }

    func testAFlightTypedInByHand() throws {
        try app.open(with: [])
        app.navigationBars["My Flights"].buttons["Add Flight"].tap()
        press("Enter It Yourself")
        staysOpen(app.textFields["Airline code"], "the form")
        type("DL", into: "Airline code")
        type("9500", into: "Flight number")
        type("SFO", into: "From airport code")
        type("JFK", into: "To airport code")
        app.buttons["Done"].tap()
        press("Departs (SFO time)")
        press("Arrives (JFK time)")
        type("12A", into: "Seat")
        app.buttons["Done"].tap()
        app.navigationBars["Add Flight"].buttons["Add"].tap()
        XCTAssertTrue(app.button("DL 9500,").waitForExistence(timeout: 10))

        // The same flight again is turned away, and the form stays.
        app.navigationBars["My Flights"].buttons["Add Flight"].tap()
        press("Enter It Yourself")
        type("DL", into: "Airline code")
        type("9500", into: "Flight number")
        type("SFO", into: "From airport code")
        type("JFK", into: "To airport code")
        app.buttons["Done"].tap()
        press("Departs (SFO time)")
        press("Arrives (JFK time)")
        app.navigationBars["Add Flight"].buttons["Add"].tap()
        staysOpen(app.alerts.firstMatch, "the message about a flight that is there already")
        app.alerts.buttons["OK"].tap()
        // The form and the page under it have the same title. The one in front comes last.
        let cancel = app.navigationBars.matching(identifier: "Add Flight").buttons.matching(identifier: "Cancel")
        cancel.allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.textFields["Airline code"].waitForNonExistence(timeout: 10))
        cancel.allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.navigationBars["My Flights"].waitForExistence(timeout: 10))
    }

    func testEverythingOnAFlightsPage() throws {
        try app.open(with: [SavedFlight.tomorrow(9001)])
        app.button("DL 9001,").tap()
        let actions = app.buttons["Flight actions"]
        XCTAssertTrue(actions.waitForExistence(timeout: 15))

        actions.tap()
        app.buttons["Refresh"].tap()
        let note = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Nothing new yet' OR label BEGINSWITH \"Couldn't refresh\" OR label BEGINSWITH 'Updated'")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 30))

        press("Edit times or gate")
        staysOpen(app.navigationBars["Edit DL 9001"], "Edit Flight")
        type("F12", into: "Gate")
        app.navigationBars["Edit DL 9001"].buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'F12'")).firstMatch.waitForExistence(timeout: 10))
        actions.tap()
        app.buttons["Edit Flight"].tap()
        XCTAssertTrue(app.navigationBars["Edit DL 9001"].waitForExistence(timeout: 10))
        app.navigationBars["Edit DL 9001"].buttons["Cancel"].tap()

        press("Show what's driving this")
        XCTAssertTrue(app.button("Hide what's driving this").waitForExistence(timeout: 5))
        press("See them with Plus")
        staysOpen(app.navigationBars["Flight Dash Plus"], "Plus")
        app.navigationBars["Flight Dash Plus"].buttons["Close"].tap()

        for _ in 0..<8 where !app.button("See traffic at SFO").isHittable { app.swipeDown(velocity: .fast) }
        app.button("See traffic at SFO").tap()
        XCTAssertTrue(app.buttons["Zoom in"].waitForExistence(timeout: 15))
        for name in ["Nearby", "Route", "Ground", "Zoom in", "Zoom out", "Follow aircraft"] where app.buttons[name].exists { app.buttons[name].tap() }
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(actions.waitForExistence(timeout: 10))
        actions.tap()
        app.buttons["Remove Flight"].tap()
        let question = app.staticTexts["Remove DL 9001?"]
        staysOpen(question, "the question before removing")
        app.buttons.matching(identifier: "Remove Flight").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.staticTexts["Flight removed"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No flights yet"].waitForExistence(timeout: 10))
    }

    /// Each answer used to wait for the one before, and both airports were asked twice.
    func testRefreshWhenNothingAnswers() throws {
        app.launchArguments += ["-FDNetwork", "slow"]
        // On its way, so the aircraft is looked for too.
        try app.open(with: [SavedFlight.leaving(Date(timeIntervalSinceNow: -3600), 9001, from: "SFO", to: "JFK")])
        app.button("DL 9001,").tap()
        let actions = app.buttons["Flight actions"]
        XCTAssertTrue(actions.waitForExistence(timeout: 15))
        actions.tap()
        app.buttons["Refresh"].tap()
        let asked = Date()
        XCTAssertTrue(app.staticText("Couldn't refresh right now").waitForExistence(timeout: 25))
        XCTAssertLessThan(Date().timeIntervalSince(asked), 25)
    }

    func testTheLockScreen() throws {
        try app.open(with: [SavedFlight.leaving(Date(timeIntervalSinceNow: 2 * 3600), 9001, from: "SFO", to: "JFK")])
        func openFlight() {
            app.button("DL 9001,").tap()
            XCTAssertTrue(app.buttons["Flight actions"].waitForExistence(timeout: 15))
        }
        openFlight()
        press("Start")
        XCTAssertTrue(app.staticText("On your Lock Screen").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Stop"].exists)
        lookAtTheLockScreen("started")

        // It outlives the app, and the app knows it again.
        app.terminate()
        app.launch()
        openFlight()
        press("Stop")
        XCTAssertTrue(app.staticText("Show on Lock Screen").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 5))
        lookAtTheLockScreen("stopped")
    }

    /// Restore Purchase with nothing to find, then Plus, and what it adds to a flight's page.
    func testPlusFromTheInside() throws {
        let store = try SKTestSession(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Config/FlightDash.storekit"))
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        defer { store.clearTransactions() }

        try app.open(with: [SavedFlight.tomorrow(9001)])
        app.tabBars.buttons["Settings"].tap()
        press("Flight Dash Plus")
        press("Restore Purchase")
        XCTAssertTrue(app.staticText("No earlier purchase was found").waitForExistence(timeout: 20))
        press("Buy for $14.99")
        XCTAssertTrue(app.staticText("You have Plus").waitForExistence(timeout: 20))
        app.navigationBars["Flight Dash Plus"].buttons["Close"].tap()
        XCTAssertTrue(app.button("Flight Dash Plus, On").waitForExistence(timeout: 5))

        app.tabBars.buttons["Flights"].tap()
        app.button("DL 9001,").tap()
        let all = app.button("Show all")
        let flights = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH '% on time' AND label CONTAINS ','"))
        press("Show all")
        XCTAssertTrue(all.waitForNonExistence(timeout: 5))
        XCTAssertGreaterThan(flights.count, 5)

        // A refund takes it away again, on the page that is open.
        try store.takePlusBack()
        XCTAssertTrue(app.button("See them with Plus").waitForExistence(timeout: 20))
    }

    func testShowAllInTheLogbook() throws {
        let day = 24 * 3600.0
        try app.open(with: [("SFO", "JFK"), ("BOS", "MIA"), ("SEA", "DEN"), ("ORD", "LAX")].enumerated().map { n, route in
            SavedFlight.leaving(Date(timeIntervalSinceNow: -Double(n + 3) * day), 9001 + n, from: route.0, to: route.1, for: 4)
        })
        app.tabBars.buttons["Logbook"].tap()
        press("Show all 8")
        XCTAssertTrue(app.staticText("8. ").waitForExistence(timeout: 5))
        press("Show less")
        XCTAssertTrue(app.staticText("8. ").waitForNonExistence(timeout: 5))
    }

    /// Only people who set one up in an early version see it.
    func testYourOwnDataKey() throws {
        app.launchArguments += ["-FDNetwork", "refused"]
        let plain = app.launchArguments
        app.launchArguments += ["-hasHadOwnKey", "YES"]
        try app.open(with: [SavedFlight.tomorrow(9001)])
        app.tabBars.buttons["Settings"].tap()
        let key = app.secureTextFields["Key"], uses = app.switches["Use my AeroDataBox key"]
        for _ in 0..<8 where !(key.exists && key.isHittable) { app.scrollDown() }
        let wasOn = uses.value as? String == "1"
        if !wasOn { flip(uses) }
        XCTAssertEqual(uses.value as? String, "1")
        key.tap()
        key.typeText("made-up")
        // Nobody closes an app a tenth of a second after the last key, as this test did.
        sleep(1)

        // Kept, and still there without the help of this test.
        app.launchArguments = plain
        app.terminate()
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        for _ in 0..<8 where !(key.exists && key.isHittable) { app.scrollDown() }
        XCTAssertEqual((key.value as? String)?.count, 7)
        XCTAssertEqual(uses.value as? String, "1")
        key.tap()
        key.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7))
        flip(uses)
        XCTAssertEqual(uses.value as? String, "0")
        XCTAssertEqual(key.value as? String, "Key")
    }

    func testLinksOutOfTheApp() throws {
        try app.open(with: [])
        app.tabBars.buttons["Settings"].tap()
        press("Flight Dash Plus")
        opensInSafari("Privacy", "pbswimmer3.github.io")
        opensInSafari("Terms", "apple.com")
        app.navigationBars["Flight Dash Plus"].buttons["Close"].tap()
        opensInSafari("Privacy Policy", "pbswimmer3.github.io")
        opensInSafari("Help and Support", "pbswimmer3.github.io")
    }

    func testSettings() throws {
        try app.open(with: [SavedFlight.tomorrow(9001)])
        app.tabBars.buttons["Settings"].tap()
        press("Flight Dash Plus")
        staysOpen(app.navigationBars["Flight Dash Plus"], "Plus")
        app.navigationBars["Flight Dash Plus"].buttons["Close"].tap()

        press("Clear Punctuality History")
        staysOpen(app.staticTexts["Clear punctuality history?"], "the question before clearing")
        app.buttons["Clear History"].tap()
        XCTAssertTrue(app.staticTexts["Clear punctuality history?"].waitForNonExistence(timeout: 5))

        press("Remove All Flights")
        staysOpen(app.staticTexts["Remove all tracked flights?"], "the question before removing")
        app.buttons["Remove All"].tap()

        press("Acknowledgements")
        XCTAssertTrue(app.navigationBars["Acknowledgements"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["Flights"].tap()
        XCTAssertTrue(app.staticTexts["No flights yet"].waitForExistence(timeout: 10))
    }

    func testOddsAndConnection() throws {
        try app.open(with: [SavedFlight.tomorrow(9001), SavedFlight.tomorrow(9002, from: "JFK", to: "BOS", hour: 16)])
        app.tabBars.buttons["Odds"].tap()
        type("SFO", into: "From airport code")
        type("JFK", into: "To airport code")
        press("Compare Flights")
        XCTAssertTrue(app.navigationBars["SFO to JFK"].waitForExistence(timeout: 10))
        app.buttons["Departure time"].tap()
        XCTAssertTrue(app.buttons["Departure time"].isSelected)
        app.navigationBars.buttons.firstMatch.tap()

        press("Check a Connection")
        XCTAssertTrue(app.navigationBars["Connection"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["connection time at JFK"].waitForExistence(timeout: 10))
        press("Second flight (departing)")
        app.buttons["None"].tap()
        XCTAssertTrue(app.staticTexts["connection time at JFK"].waitForNonExistence(timeout: 5))
        app.button("DL 9001 connecting to DL 9002").tap()
        XCTAssertTrue(app.staticTexts["connection time at JFK"].waitForExistence(timeout: 5))
    }

    func testAirports() throws {
        try app.open(with: [])
        app.tabBars.buttons["Airports"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("Denver")
        let denver = app.button("Denver")
        XCTAssertTrue(denver.waitForExistence(timeout: 10))
        denver.tap()
        XCTAssertTrue(app.navigationBars["DEN"].waitForExistence(timeout: 10))
        // Left over from an earlier run on this simulator, perhaps.
        if app.buttons["Remove from Favorites"].exists { app.buttons["Remove from Favorites"].tap() }
        app.buttons["Add to Favorites"].tap()
        XCTAssertTrue(app.buttons["Remove from Favorites"].waitForExistence(timeout: 5))
        press("Airport-Wide Traffic")
        XCTAssertTrue(app.buttons["Nearby"].waitForExistence(timeout: 10))
        app.buttons["Nearby"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["DEN"].waitForExistence(timeout: 10))
        app.buttons["Remove from Favorites"].tap()
        XCTAssertTrue(app.buttons["Add to Favorites"].waitForExistence(timeout: 5))
    }

    /// Each answer used to wait for the one before, a minute at a time.
    func testAnAirportWhenNothingAnswers() throws {
        app.launchArguments += ["-FDNetwork", "slow"]
        try app.open(with: [])
        app.tabBars.buttons["Airports"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("JFK")
        let airport = app.button("Kennedy")
        XCTAssertTrue(airport.waitForExistence(timeout: 10))
        airport.tap()
        XCTAssertTrue(app.navigationBars["JFK"].waitForExistence(timeout: 10))
        let opened = Date()
        XCTAssertTrue(app.staticText("No weather report for JFK").waitForExistence(timeout: 25))
        XCTAssertTrue(app.staticText("Couldn't reach the FAA").waitForExistence(timeout: 25))
        XCTAssertLessThan(Date().timeIntervalSince(opened), 25)
    }

    func testTheLogbooksFiles() throws {
        try app.open(with: [SavedFlight.tomorrow(9001)])
        app.tabBars.buttons["Logbook"].tap()
        let menu = app.buttons["Import or export"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        app.buttons["Import CSV"].tap()
        try app.chooseFile("made-up-logbook.csv", from: ["made-up-logbook.csv": Data("""
        Date,Flight,From,To,Scheduled departure,Scheduled arrival
        2024-03-04,DL 9401,SFO,JFK,2024-03-04T08:15:00-08:00,2024-03-04T16:45:00-05:00
        2025-05-06,DL 9402,BOS,MIA,2025-05-06T09:00:00-04:00,2025-05-06T12:30:00-04:00
        """.utf8)])
        staysOpen(app.alerts["Import"], "the message after importing")
        XCTAssertTrue(app.alerts.staticTexts["Added 2 flights."].exists)
        app.alerts.buttons["OK"].tap()

        // The years it brought in can be picked, and the pages under it opened.
        let year = app.buttons["2024"]
        XCTAssertTrue(year.waitForExistence(timeout: 10))
        year.tap()
        XCTAssertTrue(year.isSelected)
        press("Delay Tracker")
        XCTAssertTrue(app.navigationBars["Delay Tracker"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()

        menu.tap()
        app.buttons["Export CSV"].tap()
        let sheet = app.otherElements["ActivityListView"]
        staysOpen(sheet, "the share sheet")
    }

    func testTheSampleTripComesAndGoes() throws {
        try app.open(with: [])
        app.buttons["Load Sample Trip"].tap()
        let remove = app.buttons["Remove sample flights"]
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        remove.tap()
        XCTAssertTrue(app.staticTexts["No flights yet"].waitForExistence(timeout: 10))
        app.navigationBars["My Flights"].buttons["Add Flight"].tap()
        press("Look Around With a Sample Trip")
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        remove.tap()
        XCTAssertTrue(app.staticTexts["No flights yet"].waitForExistence(timeout: 10))
    }

    /// From the widget and from other apps. A page that is open makes way.
    func testLinksIntoTheApp() throws {
        try app.open(with: [SavedFlight.tomorrow(9001)])
        app.tabBars.buttons["Settings"].tap()
        press("Flight Dash Plus")
        XCTAssertTrue(app.navigationBars["Flight Dash Plus"].waitForExistence(timeout: 10))
        app.follow("flightdash://add")
        staysOpen(app.navigationBars["Add Flight"], "Add Flight from a link")
        XCTAssertFalse(app.navigationBars["Flight Dash Plus"].exists)
    }

    // MARK: - Steps

    private func staysOpen(_ page: XCUIElement, _ what: String) {
        XCTAssertTrue(page.waitForExistence(timeout: 10), "\(what) didn't open")
        sleep(5)
        XCTAssertTrue(page.exists, "\(what) closed by itself")
    }

    private func opensInSafari(_ link: String, _ site: String) {
        press(link)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20), "\(link) doesn't open Safari")
        let address = safari.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", site, site)).firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 20), "\(link) doesn't open \(site)")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }

    private func lookAtTheLockScreen(_ name: String) {
        XCUIDevice.shared.press(.home)
        sleep(3)
        picture("Home Screen, \(name)")
    }

    private func picture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// A tap in the middle of a switch's row does nothing: it has to be on the switch.
    private func flip(_ toggle: XCUIElement) {
        let knob = toggle.switches.firstMatch
        (knob.exists ? knob : toggle).tap()
    }

    private func press(_ label: String) {
        let button = app.button(label)
        _ = button.waitForExistence(timeout: 5)
        for _ in 0..<15 where !(button.exists && button.isHittable) { app.scrollDown() }
        XCTAssertTrue(button.exists, "no button \(label)")
        button.tap()
    }

    private func type(_ text: String, into label: String) {
        let field = app.textFields[label]
        _ = field.waitForExistence(timeout: 5)
        for _ in 0..<8 where !(field.exists && field.isHittable) { app.scrollDown() }
        field.tap()
        field.typeText(text)
    }
}
