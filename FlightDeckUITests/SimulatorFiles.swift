import StoreKitTest
import UIKit
import XCTest

/// In a simulator every app's files are ordinary files on the Mac, next to this test's own.
/// So a test can fill the app's list, or put a file where the Files app shows it.
enum SimulatorFiles {
    /// The app's saved list. Nil until the app has been opened once.
    static var savedFlights: URL? {
        existing(folder("Data/Application", of: "com.personal.flightdeck")?.appendingPathComponent("Library/Application Support"))?
            .appendingPathComponent("flights.json")
    }

    /// "On My iPhone" in the Files app.
    static var onMyIPhone: URL? {
        existing(folder("Shared/AppGroup", of: "group.com.apple.FileProvider.LocalStorage")?.appendingPathComponent("File Provider Storage"))
    }

    static func forgetFlights() {
        if let file = savedFlights { try? FileManager.default.removeItem(at: file) }
    }

    /// Takes back what `chooseFile` put there.
    static func forgetFiles() {
        guard let folder = onMyIPhone, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name.hasPrefix("made-up-") { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
    }

    private static func existing(_ url: URL?) -> URL? {
        url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    private static func folder(_ kind: String, of identifier: String) -> URL? {
        // This test's own folder is <containers>/Data/Application/<id>.
        let containers = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let all = try? FileManager.default.contentsOfDirectory(at: containers.appendingPathComponent(kind), includingPropertiesForKeys: nil)
        return all?.first {
            let about = NSDictionary(contentsOf: $0.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist"))
            return about?["MCMMetadataIdentifier"] as? String == identifier
        }
    }
}

extension SKTestSession {
    /// Only a refund does: the app keeps Plus when the App Store merely finds no purchase.
    /// Left on, it would change what the tests after this one see.
    func takePlusBack() throws {
        for bought in allTransactions() { try refundTransaction(identifier: bought.identifier) }
    }
}

/// A flight as the app saves it.
enum SavedFlight {
    static func leaving(_ leaves: Date, _ number: Int, from: String, to: String, for hours: Double = 5.4) -> [String: Any] {
        func text(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
        return ["id": UUID().uuidString, "airlineName": "Delta Air Lines", "airlineCode": "DL", "flightNumber": "\(number)",
                "originIATA": from, "destinationIATA": to, "phase": "scheduled", "isLiveData": false, "source": "timetable",
                "scheduledDeparture": text(leaves), "scheduledArrival": text(leaves.addingTimeInterval(hours * 3600)), "lastUpdated": text(Date())]
    }

    /// Early enough that other flights leave later the same day.
    static func tomorrow(_ number: Int, from: String = "SFO", to: String = "JFK", hour: Int = 7) -> [String: Any] {
        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let day = pacific.startOfDay(for: pacific.date(byAdding: .day, value: 1, to: Date())!)
        return leaving(day.addingTimeInterval(Double(hour) * 3600), number, from: from, to: to, for: from == "SFO" ? 5.4 : 1.3)
    }
}

extension XCUIApplication {
    /// The first button whose label has this in it.
    func button(_ part: String) -> XCUIElement {
        buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    /// Along the right margin: a swipe that lands on a map moves the map.
    func scrollDown() {
        func point(_ y: Double) -> XCUICoordinate { coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: y)) }
        point(0.7).press(forDuration: 0.02, thenDragTo: point(0.35))
    }

    /// Follows a link into the app the way a widget does. `open(_: URL)` would start the app anew.
    func follow(_ link: String) {
        XCUIDevice.shared.system.open(URL(string: link)!)
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Open"]
        if ask.waitForExistence(timeout: 2) { ask.tap() }
    }

    /// Apple's page for picking a file. It is drawn by another app and takes a few seconds.
    var filePicker: XCUIElement { navigationBars["FullDocumentManagerViewControllerNavigationBar"] }
    var photoPicker: XCUIElement { navigationBars["Photos"] }

    /// Picks a file under On My iPhone, after putting all of them there. Their names start with "made-up-".
    func chooseFile(_ name: String, from files: [String: Data]) throws {
        XCTAssertTrue(filePicker.waitForExistence(timeout: 20))
        // The folder appears when the picker is opened for the first time.
        let deadline = Date(timeIntervalSinceNow: 10)
        while SimulatorFiles.onMyIPhone == nil, Date() < deadline { usleep(200_000) }
        let folder = try XCTUnwrap(SimulatorFiles.onMyIPhone, "this test needs a simulator")
        for (name, content) in files where (try? Data(contentsOf: folder.appendingPathComponent(name))) != content {
            try content.write(to: folder.appendingPathComponent(name))
        }
        // It opens on Recents, or where it was last time.
        let file = cells.matching(NSPredicate(format: "label BEGINSWITH %@", name.components(separatedBy: ".")[0])).firstMatch
        let here = cells.matching(NSPredicate(format: "identifier BEGINSWITH 'DOC.sidebar.item.On My iPhone'")).firstMatch
        if !file.waitForExistence(timeout: 4) {
            let browse = tabBars["DOC.browsingModeTabBar"].buttons["Browse"]
            browse.tap()
            if !here.waitForExistence(timeout: 4) { browse.tap() }
            XCTAssertTrue(here.waitForExistence(timeout: 10))
            here.tap()
        }
        XCTAssertTrue(file.waitForExistence(timeout: 15), "\(name) isn't in the list")
        XCTAssertTrue(file.isEnabled, "\(name) can't be picked")
        file.tap()
    }

    /// The first words on screen with this in them, wherever they are read out.
    func staticText(_ part: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// Starts the app with exactly these flights in its list.
    func open(with flights: [[String: Any]]) throws {
        // On a new simulator the app and its folder appear with the first launch.
        if SimulatorFiles.savedFlights == nil {
            launch()
            XCTAssertTrue(tabBars.firstMatch.waitForExistence(timeout: 30))
        }
        terminate()
        let file = try XCTUnwrap(SimulatorFiles.savedFlights, "this test needs a simulator")
        try JSONSerialization.data(withJSONObject: flights).write(to: file)
        launch()
        let first = flights.isEmpty ? staticTexts["No flights yet"] : button("DL 900")
        XCTAssertTrue(first.waitForExistence(timeout: 30))
    }
}

/// A flight that doesn't exist, San Francisco to New York in five days, in the forms people have one in.
struct MadeUpFlight {
    var number: Int
    private let leaves: Date
    private let lands: Date

    init(_ number: Int) {
        self.number = number
        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let day = pacific.date(byAdding: .day, value: 5, to: Date())!
        leaves = pacific.date(bySettingHour: 8, minute: 15, second: 0, of: day)!
        lands = leaves.addingTimeInterval(5.5 * 3600)
    }

    private func text(_ date: Date, _ format: String, _ zone: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: zone)
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// One line, as people name a calendar entry.
    var line: String {
        "UA \(number) SFO to JFK \(text(leaves, "MMMM d, yyyy", "America/Los_Angeles")) 8:15 AM - 4:45 PM"
    }

    var email: String {
        """
        Your trip is confirmed
        Confirmation: ABC123
        \(text(leaves, "EEEE, MMMM d, yyyy", "America/Los_Angeles"))
        Flight UA \(number)
        San Francisco (SFO) 8:15 AM
        New York (JFK) 4:45 PM
        Seat 12A
        """
    }

    var calendarFile: Data {
        Data("""
        BEGIN:VCALENDAR\r
        VERSION:2.0\r
        BEGIN:VEVENT\r
        UID:made-up-\(number)\r
        SUMMARY:Flight to New York (UA \(number))\r
        DESCRIPTION:UA \(number) SFO to JFK\r
        DTSTART:\(text(leaves, "yyyyMMdd'T'HHmmss'Z'", "UTC"))\r
        DTEND:\(text(lands, "yyyyMMdd'T'HHmmss'Z'", "UTC"))\r
        END:VEVENT\r
        END:VCALENDAR\r

        """.utf8)
    }

    var pdf: Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { page in
            page.beginPage()
            (email as NSString).draw(in: CGRect(x: 60, y: 60, width: 500, height: 600), withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
        }
    }

    /// What the barcode on a boarding pass says.
    private var barcode: String {
        "M1DOE/JANE            EABC123 SFOJFKUA " + String(format: "%04d", number) + " " + text(leaves, "DDD", "America/Los_Angeles") + "Y012A0034 100"
    }

    /// A Wallet pass: a ZIP, here without compression, holding `pass.json`.
    var pass: Data {
        let facts: [String: Any] = [
            "formatVersion": 1,
            "barcodes": [["format": "PKBarcodeFormatAztec", "message": barcode, "messageEncoding": "iso-8859-1"]],
            "semantics": ["originalDepartureDate": ISO8601DateFormatter().string(from: leaves),
                          "originalArrivalDate": ISO8601DateFormatter().string(from: lands), "departureGate": "F12"],
        ]
        let json = try! JSONSerialization.data(withJSONObject: facts), name = Data("pass.json".utf8)
        var sum: UInt32 = 0xffff_ffff
        for byte in json {
            sum ^= UInt32(byte)
            for _ in 0..<8 { sum = (sum & 1 == 1) ? (sum >> 1) ^ 0xedb8_8320 : sum >> 1 }
        }
        // What the entry's own header and the directory at the end both say about it.
        var about = little(20, 2)
        about += little(0, 8)
        about += little(Int(~sum), 4)
        about += little(json.count, 4)
        about += little(json.count, 4)
        about += little(name.count, 2)
        about += little(0, 2)
        let entry = little(0x0403_4b50, 4) + about + name + json
        let directory = little(0x0201_4b50, 4) + little(20, 2) + about + little(0, 14) + name
        var end = little(0x0605_4b50, 4)
        end += little(0, 4)
        end += little(1, 2)
        end += little(1, 2)
        end += little(directory.count, 4)
        end += little(entry.count, 4)
        end += little(0, 2)
        return entry + directory + end
    }

    /// ZIP writes its numbers lowest byte first.
    private func little(_ value: Int, _ bytes: Int) -> Data {
        var data = Data()
        for place in 0..<bytes { data.append(place < 8 ? UInt8((value >> (8 * place)) & 0xff) : 0) }
        return data
    }
}

extension XCUIElement {
    /// Answers a menu or question of iOS's own. It takes no taps while it is still
    /// opening, and closes as soon as it has taken one: still there means not taken.
    func answer() {
        sleep(1)
        tap()
        if !waitForNonExistence(timeout: 3) { tap() }
    }
}

extension XCUIApplication {
    /// Removes a flight from the list through the menu of its card.
    func removeByLongPress(_ card: XCUIElement) {
        card.press(forDuration: 1.2)
        let remove = buttons["Remove Flight"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.answer()
    }
}
