import Foundation

// The app's flights and texts are compiled into this extension as they are, so
// that both say the same. Two things they ask for are too big to come along:
// iOS ends an extension that uses more than about 24 MB. These answer in their
// place.

/// Knows the airports that were kept with the flight, and no others.
final class AirportDatabase: @unchecked Sendable {
    static let shared = AirportDatabase()

    private var known: [String: Airport] = [:]
    private let lock = NSLock()

    func know(_ airports: [Airport]) {
        lock.withLock { for airport in airports { known[airport.iata] = airport } }
    }

    func airport(iata: String) -> Airport? {
        let code = iata.trimmingCharacters(in: .whitespaces).uppercased()
        return lock.withLock { known[code] }
    }
}

/// Knows no names. One that is missing from an answer stays as the app had it.
enum AirlineDirectory {
    static func name(for code: String) -> String { code }
}
