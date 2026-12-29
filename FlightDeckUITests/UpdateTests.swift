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

    /// The offer to look around with a sample trip is fine, its flights aren't.
    private func assertNothingMadeUp() {
        for words in ["DL 482", "sample flight"] {
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch.exists, "\(words) is on the page")
        }
    }

    /// Two more in the list the app itself has written: one ten days from now
    /// and one flown three weeks ago.
    private func addTwoMore() throws {
        sleep(3)   // written to the phone
        app.terminate()
        let file = try savedFile()
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        let mine = try XCTUnwrap(saved.first { $0["flightNumber"] as? String == "900" })
        XCTAssertEqual(saved.count, 1)
        for (code, airline, number, from, to, days) in [("UA", "United Airlines", "123", "SFO", "JFK", 10.0), ("B6", "JetBlue", "915", "JFK", "SFO", -21.0)] {
            var flight = mine
            let leaves = Date(timeIntervalSinceNow: days * 86_400)
            flight["id"] = UUID().uuidString
            flight["airlineCode"] = code
            flight["airlineName"] = airline
            flight["flightNumber"] = number
            flight["callSign"] = nil
            flight["originIATA"] = from
            flight["destinationIATA"] = to
            flight["scheduledDeparture"] = ISO8601DateFormatter().string(from: leaves)
            flight["scheduledArrival"] = ISO8601DateFormatter().string(from: leaves.addingTimeInterval(6 * 3600))
            saved.append(flight)
        }
        try JSONSerialization.data(withJSONObject: saved).write(to: file)
        app.launch()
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
        sleep(1)   // iOS ignores taps while the page slides in
        // Build 10 showed made-up flights in everyone's list. Never again.
        if part == "new" {
            app.buttons["Cancel"].tap()
            XCTAssertTrue(app.navigationBars["My Flights"].waitForExistence(timeout: 10))
            picture("02 nothing added yet")
            assertNothingMadeUp()
            app.buttons["Add Flight"].firstMatch.tap()
            XCTAssertTrue(number.waitForExistence(timeout: 10))
        }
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

        try addTwoMore()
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
        XCTAssertTrue(app.navigationBars["Logbook"].waitForExistence(timeout: 10))
        // The last row, which isn't there before the page is scrolled down to it.
        let past = card("Past Flights")
        scroll(to: past)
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
