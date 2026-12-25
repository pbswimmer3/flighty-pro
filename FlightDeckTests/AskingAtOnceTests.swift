import XCTest
@testable import FlightDeck

/// Without a connection every question waits until it gives up, so none may wait for another.
final class AskingAtOnceTests: XCTestCase {
    /// Answers nothing, one second after being asked.
    private final class NoAnswer: URLProtocol {
        static let lock = NSLock()
        static var asked: [String] = []
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            Self.lock.withLock { Self.asked.append(request.url?.absoluteString ?? "") }
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [self] in client?.urlProtocol(self, didFailWithError: URLError(.timedOut)) }
        }
    }

    override func setUp() {
        NoAnswer.lock.withLock { NoAnswer.asked = [] }
        URLProtocol.registerClass(NoAnswer.self)
    }

    override func tearDown() { URLProtocol.unregisterClass(NoAnswer.self) }

    private func asked(_ part: String) -> Int { NoAnswer.lock.withLock { NoAnswer.asked.filter { $0.contains(part) }.count } }

    func testTwoAskersShareOneQuestion() async {
        let faa = FAAStatusService(), weather = WeatherService()
        async let a = faa.events(for: "SFO")
        async let b = faa.events(for: "JFK")
        async let c = weather.metar(icao: "KSFO")
        async let d = weather.metar(icao: "ksfo")
        async let e = weather.metar(icao: "KJFK")
        _ = await (a, b, c, d, e)
        XCTAssertEqual(asked("nasstatus.faa.gov"), 1)
        XCTAssertEqual(asked("KSFO"), 1)
        XCTAssertEqual(asked("KJFK"), 1)
        // A question without an answer is asked again the next time.
        _ = await faa.events(for: "SFO")
        XCTAssertEqual(asked("nasstatus.faa.gov"), 2)
    }

    func testTheSignalsOfAFlightWaitOnlyOnce() async {
        let now = Date()
        // Airports no other test asks about, so nothing is remembered.
        let flight = Flight(airlineName: "Delta Air Lines", airlineCode: "DL", flightNumber: "9001", originIATA: "BOI", destinationIATA: "GEG",
                            scheduledDeparture: now.addingTimeInterval(3600), scheduledArrival: now.addingTimeInterval(9000))
        let signals = await FlightIntel.signals(for: flight, now: now)
        XCTAssertLessThan(Date().timeIntervalSince(now), 2.5)
        XCTAssertEqual(signals.first?.title, "Couldn't check everything")
        XCTAssertEqual(asked("KBOI") + asked("KGEG"), 2)
    }
}
