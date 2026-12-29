import XCTest
@testable import FlightDeck

/// The FAA's list of closed airports, most of which are open for airlines. The entries are from
/// its feed of 25 December 2026, 06:39 UTC, with their line break; phone numbers are made up.
final class ClosedAirportTests: XCTestCase {
    private final class Feed: URLProtocol {
        static var xml = ""
        override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == "nasstatus.faa.gov" }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(Self.xml.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private typealias Entry = (code: String, reason: String?)
    private let full: [Entry] = [
        ("LMT", "!LMT 12/025 LMT AD AP CLSD EXC 2HR &#xd;\nPPR 133.975/541-555-0100 2612250600-2612251600"),
        ("CDW", "!CDW 12/036 CDW AD AP CLSD 2612241500-2612251700"),
    ]
    private let partial: [Entry] = [
        ("LAX", "!LAX 05/277 LAX AD AP CLSD TO NON SKED TRANSIENT GA ACFT EXC 24HR PPR CTC 310-555-0100 OR 310-555-0199 2605271826-2705281600"),
        ("HNL", "!HNL 11/427 HNL AD AP CLSD TO V-22 VTOL 2611261248-2712291800"),
        ("SAN", "!SAN 10/004 SAN AD AP CLSD TO NON SKED TRANSIENT GA ACFT EXC PPR 619-555-0100 2610011633-2701010800"),
        ("MLB", "!MLB 12/055 MLB AD AP CLSD TO DIVERSION AIR CARRIER ACFT 2612250045-2612251200"),
        ("LAS", "!LAS 10/160 LAS AD AP CLSD TO NON SKED TRANSIENT GA ACFT EXC 24HR PPR 702-555-0100 2610281926-2701272300"),
        ("HNL", "!HNL 11/428 HNL AD AP CLSD TO F-35 VTOL 2611261248-2712291800"),
    ]

    override func setUp() { URLProtocol.registerClass(Feed.self) }
    override func tearDown() { URLProtocol.unregisterClass(Feed.self) }

    /// What the app makes of these entries, two lists under the same heading as in the feed.
    private func events(_ first: [Entry], _ second: [Entry] = []) async -> [AirportEvent] {
        func list(_ entries: [Entry]) -> String {
            "<Delay_type><Name>Airport Closures</Name><Airport_Closure_List>" + entries.map {
                "<Airport><ARPT>\($0.code)</ARPT>" + ($0.reason.map { "<Reason>\($0)</Reason>" } ?? "")
                    + "<Start>May 27 at 18:26 UTC.</Start><Reopen>May 28 at 16:00 UTC.</Reopen></Airport>"
            }.joined() + "</Airport_Closure_List></Delay_type>"
        }
        Feed.xml = "<AIRPORT_STATUS_INFORMATION>" + list(first) + list(second) + "</AIRPORT_STATUS_INFORMATION>"
        return await FAAStatusService().allEvents()
    }

    private func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: "2026-12-\(text):00Z")! }

    /// How many minutes the closure adds to a flight, seen from 06:39 UTC unless said otherwise.
    private func minutes(_ reason: String?, from: String = "CDW", to: String = "BOS", leaves: String, lands: String, now: String = "25T06:39") async -> Int {
        let flight = Flight(airlineName: "Delta Air Lines", airlineCode: "DL", flightNumber: "9001", originIATA: from, destinationIATA: to,
                            scheduledDeparture: utc(leaves), scheduledArrival: utc(lands))
        let events = await events([("CDW", reason)])
        let context = ForecastContext(originEvents: from == "CDW" ? events : [], destinationEvents: to == "CDW" ? events : [])
        func delay(_ context: ForecastContext) -> Int? {
            ArrivalForecaster.forecast(for: flight, history: [], context: context, now: utc(now))?.expectedDelayMinutes
        }
        guard let with = delay(context), let without = delay(ForecastContext()) else { XCTFail("no forecast"); return -1 }
        return with - without
    }

    // MARK: - Who is kept out

    func testOnlyFullClosuresCount() async {
        let found = await events(full, partial)
        XCTAssertEqual(found.map(\.airportIATA), ["LMT", "CDW"])
        XCTAssertEqual(found.map(\.kind), [.closure, .closure])
    }

    func testAnAirportWithBothIsClosed() async {
        let found = await events([full[1]], [("CDW", "!CDW 12/040 CDW AD AP CLSD TO V-22 VTOL 2611261248-2712291800")])
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.reason, full[1].reason)
    }

    func testAReasonThatCannotBeReadIsAClosure() async {
        for reason in [nil, "", "&#xd;\n", "SEE NOTAM", "CDW AD AP CLSD 2613451500-2612251700", "CDW AD AP CLSD 2612251700-2612241500"] {
            let added = await minutes(reason, leaves: "25T12:00", lands: "25T13:30")
            XCTAssertEqual(added, 60, reason ?? "no reason")
        }
    }

    /// "CLSD TO" can name the airlines too, and an exception can be for them.
    func testClosedToAirlines() async {
        for who in ["TO ALL ACFT", "TO AIR CARRIER ACFT", "TO SKED AIR &#xd;\nCARRIER ACFT", "EXC PPR", "EXC MIL ACFT"] {
            let found = await events([("CDW", "!CDW 12/036 CDW AD AP CLSD \(who) 2612241500-2612251700")])
            XCTAssertEqual(found.count, 1, who)
        }
        for who in ["TO NON SKED AIR CARRIER ACFT", "TO &#xd;\nALL GA ACFT", "EXC SKED AIR CARRIER", "TO ALL ACFT EXC SKED ACR"] {
            let found = await events([("CDW", "!CDW 12/036 CDW AD AP CLSD \(who) 2612241500-2612251700")])
            XCTAssertEqual(found.count, 0, who)
        }
    }

    // MARK: - The forecast

    func testTheForecastOfAFlightFromLosAngeles() async {
        for notice in partial {
            let added = await minutes(notice.reason, leaves: "25T09:00", lands: "25T14:00")
            XCTAssertEqual(added, 0, notice.code)
        }
    }

    func testAClosureCountsOnlyWhileTheFlightIsThere() async {
        // Until 17:00 UTC.
        let closed = full[1].reason
        var added = await minutes(closed, leaves: "25T12:00", lands: "25T13:30")
        XCTAssertEqual(added, 60, "leaves while closed")
        added = await minutes(closed, leaves: "25T17:30", lands: "25T19:00")
        XCTAssertEqual(added, 0, "leaves after it reopens")
        added = await minutes(closed, from: "BOS", to: "CDW", leaves: "25T15:00", lands: "25T16:30")
        XCTAssertEqual(added, 60, "lands while closed")
        added = await minutes(closed, from: "BOS", to: "CDW", leaves: "25T16:00", lands: "25T17:30")
        XCTAssertEqual(added, 0, "lands after it reopens")

        let tonight = "!CDW 12/036 CDW AD AP CLSD 2612251500-2612251700"
        added = await minutes(tonight, leaves: "25T14:00", lands: "25T15:30")
        XCTAssertEqual(added, 0, "gone before it closes")
        added = await minutes(tonight, from: "BOS", to: "CDW", leaves: "25T13:00", lands: "25T14:30")
        XCTAssertEqual(added, 0, "there before it closes")
    }

    func testAnEstimatedEndIsNoEnd() async {
        let notice = "!CDW 12/036 CDW AD AP CLSD 2612241500-2612251000EST"
        var added = await minutes(notice, leaves: "25T12:00", lands: "25T13:30")
        XCTAssertEqual(added, 0, "expected to be over by then")
        added = await minutes(notice, leaves: "25T12:00", lands: "25T13:30", now: "25T11:00")
        XCTAssertEqual(added, 60, "still closed an hour after it was expected to be over")
        added = await minutes("!CDW 12/036 CDW AD AP CLSD 2612241500-PERM", leaves: "25T12:00", lands: "25T13:30")
        XCTAssertEqual(added, 60, "for good")
    }

    // MARK: - Days and hours

    /// "MON-FRI 0330-1430" is the FAA manual's own example. The flight leaves on a Friday at noon, UTC.
    func testAClosureOnCertainDaysAndHours() async {
        let closed = ["DLY 0330-1430", "DAILY 1100-1300", "0330-1430", "DLY 1100-0300", "MON-FRI 0330-1430", "FRI 1100-1300", "MON WED FRI 1100-1300",
                      "MON, WED, FRI 1100-1300", "FRI-MON 1100-1300", "THU-TUE 1100-1300", "THU 2200-1300", "MON 0100-0200 FRI 0500-0600 1100-1300", "FRI", "FRI 0000-2359"]
        let open = ["DLY 2200-1000", "0330-1200", "MON-FRI 0330-1000", "SAT 1100-1300", "MON, WED 1100-1300", "SAT-THU 1100-1300", "FRI 2200-1300",
                    "MON 0100-0200 TUE 1100-1300", "SAT SUN"]
        for schedule in closed + open {
            let added = await minutes("!CDW 12/036 CDW AD AP CLSD EXC PPR \(schedule) 2612010330-2612311430", leaves: "25T12:00", lands: "25T13:30")
            XCTAssertEqual(added, closed.contains(schedule) ? 60 : 0, schedule)
        }
    }

    /// 22:45 on Friday in New York is 03:45 on Saturday in UTC, which is what the notice means.
    func testFridayEveningIsSaturday() async {
        for (schedule, expected) in [("MON-FRI 0330-1430", 0), ("SAT 0330-1430", 60), ("FRI 2200-0400", 60), ("SAT 2200-0400", 0), ("FRI-MON 0330-1430", 60)] {
            let added = await minutes("!CDW 12/036 CDW AD AP CLSD \(schedule) 2612010330-2612311430", leaves: "26T03:45", lands: "26T05:15")
            XCTAssertEqual(added, expected, schedule)
        }
    }

    /// San Antonio's code is SAT, and the one of Hailey, Idaho, is SUN.
    func testAnAirportNamedLikeADay() async {
        let added = await minutes("!SAT 12/036 SAT AD AP CLSD 2612241500-2612251700", leaves: "25T12:00", lands: "25T13:30")
        XCTAssertEqual(added, 60)
    }

    func testAScheduleThatCannotBeReadIsNotToldAsAFact() async {
        func detail(_ reason: String?) async -> (label: String, detail: String)? {
            let flight = Flight(airlineName: "Delta Air Lines", airlineCode: "DL", flightNumber: "9001", originIATA: "CDW", destinationIATA: "BOS",
                                scheduledDeparture: utc("25T12:00"), scheduledArrival: utc("25T13:30"))
            let context = ForecastContext(originEvents: await events([("CDW", reason)]))
            let factors = ArrivalForecaster.forecast(for: flight, history: [], context: context, now: utc("25T06:39"))?.factors
            return factors?.first { $0.minutes == 60 }.map { ($0.label, $0.detail) }
        }
        for schedule in ["SR-SS", "DLY EXC SUN 0900-1300", "EXC SAT SUN 0900-1300", "0900-1300 MON-FRI", "WKDAYS 0900-1300", "MON-FRI 0900-2560", "MON 0900-1300 TUE"] {
            let text = await detail("!CDW 12/036 CDW AD AP CLSD EXC PPR \(schedule) 2612010330-2612311430")
            XCTAssertEqual(text?.label, "Closure Listed at CDW", schedule)
            XCTAssertEqual(text?.detail, "The FAA lists a closure at CDW from May 27 at 18:26 UTC to May 28 at 16:00 UTC, only at certain times: \(schedule), in UTC.")
        }
        var text = await detail(nil)
        XCTAssertEqual(text?.detail, "The FAA lists a closure at CDW from May 27 at 18:26 UTC to May 28 at 16:00 UTC.")
        text = await detail("!CDW 12/036 CDW AD AP CLSD MON-FRI 0330-1430 2612010330-2612311430")
        XCTAssertEqual(text?.label, "Airport Closed at CDW")
        XCTAssertEqual(text?.detail, "The field is closed when this flight is due to leave.")
    }
}
