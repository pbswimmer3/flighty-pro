import XCTest
@testable import FlightDeck

/// The server sends the alerts while the app is closed, and the app says the
/// same things while it is open. One list of cases holds both to it.
final class LiveAlertTests: XCTestCase {
    private struct Cases: Decodable {
        struct Case: Decodable { var name: String; var old: State; var new: State; var says: [[String]] }
        struct State: Decodable {
            var status: String?
            var terminal, gate, arrGate, belt, tail, model: String?
            var depEst, depAct, arrEst: Double?
        }
        var cases: [Case]
    }

    private func flight(_ state: Cases.State, hasTail: Bool) -> Flight {
        let leaves = Date(timeIntervalSince1970: 1_799_766_000)   // 12 January 2027, 15:00 UTC
        let lands = leaves + 8 * 3600
        var flight = Flight(airlineName: "British Airways", airlineCode: "BA", flightNumber: "117", originIATA: "LHR", destinationIATA: "JFK",
                            scheduledDeparture: leaves, scheduledArrival: lands)
        flight.isLiveData = true
        flight.departureTerminal = state.terminal ?? "5"
        flight.departureGate = state.gate
        flight.arrivalGate = state.arrGate
        flight.baggageClaim = state.belt
        flight.registration = state.tail ?? (hasTail ? "G-TEST" : nil)
        flight.aircraftModel = state.model ?? "Boeing 777-300ER"
        flight.estimatedDeparture = state.depEst.map { leaves + $0 * 60 }
        flight.actualDeparture = state.depAct.map { leaves + $0 * 60 }
        flight.estimatedArrival = state.arrEst.map { lands + $0 * 60 }
        flight.phase = AeroDataBoxProvider.phase(from: ["en_route": "enroute", "cancelled": "canceled"][state.status] ?? state.status)
        return flight
    }

    func testTheAppSaysWhatTheServerSays() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("server/test/change-cases.json")
        let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: file)).cases
        XCTAssertGreaterThan(cases.count, 15)
        for item in cases {
            let hasTail = !item.name.contains("tail unknown")
            let said = FlightChange.between(flight(item.old, hasTail: hasTail), flight(item.new, hasTail: hasTail), isFollowedLive: true).map {
                [$0.alert.rawValue, $0.title, $0.body].map { $0.replacingOccurrences(of: "\u{202f}", with: " ") }
            }
            XCTAssertEqual(said, item.says, item.name)
        }
    }

    func testTheAlertNamesItsFlight() {
        let id = UUID()
        XCTAssertEqual(PushDelegate.flight(in: ["aps": ["thread-id": id.uuidString]]), id)
        XCTAssertNil(PushDelegate.flight(in: ["aps": ["alert": "hi"]]))
        XCTAssertNil(PushDelegate.flight(in: [:]))
    }
}
