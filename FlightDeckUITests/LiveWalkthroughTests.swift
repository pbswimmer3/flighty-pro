import StoreKitTest
import XCTest

/// Live updates from end to end, against the server on this Mac. In `server/`:
///
///     npm start -- --push
///
/// Skipped when it isn't running. All flights are made up.
final class LiveWalkthroughTests: XCTestCase {
    private var app: XCUIApplication!
    private var store: SKTestSession!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private static let server = "http://127.0.0.1:8787"

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// Makes something happen at the server.
    @discardableResult
    private func tell(_ path: String, _ body: [String: Any] = [:]) throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "\(Self.server)/local/\(path)")!, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let done = expectation(description: path)
        var answer: [String: Any]?
        URLSession.shared.dataTask(with: request) { data, _, _ in
            answer = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        guard let answer else { throw XCTSkip("the local server isn't running") }
        return answer
    }

    private func picture(_ name: String, of screen: XCUIApplication? = nil) {
        let shot = XCTAttachment(screenshot: screen == nil ? app.screenshot() : XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    private func card(_ number: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", number)).firstMatch
    }

    /// An alert on the Home Screen, found by its words.
    private func alert(_ words: String, picturing name: String) -> XCUIElement {
        let found = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch
        let came = found.waitForExistence(timeout: 20)
        sleep(1)   // it slides in
        picture(name, of: springboard)
        XCTAssertTrue(came, "no alert came")
        return found
    }

    private func scroll(to element: XCUIElement, line: UInt = #line) {
        for _ in 0..<12 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.exists && element.isHittable, "not found on the page", line: line)
    }

    private func addFlight(_ typed: String, shows route: String, checksFirst: Bool = false, picturing: String? = nil) {
        let plus = app.buttons["Add Flight"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 20))
        plus.tap()
        let number = app.textFields.firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 10))
        number.tap()
        number.typeText(typed)
        app.buttons["Find Flight"].tap()
        let found = card(route)
        XCTAssertTrue(found.waitForExistence(timeout: 15), "\(typed) wasn't found by the service")
        if let picturing { picture(picturing) }
        found.tap()
        // Usual times are checked first. A flight the service found for this
        // very day is added at once.
        let add = app.navigationBars["Add Flight"].buttons["Add"]
        if checksFirst {
            XCTAssertTrue(add.waitForExistence(timeout: 10))
            add.tap()
        }
        XCTAssertTrue(app.navigationBars["Add Flight"].waitForNonExistence(timeout: 10))
    }

    /// Offered after the first flight, until it has been answered.
    private func allowAlerts() {
        let turnOn = app.buttons["Turn On"]
        guard turnOn.waitForExistence(timeout: 5) else { return }
        turnOn.tap()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
    }

    private func promise(of flights: Int) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Up to \(flights) live flights a month'")).firstMatch
    }

    private func back() { app.navigationBars.buttons.firstMatch.tap() }

    /// The page was built anew whenever its row in Settings changed: it asked the
    /// service up to seven times, and a tap on Close could get lost.
    func testTheSubscriptionPageIsBuiltOnce() throws {
        try tell("down")
        defer { _ = try? tell("down", ["down": false]) }
        app.launchArguments = ["-hasSeenWelcome", "YES", "-FDLiveService", Self.server]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let row = card("Flight Dash Live"), page = text("Know before the board does")
        scroll(to: row)
        func asked() throws -> Int { try XCTUnwrap(tell("state")["asked"] as? Int) }
        let before = try asked()
        for time in 1...5 {
            row.tap()
            XCTAssertTrue(text("The live service can't be reached right now").waitForExistence(timeout: 10))
            sleep(2)
            app.buttons["Close"].tap()
            XCTAssertTrue(page.waitForNonExistence(timeout: 5), "opened \(time) times, and it didn't close")
        }
        // Once each time, and the app may ask for something else once or twice.
        XCTAssertLessThanOrEqual(try asked() - before, 7)
    }

    func testLiveFromTheFirstFreeFlightToTheEndOfASubscription() throws {
        try tell("free-used")
        try tell("down", ["down": false])
        try tell("flights-per-buyer", ["limit": 10])
        store = try SKTestSession(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Config/FlightDash.storekit"))
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        app.launchArguments = ["-hasSeenWelcome", "YES", "-FDLiveService", Self.server]
        app.launch()

        // 1. A flight the phone doesn't know, found by the service.
        addFlight("JL73", shows: "HNL to HND", picturing: "live 01 found")
        allowAlerts()
        card("JL 73").tap()

        // 2. Follow it: the first of two free ones.
        let follow = app.buttons["Follow Live"]
        XCTAssertTrue(text("Live updates").waitForExistence(timeout: 10))
        scroll(to: follow)
        XCTAssertTrue(text("free").exists)
        picture("live 02 offer")
        follow.tap()
        XCTAssertTrue(app.buttons["Stop Live Updates"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'On.'")).firstMatch.exists)
        picture("live 03 followed")

        // 3. With the app away, the gate moves and it gets late.
        sleep(3)   // the phone tells the server where alerts go
        XCUIDevice.shared.press(.home)
        sleep(2)
        let told = try tell("change", ["number": "JL73", "gate": "C9"])
        XCTAssertEqual(told["told"] as? Int, 1)
        alert("gate C9", picturing: "live 04 alert").tap()

        // 4. The tap opens the flight, with the new gate.
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        let gate = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'C9'")).firstMatch
        XCTAssertTrue(gate.waitForExistence(timeout: 20), "the new gate isn't on the page")
        picture("live 05 changed")

        // With the app closed altogether, too.
        app.terminate()
        try tell("change", ["number": "JL73", "gate": "C9", "delay": 45])
        alert("delayed 45m", picturing: "live 05b alert with the app closed").tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        XCTAssertTrue(app.navigationBars["JL 73"].waitForExistence(timeout: 20), "the tap opened another page")
        picture("live 05c opened from closed")

        // And with the app open on another page.
        app.terminate()
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        try tell("change", ["number": "JL73", "gate": "D4", "delay": 45])
        alert("gate D4", picturing: "live 05d alert with the app open").tap()
        XCTAssertTrue(app.navigationBars["JL 73"].waitForExistence(timeout: 20), "the tap opened another page")
        let moved = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'D4'")).firstMatch
        XCTAssertTrue(moved.waitForExistence(timeout: 20), "the new gate isn't on the page")

        // 5. The service goes away. The flight and what is known stay.
        try tell("down")
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.activate()
        let lost = text("The live service can't be reached")
        XCTAssertTrue(lost.waitForExistence(timeout: 30))
        scroll(to: lost)
        picture("live 06 service down")
        try tell("down", ["down": false])
        back()

        // 6. The second free one, and then there are none left.
        addFlight("NH183", shows: "HNL to NRT")
        card("NH 183").tap()
        scroll(to: follow)
        XCTAssertTrue(text("last free live flight").exists)
        follow.tap()
        XCTAssertTrue(app.buttons["Stop Live Updates"].waitForExistence(timeout: 15))
        back()
        addFlight("KE54", shows: "HNL to ICN")
        card("KE 54").tap()
        let plan = app.buttons["See Flight Dash Live"]
        scroll(to: plan)
        picture("live 07 free ones used")
        back()

        // A stopped one can be followed again, though both free ones are used.
        // The way there starts at the form, which sends people to Stop.
        let paidFor = try tell("state")["paidFor"] as? Int
        card("NH 183").tap()
        edit("NH 183")
        XCTAssertTrue(text("tap Stop Live Updates on the flight's page first").exists)
        app.buttons["Cancel"].tap()
        let stop = app.buttons["Stop Live Updates"]
        scroll(to: stop)
        stop.tap()
        let yes = app.sheets.buttons["Stop Live Updates"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        XCTAssertTrue(text("follow this same flight again without using another").exists)
        yes.tap()
        XCTAssertTrue(follow.waitForExistence(timeout: 10), "it leads to the subscription")
        XCTAssertTrue(text("doesn't use another one").exists)
        XCTAssertFalse(plan.exists)
        XCTAssertTrue(try waitUntil(10) { try !followed().contains("NH183") })
        picture("live 07b stopped, can be followed again")
        app.terminate()
        app.launch()
        card("NH 183").tap()
        scroll(to: follow)
        XCTAssertTrue(text("doesn't use another one").exists)
        XCTAssertFalse(plan.exists)
        follow.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 15))
        XCTAssertTrue(try followed().contains("NH183"))
        XCTAssertEqual(try tell("state")["paidFor"] as? Int, paidFor, "it was paid for twice")
        back()
        card("KE 54").tap()
        scroll(to: plan)

        // 7. Subscribe.
        plan.tap()
        let buy = app.buttons["Subscribe for $19.99 a year"]
        XCTAssertTrue(buy.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Restore Purchase"].exists)
        XCTAssertTrue(text("Nothing is deleted").exists)
        XCTAssertTrue(promise(of: 10).exists, "the limit isn't said where it is sold")
        XCTAssertTrue(text("up to 10 live flights a month, charged").exists, "nor next to the price")
        XCTAssertTrue(text("monthly limit for everyone together").exists, "a subscriber could be refused without having been told")
        XCTAssertTrue(text("look-ups of flight numbers have a monthly limit").exists, "that limit too")
        picture("live 08 subscription")
        app.buttons["Close"].tap()
        // Ten flights would be a long walk. The page asks anew each time it opens.
        try tell("flights-per-buyer", ["limit": 1])
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
        plan.tap()
        XCTAssertTrue(promise(of: 1).waitForExistence(timeout: 15), "a changed limit isn't said")
        XCTAssertTrue(buy.waitForExistence(timeout: 20))
        buy.tap()
        XCTAssertTrue(text("You have Live").waitForExistence(timeout: 20))
        picture("live 09 subscribed")
        app.buttons["Close"].tap()
        // The third flight follows without another tap.
        XCTAssertTrue(app.buttons["Stop Live Updates"].waitForExistence(timeout: 20))
        picture("live 10 followed by itself")
        back()

        // That was the month's last one. The next stays in the list, and says why.
        addFlight("JL791", shows: "HNL to KIX")
        card("JL 791").tap()
        let used = text("your subscription includes for")
        scroll(to: used)
        XCTAssertTrue(used.label.contains("are for flights leaving from"))
        XCTAssertFalse(app.buttons["Follow Live"].exists)
        app.swipeUp(velocity: .slow)
        picture("live 10b month used")
        back()

        // 8. It ends: the flights that are about to leave are seen through.
        try store.expireSubscription(productIdentifier: "com.personal.flightdeck.live.yearly")
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.activate()
        sleep(1)   // iOS takes a tap during its opening animation for a drag
        card("KE 54").tap()
        let ended = text("Your subscription has ended")
        for _ in 0..<12 where !ended.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(ended.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Stop Live Updates"].exists)
        picture("live 11 ended")
        back()
        for number in ["JL 73", "NH 183", "KE 54", "JL 791"] { XCTAssertTrue(card(number).exists, "\(number) is gone") }

        // Deleted ones are let go, or their alerts would go on coming. One can
        // be taken back for a few seconds.
        delete("NH 183")
        app.buttons["Undo"].tap()
        XCTAssertTrue(card("NH 183").waitForExistence(timeout: 5))
        XCTAssertTrue(try followed().contains("NH183"))
        // The app is closed while it still could be.
        delete("NH 183")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(try waitUntil(10) { try !followed().contains("NH183") }, "the service still follows a deleted flight")
        app.activate()
        sleep(1)
        // Back in the app it can still be taken back, and is followed as before.
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5), "leaving the app took Undo away")
        app.buttons["Undo"].tap()
        XCTAssertTrue(card("NH 183").waitForExistence(timeout: 5))
        XCTAssertTrue(try waitUntil(15) { try followed().contains("NH183") }, "taken back, but no longer followed")
        // The app stays open, and the seconds pass.
        delete("NH 183")
        XCTAssertTrue(app.buttons["Undo"].waitForNonExistence(timeout: 15))
        XCTAssertTrue(try waitUntil(10) { try !followed().contains("NH183") }, "the service still follows a deleted flight")
        delete("JL 73")
        XCTAssertTrue(app.buttons["Undo"].waitForNonExistence(timeout: 15))
        XCTAssertTrue(try waitUntil(10) { try !followed().contains("JL73") }, "the service still follows a deleted flight")
        XCTAssertEqual(try followed(), ["KE54"])

        // 9. Settings, and deleting what the service holds.
        app.tabBars.buttons["Settings"].tap()
        // The upper row first, because `scroll` only goes down.
        let row = card("Flight Dash Live")
        scroll(to: row)
        row.tap()
        XCTAssertTrue(text("Your subscription ended on").waitForExistence(timeout: 10))
        sleep(3)
        XCTAssertTrue(text("Know before the board does").isHittable, "the page closed by itself")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        let forget = app.buttons["Delete My Live Data"]
        scroll(to: forget)
        picture("live 12 settings")
        forget.tap()
        // The same words in the row and in the question that follows.
        let delete = app.sheets.buttons["Delete My Live Data"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        XCTAssertTrue(text("Deleted.").waitForExistence(timeout: 15))
        XCTAssertTrue(forget.waitForNonExistence(timeout: 5), "there is nothing left to delete")
        XCTAssertTrue(text("Free live flights left").exists, "used ones stay used")
        XCTAssertEqual((try tell("state")["follows"] as? [Any])?.count, 0, "the server still follows something")
        try tell("flights-per-buyer", ["limit": 10])
        store.clearTransactions()
        removeEverything()
    }

    /// The airport takes the gate back and moves the flight to another terminal.
    /// Until it names a new gate, the one the person reads off a screen counts.
    func testAGateThatIsTakenBackGoesAndATypedOneCanBeCorrected() throws {
        try tell("free-used")
        app.launchArguments = ["-hasSeenWelcome", "YES", "-FDLiveService", Self.server]
        app.launch()
        try tell("change", ["number": "JL793", "terminal": "2", "gate": "C1"])
        addFlight("JL793", shows: "HNL to NGO")
        allowAlerts()
        card("JL 793").tap()
        let follow = app.buttons["Follow Live"]
        XCTAssertTrue(text("Live updates").waitForExistence(timeout: 10))
        scroll(to: follow)
        follow.tap()
        XCTAssertTrue(app.buttons["Stop Live Updates"].waitForExistence(timeout: 15))
        XCTAssertTrue(labelled("Gate: C1").waitForExistence(timeout: 10))

        // The service's own gate isn't the person's to change, and the page says why.
        edit("JL 793")
        XCTAssertTrue(text("tap Stop Live Updates on the flight's page first").exists)
        XCTAssertFalse(app.datePickers.firstMatch.exists)
        XCTAssertFalse(field("Gate").exists)
        XCTAssertTrue(field("Seat").exists)
        picture("live 14 edit, the gate is the service's")
        app.buttons["Cancel"].tap()

        sleep(3)   // the phone tells the server where alerts go
        XCUIDevice.shared.press(.home)
        sleep(2)
        try tell("change", ["number": "JL793", "terminal": "1", "gate": NSNull()])
        alert("Terminal 1, not Terminal 2", picturing: "live 15 another terminal").tap()
        XCTAssertTrue(app.navigationBars["JL 793"].waitForExistence(timeout: 20))
        XCTAssertTrue(labelled("Gate: C1").waitForNonExistence(timeout: 20), "the gate in the other terminal is still on the page")

        for gate in ["A5", "A6"] {
            edit("JL 793")
            let field = field("Gate")
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + gate)
            picture("live 16 edit, gate \(gate)")
            app.buttons["Save"].tap()
            XCTAssertTrue(labelled("Gate: \(gate)").waitForExistence(timeout: 10), "\(gate) isn't on the page")
        }
        XCTAssertFalse(labelled("Gate: A5").exists)

        try tell("change", ["number": "JL793", "terminal": "1", "gate": "B7"])
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.activate()
        XCTAssertTrue(labelled("Gate: B7").waitForExistence(timeout: 30), "the airport's word counts")
        XCTAssertFalse(labelled("Gate: A6").exists)
        back()
        app.tabBars.buttons["Settings"].tap()
        removeEverything()
        try tell("change", ["number": "JL793", "terminal": "2", "gate": "C1"])
    }

    /// iOS reads out a form's label twice in some places.
    private func field(_ label: String) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "label == %@ OR label == %@", label, label + ", " + label)).firstMatch
    }

    private func labelled(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func edit(_ name: String) {
        app.buttons["Flight actions"].tap()
        let edit = app.buttons["Edit Flight"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.answer()
        XCTAssertTrue(app.navigationBars["Edit \(name)"].waitForExistence(timeout: 10))
        sleep(1)
    }

    private func followed() throws -> [String] { try tell("state")["follows"] as? [String] ?? [] }

    private func waitUntil(_ seconds: Int, _ isTrue: () throws -> Bool) rethrows -> Bool {
        for _ in 0..<seconds { if try isTrue() { return true }; sleep(1) }
        return try isTrue()
    }

    private func delete(_ name: String) {
        XCTAssertTrue(card(name).waitForExistence(timeout: 10))
        app.removeByLongPress(card(name))
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
    }

    /// On an iPhone, iOS also runs the extension with this alert, which takes the
    /// flight's planned alerts back. That can't be seen here: `simctl push` hands
    /// the alert over like one from the phone itself, and no extension is run, in
    /// the plainest app either. Nor does the Simulator on iOS 26 call
    /// `didReceiveRemoteNotification` in an app it starts for an alert. What
    /// happens from there on is tested in `AlertNewsTests` and `LiveReviewTests`;
    /// the rest is a check in `GO_LIVE.md`.
    func testAFlightIsCancelledWithTheAppClosed() throws {
        try tell("free-used")
        app.launchArguments = ["-hasSeenWelcome", "YES", "-FDLiveService", Self.server]
        app.launch()
        addFlight("JL795", shows: "HNL to NRT")
        allowAlerts()
        card("JL 795").tap()
        let follow = app.buttons["Follow Live"]
        XCTAssertTrue(text("Live updates").waitForExistence(timeout: 10))
        scroll(to: follow)
        follow.tap()
        XCTAssertTrue(app.buttons["Stop Live Updates"].waitForExistence(timeout: 15))
        sleep(3)   // the phone tells the server where alerts go
        app.terminate()
        sleep(1)
        try tell("change", ["number": "JL795", "phase": "cancelled"])
        alert("cancelled", picturing: "live 13 cancelled with the app closed").tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        XCTAssertTrue(app.navigationBars["JL 795"].waitForExistence(timeout: 20), "the tap opened another page")

        // The alert opened the app without its launch arguments, so without a server.
        app.terminate()
        app.launch()
        card("JL 795").tap()
        XCTAssertTrue(text("Cancelled").waitForExistence(timeout: 20))
        picture("live 13b cancelled")
        back()
        app.tabBars.buttons["Settings"].tap()
        removeEverything()
        try tell("change", ["number": "JL795"])
    }

    /// Leaves nothing behind for the tests that need a fresh install.
    private func removeEverything() {
        let remove = app.buttons["Remove All Flights"]
        for _ in 0..<5 { app.swipeDown() }
        // Well inside the page, clear of the title and the tab bar.
        for _ in 0..<15 where !(remove.exists && (200...650).contains(remove.frame.midY)) { app.swipeUp(velocity: .slow) }
        remove.tap()
        let all = app.buttons["Remove All"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
        app.tabBars.buttons["Flights"].tap()
        XCTAssertTrue(app.staticTexts["No flights yet"].waitForExistence(timeout: 5))
    }

    /// The build that goes out today: no address, and nothing of it to see.
    func testWithoutAServerNothingOfItShows() throws {
        app.launchArguments = ["-hasSeenWelcome", "YES", "-FDLiveService", "none"]
        app.launch()
        addFlight("AS900", shows: "HNL to SEA", checksFirst: true)
        card("AS 900").tap()
        XCTAssertTrue(app.staticTexts["Usual times, not confirmed"].waitForExistence(timeout: 15))
        picture("without 01 flight")
        for _ in 0..<8 {
            XCTAssertFalse(app.buttons["Follow Live"].exists)
            XCTAssertFalse(text("live updates").exists)
            app.swipeUp()
        }
        picture("without 02 flight, further down")
        back()
        app.tabBars.buttons["Settings"].tap()
        for _ in 0..<6 {
            XCTAssertFalse(text("Flight Dash Live").exists)
            XCTAssertFalse(text("live data").exists)
            XCTAssertFalse(app.buttons["Delete My Live Data"].exists)
            app.swipeUp()
        }
        picture("without 03 settings")
        removeEverything()
    }
}
