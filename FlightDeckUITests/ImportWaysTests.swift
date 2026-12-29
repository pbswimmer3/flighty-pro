import UIKit
import XCTest

/// Every way to bring a flight in, from the button on Add Flight to the flight in the list.
///
/// In build 10 the pages behind these buttons closed half a second after they opened and took
/// Add Flight with them, so nobody could paste a confirmation. All flights here are made up.
/// A simulator has no camera, so Scan Boarding Pass isn't offered there and isn't tested.
/// The picture has to be in Photos first: `xcrun simctl addmedia booted FlightDeckUITests/boarding-pass.png`.
final class ImportWaysTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var addFlight: XCUIElement { app.navigationBars["Add Flight"] }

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

    func testEveryWayInStaysOpen() throws {
        app.resetAuthorizationStatus(for: .calendar)
        for _ in 1...3 {
            try openAddFlight()
            app.buttons["Paste Confirmation"].tap()
            staysOpen(app.navigationBars["Paste Confirmation"], "Paste Confirmation")
            app.navigationBars["Paste Confirmation"].buttons["Cancel"].tap()
            backOnAddFlight()

            app.buttons["Open a File"].tap()
            staysOpen(app.filePicker, "the file picker")
            app.filePicker.buttons["Cancel"].tap()
            backOnAddFlight()

            app.buttons["Photo or Screenshot"].tap()
            staysOpen(app.photoPicker, "the photo picker")
            app.photoPicker.buttons["Cancel"].tap()
            backOnAddFlight()

            app.buttons["Find in Calendar"].tap()
            answerCalendarQuestion("Don’t Allow")
            staysOpen(app.staticText("can't see your calendar"), "the message about the calendar")
            backOnAddFlight()
        }
    }

    func testAPastedConfirmation() throws {
        try openAddFlight()
        app.buttons["Paste Confirmation"].tap()
        let text = app.textViews["Confirmation text"]
        XCTAssertTrue(text.waitForExistence(timeout: 10))

        // Something else first: it says so, and the next try is one tap away.
        text.tap()
        text.typeText("Order 66 shipped, total $123.45")
        app.buttons["Find Flights"].tap()
        XCTAssertTrue(app.staticText("No flight found in there").waitForExistence(timeout: 10))
        backOnAddFlight()

        UIPasteboard.general.string = MadeUpFlight(121).email
        app.buttons["Paste Confirmation"].tap()
        XCTAssertTrue(app.navigationBars["Paste Confirmation"].waitForExistence(timeout: 10))
        app.buttons["Paste"].firstMatch.tap()
        let find = app.buttons["Find Flights"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: find)
        waitForExpectations(timeout: 10)
        find.tap()
        checkAndAdd("UA 121")
    }

    func testFiles() throws {
        let flights = (131...134).map(MadeUpFlight.init)
        let files = ["made-up-calendar.ics": flights[0].calendarFile, "made-up-pass.pkpass": flights[1].pass,
                     "made-up-itinerary.pdf": flights[2].pdf, "made-up-email.txt": Data(flights[3].email.utf8)]
        try openAddFlight()
        for (n, name) in ["made-up-calendar.ics", "made-up-pass.pkpass", "made-up-itinerary.pdf", "made-up-email.txt"].enumerated() {
            if n > 0 { app.navigationBars["My Flights"].buttons["Add Flight"].tap() }
            XCTAssertTrue(app.buttons["Open a File"].waitForExistence(timeout: 10))
            app.buttons["Open a File"].tap()
            try app.chooseFile(name, from: files)
            checkAndAdd("UA \(flights[n].number)")
        }
    }

    /// The barcode has no times in it, so they are filled in on the way.
    func testAPictureOfABoardingPass() throws {
        try openAddFlight()
        app.buttons["Photo or Screenshot"].tap()
        XCTAssertTrue(app.photoPicker.waitForExistence(timeout: 20))
        let newest = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(newest.waitForExistence(timeout: 10))
        // Apple's grid says its pictures can't be tapped.
        newest.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(review.waitForExistence(timeout: 30), "no review page. Is boarding-pass.png the newest picture in Photos?")
        app.buttons["Fill In What's Missing"].tap()
        for time in ["Departs (SFO time)", "Arrives (JFK time)"] {
            let button = app.button(time)
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            button.tap()
        }
        app.navigationBars["Check Flight"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Change Details"].waitForExistence(timeout: 10))
        checkAndAdd("UA 122")
    }

    func testAFlightInTheCalendar() throws {
        let calendar = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        calendar.launch()
        let new = calendar.buttons["add-plus-button"]
        XCTAssertTrue(new.waitForExistence(timeout: 20))
        new.tap()
        let title = calendar.textFields["title-field"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        title.typeText(MadeUpFlight(151).line)
        calendar.buttons["add-button"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 10))
        calendar.terminate()

        app.resetAuthorizationStatus(for: .calendar)
        try openAddFlight()
        app.buttons["Find in Calendar"].tap()
        answerCalendarQuestion("Allow Full Access")
        checkAndAdd("UA 151")
    }

    // MARK: - Steps

    private func openAddFlight() throws {
        try app.open(with: [])
        app.navigationBars["My Flights"].buttons["Add Flight"].tap()
        XCTAssertTrue(addFlight.waitForExistence(timeout: 10))
    }

    private func staysOpen(_ page: XCUIElement, _ what: String) {
        XCTAssertTrue(page.waitForExistence(timeout: 20), "\(what) didn't open")
        sleep(5)
        XCTAssertTrue(page.exists, "\(what) closed by itself")
    }

    /// Add Flight is there and answers.
    private func backOnAddFlight() {
        let button = app.buttons["Paste Confirmation"]
        XCTAssertTrue(button.waitForExistence(timeout: 10) && addFlight.exists, "Add Flight is gone")
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: button)
        waitForExpectations(timeout: 10)
    }

    private var review: XCUIElement { app.navigationBars.matching(NSPredicate(format: "identifier BEGINSWITH 'Check'")).firstMatch }

    /// From the review page to the flight in the list.
    private func checkAndAdd(_ flight: String) {
        XCTAssertTrue(review.waitForExistence(timeout: 30), "the review page didn't open")
        XCTAssertTrue(app.switches.matching(NSPredicate(format: "label CONTAINS %@", flight)).firstMatch.waitForExistence(timeout: 5), "\(flight) isn't on the review page")
        let add = review.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add'")).firstMatch
        XCTAssertTrue(add.isEnabled)
        add.tap()
        XCTAssertTrue(app.navigationBars["My Flights"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.button(flight).waitForExistence(timeout: 10), "\(flight) isn't in the list")
    }

    private func answerCalendarQuestion(_ answer: String) {
        let button = springboard.buttons[answer]
        if button.waitForExistence(timeout: 5) { button.answer() }
    }
}
