import XCTest

/// Flights removed one after another from full lists, with the app answering all the while.
///
/// Build 10 stopped answering in My Flights: it laid the list out again and again and never finished.
/// The lists are written into the app's own saved file, as if they had grown over the years.
final class FullListTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-hasSeenWelcome", "YES"]
    }

    /// The other tests expect an empty list.
    override func tearDownWithError() throws {
        app.terminate()
        try? FileManager.default.removeItem(at: savedFile())
    }

    func testRemovingFlightsFromMyFlights() throws {
        // Tall cards for the flights to come, short rows for the last three flown.
        let ahead: [Double] = [-2, 3, 5, 9, 26, 28, 50, 74], flown: [Double] = [-30, -40, -60, -80]
        var flights: [[String: Any]] = []
        for (n, hours) in ahead.enumerated() { flights.append(flight(9001 + n, hours: hours)) }
        for (n, hours) in flown.enumerated() { flights.append(flight(9101 + n, hours: hours)) }
        for _ in 1...2 {
            try open(with: flights)
            for number in [9008, 9101, 9007, 9001, 9102, 9002, 9005] { remove(row(number)) }

            within(30, "a flight opens and closes") {
                bring(row(9003))
                row(9003).tap()
                let actions = app.buttons["Flight actions"]
                XCTAssertTrue(actions.waitForExistence(timeout: 20))
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertTrue(actions.waitForNonExistence(timeout: 10))
            }
            for number in [9006, 9103, 9003] { remove(row(number)) }
            XCTAssertTrue(row(9004).exists)
            app.terminate()
        }
    }

    /// Reached through the Logbook: from the middle, the end and a search.
    func testRemovingPastFlights() throws {
        // Close together at first, then thinner, so some months hold one or two.
        var flights = [flight(9001, hours: 26)]
        for n in 0..<300 {
            let daysAgo: Int = 3 + n + n * n / 120
            flights.append(flight(1000 + n, hours: Double(daysAgo) * -24))
        }
        try open(with: flights)
        app.tabBars.buttons["Logbook"].tap()
        let link = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Past Flights'")).firstMatch
        for _ in 0..<25 where !(link.exists && link.isHittable && link.frame.midY < 700) { drag(from: 0.75, to: 0.25) }
        link.tap()
        XCTAssertTrue(app.navigationBars["Past Flights"].waitForExistence(timeout: 15))

        for _ in 0..<5 { app.swipeUp(velocity: .fast) }
        for _ in 1...3 { remove(rowOnScreen()) }

        var last = ""
        for _ in 0..<60 {
            app.swipeUp(velocity: .fast)
            guard let now = pastRows.allElementsBoundByIndex.last?.label, now != last else { break }
            last = now
        }
        XCTAssertTrue(row(1299).exists, "not at the end")
        for _ in 1...3 { remove(rowOnScreen()) }

        // The way back up is long, so leave and come in again.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Logbook"].waitForExistence(timeout: 10))
        link.tap()
        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 5) { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("SEA")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'SFO → JFK'")).firstMatch.waitForNonExistence(timeout: 10))
        for _ in 1...3 { remove(rowOnScreen(above: 0.45)) }
    }

    // MARK: - Steps

    /// XCTest waits a minute for a busy app and then carries on as if nothing happened, so time it.
    private func within(_ seconds: TimeInterval, _ what: String, _ step: () -> Void) {
        let start = Date()
        step()
        XCTAssertLessThan(Date().timeIntervalSince(start), seconds, "too slow: " + what)
    }

    private func remove(_ flight: XCUIElement) {
        bring(flight)
        let label = flight.label
        within(30, "removing " + label) {
            flight.press(forDuration: 1.2)
            let remove = app.buttons["Remove Flight"]
            XCTAssertTrue(remove.waitForExistence(timeout: 5))
            remove.tap()
            XCTAssertTrue(flight.waitForNonExistence(timeout: 10), label + " is still there")
        }
    }

    private func row(_ number: Int) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "DL \(number),")).firstMatch
    }

    private var pastRows: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "label CONTAINS ' → '")) }

    private func rowOnScreen(above share: Double = 0.75) -> XCUIElement {
        let height = app.frame.height
        let top = height * 0.2, bottom = height * CGFloat(share)
        let onScreen = pastRows.allElementsBoundByIndex.last { $0.frame.midY > top && $0.frame.midY < bottom && $0.isHittable }
        let label = onScreen?.label ?? "no row on screen"
        return app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// A lazy list has no row until it is scrolled near, so look down first, then up.
    private func bring(_ row: XCUIElement) {
        let height = app.frame.height
        let top = height * 0.15, bottom = height * 0.85
        func isThere() -> Bool {
            guard row.exists, row.isHittable else { return false }
            return row.frame.midY > top && row.frame.midY < bottom
        }
        for turn in 0..<20 where !isThere() {
            let isBelow = row.exists ? row.frame.midY > height / 2 : turn < 8
            if isBelow { app.swipeUp(velocity: .slow) } else { app.swipeDown(velocity: .slow) }
        }
        XCTAssertTrue(isThere(), "never on screen: \(row)")
    }

    /// Along the right margin: a swipe that lands on the Logbook's map moves the map.
    private func drag(from start: Double, to end: Double) {
        func point(_ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: y)) }
        point(start).press(forDuration: 0.02, thenDragTo: point(end))
    }

    // MARK: - The saved list

    private func open(with flights: [[String: Any]]) throws {
        if !FileManager.default.fileExists(atPath: try savedFile().deletingLastPathComponent().path) {
            // A new install has no folder for it yet.
            app.launch()
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20))
            app.terminate()
        }
        try JSONSerialization.data(withJSONObject: flights).write(to: savedFile())
        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'DL 900'")).firstMatch.waitForExistence(timeout: 30))
    }

    private func flight(_ number: Int, hours: Double) -> [String: Any] {
        let routes = [("SFO", "JFK"), ("JFK", "SFO"), ("LAX", "SEA"), ("ORD", "AUS"), ("BOS", "MIA")]
        let route = routes[number % routes.count], leaves = Date(timeIntervalSinceNow: hours * 3600)
        func text(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
        return ["id": UUID().uuidString, "airlineName": "Delta Air Lines", "airlineCode": "DL", "flightNumber": "\(number)",
                "originIATA": route.0, "destinationIATA": route.1, "phase": "scheduled", "isLiveData": false, "source": "timetable",
                "scheduledDeparture": text(leaves), "scheduledArrival": text(leaves.addingTimeInterval(5.4 * 3600)), "lastUpdated": text(Date())]
    }

    /// In the simulator an app's files are ordinary files on the Mac, next to this test's own.
    private func savedFile() throws -> URL {
        let apps = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let home = try FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil).first {
            let about = NSDictionary(contentsOf: $0.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist"))
            return about?["MCMMetadataIdentifier"] as? String == "com.personal.flightdeck"
        }
        return try XCTUnwrap(home, "this test needs a simulator").appendingPathComponent("Library/Application Support/flights.json")
    }
}
