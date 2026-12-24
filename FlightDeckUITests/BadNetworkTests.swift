import XCTest

/// No connection, a refused one and one that never answers. Everything the
/// phone can do by itself works, and the rest says what is wrong.
final class BadNetworkTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func testWithoutAConnection() { walk("off") }
    func testWithEveryConnectionRefused() { walk("refused") }
    func testWithAConnectionThatNeverAnswers() { walk("slow") }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func text(_ part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    private func scroll(to element: XCUIElement) {
        for _ in 0..<12 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.exists && element.isHittable)
    }

    private func search(_ typed: String) {
        let plus = app.buttons["Add Flight"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 20))
        plus.tap()
        let number = app.textFields.firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 10))
        number.tap()
        number.typeText(typed)
        app.buttons["Find Flight"].tap()
    }

    private func walk(_ kind: String) {
        app.launchArguments = ["-hasSeenWelcome", "YES", "-FDNetwork", kind, "-FDLiveService", "http://127.0.0.1:8787"]
        app.launch()
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS 'AS 900'")).firstMatch
        // Left by a run that failed half-way.
        if card.waitForExistence(timeout: 5) { remove(card) }

        // A number only the service could know.
        search("BA117")
        XCTAssertTrue(text("The live service couldn't be asked just now").waitForExistence(timeout: 30))
        picture("\(kind) 01 search")
        app.buttons["Cancel"].firstMatch.tap()

        // One the phone knows.
        search("AS900")
        let found = app.buttons.containing(NSPredicate(format: "label CONTAINS 'HNL to SEA'")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10))
        found.tap()
        app.navigationBars["Add Flight"].buttons["Add"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(app.staticTexts["Usual times, not confirmed"].waitForExistence(timeout: 15))

        // Following it isn't possible, and says so without using anything up.
        let follow = app.buttons["Follow Live"]
        scroll(to: follow)
        follow.tap()
        XCTAssertTrue(text("Live updates can't be started right now").waitForExistence(timeout: 45))
        picture("\(kind) 02 follow")
        app.navigationBars.buttons.firstMatch.tap()

        app.tabBars.buttons["Airports"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("JFK")
        let airport = app.buttons.containing(NSPredicate(format: "label CONTAINS 'JFK'")).firstMatch
        XCTAssertTrue(airport.waitForExistence(timeout: 10))
        airport.tap()
        XCTAssertTrue(text("Couldn't reach the FAA").waitForExistence(timeout: 30))
        XCTAssertTrue(text("No weather report for JFK").waitForExistence(timeout: 30))
        picture("\(kind) 03 airport")

        app.tabBars.buttons["Odds"].tap()
        XCTAssertTrue(app.buttons["Compare Flights"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Logbook"].tap()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))

        // Nothing to buy, but that has to be found out first.
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Flight Dash Live'")).firstMatch
        scroll(to: row)
        row.tap()
        if kind == "slow" {
            XCTAssertTrue(text("Checking whether it can be bought").waitForExistence(timeout: 5))
            XCTAssertFalse(text("can't be bought").exists)
            XCTAssertFalse(text("nothing to buy yet").exists)
            picture("\(kind) 04 checking")
        }
        let answer = text("The live service can't be reached right now, so there's nothing to buy yet")
        XCTAssertTrue(answer.waitForExistence(timeout: 30))
        sleep(1)   // it can be there before the page has finished opening
        scroll(to: answer)
        picture("\(kind) 05 subscription")
        app.buttons["Close"].tap()

        // Nothing left behind for the tests that need a fresh install.
        app.tabBars.buttons["Flights"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        remove(card)
        XCTAssertTrue(app.staticTexts["No flights yet"].waitForExistence(timeout: 10))
    }

    private func remove(_ card: XCUIElement) {
        card.press(forDuration: 1.2)
        app.buttons["Remove Flight"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 10))
    }
}
