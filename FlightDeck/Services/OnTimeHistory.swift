import Foundation
import SQLite3

/// A year of US DOT on-time records, bundled with the app.
///
/// Answers "where does this flight number usually go, and when?" and "how often
/// is it late?" with no server. US domestic flights only, and every time is
/// what was usual, never what is scheduled for a particular date. Built from
/// Bureau of Transportation Statistics data by `scripts/build_ontime.py`.
final class OnTimeHistory: @unchecked Sendable {

    struct Month: Hashable {
        var year: Int
        /// 1 is January.
        var month: Int
    }

    /// One leg of a flight number as it has recently been flown.
    struct UsualFlight: Identifiable, Hashable {
        /// The airline printed on the ticket.
        var airlineCode: String
        var number: String
        /// The airline flying it, when that is a partner; nil when it is
        /// `airlineCode` itself.
        var operatedBy: String?
        var origin: String
        var destination: String
        /// Local time at the origin, minutes after midnight.
        var departureMinutes: Int
        /// Local time at the destination, minutes after midnight.
        var arrivalMinutes: Int
        /// `Calendar` weekday numbers, 1 = Sunday.
        var weekdays: Set<Int>
        var lastSeen: Month
        var record: DelayProfile

        var id: String { "\(airlineCode)\(number) \(origin)-\(destination)" }
    }

    /// The narrowest kind of history that had enough flights to count.
    enum Basis: Equatable {
        case flight(count: Int)
        case route(count: Int)
        case airport(count: Int)
        case national
    }

    /// How many flights' worth of the broader level each narrower one is mixed
    /// with. Scored by predicting one month from the other eleven (Oct, Jul,
    /// Jan and Apr 2026; `--evaluate` in the build script repeats part of it).
    /// Brier score of "15+ late" against the plain national rate, mean of the
    /// four months: airport hour 3.7% better, + route 3.4%, + flight number
    /// 5.8%. In Oct alone: national 0.15926, airport hour 0.15391, + route
    /// 0.15464, + flight 0.15403. So route history adds nothing by itself,
    /// which is why it is held back hard (it loses the time of day), and the
    /// flight number adds a little, in some months none.
    static let airportStrength = 20.0
    static let routeStrength = 320.0
    static let flightStrength = 20.0

    /// Fewer past flights than this is not worth naming as the basis. A route
    /// needs more, because at its strength a handful barely move the answer.
    static let minimumEvidence = 8
    static let minimumRouteEvidence = 90

    /// The bundled records. If they did not ship or will not open, every
    /// lookup comes back empty, so callers need no special case.
    static let shared: OnTimeHistory = Bundle.main.url(forResource: "ontime", withExtension: "sqlite")
        .flatMap { OnTimeHistory(url: $0) } ?? OnTimeHistory()

    private let database: OpaquePointer?
    private var newestMonth: Month?
    /// One connection serves every thread, one query at a time.
    private let lock = NSLock()

    /// No records at all.
    private init() {
        database = nil
    }

    /// Nil if the file is missing or is not this database. Damage found later
    /// shows up as empty results.
    init?(url: URL) {
        var handle: OpaquePointer?
        // Immutable: the file is inside the signed app, so SQLite need not lock
        // it or look for a journal.
        let status = sqlite3_open_v2(url.absoluteURL.absoluteString + "?immutable=1", &handle,
                                     SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil)
        guard status == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            return nil
        }
        database = handle
        // Opening reads nothing, so ask for something from every table.
        let tables = "SELECT (SELECT count(*) FROM meta), (SELECT 1 FROM flight LIMIT 1), "
            + "(SELECT 1 FROM route LIMIT 1), (SELECT 1 FROM slot LIMIT 1), "
            + "(SELECT 1 FROM month LIMIT 1), (SELECT 1 FROM national LIMIT 1)"
        guard rows(tables, read: { _ in true }).first == true else { return nil }
        newestMonth = rows("SELECT max(last_seen) FROM flight") { statement -> Month? in
            let seen = Self.integer(statement, 0)
            return Month(year: seen / 12, month: seen % 12 + 1)
        }.first
    }

    deinit {
        sqlite3_close(database)
    }

    // MARK: - Lookups

    /// Every leg this number usually flies, in the order it flies them.
    func flights(airline: String, number: String) -> [UsualFlight] {
        guard let number = Int(number.trimmingCharacters(in: .whitespaces)) else { return [] }
        let legs = usualFlights("WHERE airline = ? AND number = ? ORDER BY departure, origin, destination",
                                [.text(airline.uppercased()), .integer(number)])
        // A leg it flew in summer is not a choice of leg for tomorrow, unless
        // that is all there is to go on.
        let current = legs.filter(isCurrent)
        return Self.inOrderFlown(current.isEmpty ? legs : current)
    }

    /// Everything still flown on a route, earliest departure first. Flights
    /// last seen before the newest month on record have stopped or changed
    /// number, so they are left out.
    func flights(from origin: String, to destination: String) -> [UsualFlight] {
        usualFlights("WHERE origin = ? AND destination = ? ORDER BY departure, airline, number",
                     [.text(origin.uppercased()), .text(destination.uppercased())]).filter(isCurrent)
    }

    private func isCurrent(_ flight: UsualFlight) -> Bool {
        newestMonth.map { flight.lastSeen == $0 } ?? true
    }

    /// Airports with a usual flight from here, by code.
    func destinations(from origin: String) -> [String] {
        rows("SELECT DISTINCT destination FROM flight WHERE origin = ? ORDER BY destination",
             [.text(origin.uppercased())]) { Self.text($0, 0) }
    }

    /// The months the records cover, such as "Nov 2025 to Oct 2026". Empty if
    /// that can't be read.
    var coverage: String {
        let meta = Dictionary(rows("SELECT key, value FROM meta") { statement -> (String, String)? in
            guard let key = Self.text(statement, 0), let value = Self.text(statement, 1) else { return nil }
            return (key, value)
        }, uniquingKeysWith: { first, _ in first })

        func words(_ key: String) -> String? {
            let parts = (meta[key] ?? "").split(separator: "-").compactMap { Int($0) }
            let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            guard parts.count == 2, (1...12).contains(parts[1]) else { return nil }
            return "\(names[parts[1] - 1]) \(parts[0])"
        }
        guard let first = words("first_month"), let last = words("last_month") else { return "" }
        return "\(first) to \(last)"
    }

    /// "Alaska, American, … and United": the airlines in the newest month. The
    /// smallest ones don't report, so a flight of theirs is never found.
    static let airlineNames: String = shared
        .rows("SELECT DISTINCT airline FROM flight WHERE last_seen = (SELECT max(last_seen) FROM flight)") { text($0, 0) }
        .map { code in
            let name = AirlineDirectory.airline(iata: code)?.name ?? code
            return name.replacingOccurrences(of: " (Air Lines|Airlines|Airways|Air)$", with: "", options: .regularExpression)
        }
        .sorted().formatted(.list(type: .and))

    // MARK: - Odds

    /// The best estimate of how a flight will go. Each level of history is
    /// mixed with the broader one below it: national, then the departure
    /// airport at that hour, then the route, then this flight number. `month`
    /// (1–12) only changes the national starting point, so it matters little
    /// once there is local history. Nil when neither airport is in the data,
    /// which includes everything outside the US.
    func profile(airline: String?, number: String?, from origin: String, to destination: String,
                 departureHour: Int?, month: Int?) -> (profile: DelayProfile, basis: Basis)? {
        let origin = origin.uppercased(), destination = destination.uppercased()
        let airline = airline?.uppercased()
        guard isKnown(origin) || isKnown(destination) else { return nil }

        let seasonal = month.flatMap { record("SELECT outcomes FROM month WHERE month = ?", [.integer($0)]) }
        guard var estimate = seasonal ?? record("SELECT outcomes FROM national") else { return nil }
        var basis = Basis.national

        func narrow(to evidence: DelayProfile?, strength: Double, atLeast: Int = OnTimeHistory.minimumEvidence,
                    as name: (Int) -> Basis) {
            guard let evidence, evidence.total > 0 else { return }
            estimate = evidence.blended(with: estimate, strength: strength)
            let count = Int(evidence.total)
            if count >= atLeast { basis = name(count) }
        }

        let anyHour = "SELECT outcomes FROM slot WHERE origin = ?"
        var atAirport: DelayProfile?
        if let departureHour {
            atAirport = record(anyHour + " AND hour = ?", [.text(origin), .integer((departureHour % 24 + 24) % 24)])
        }
        narrow(to: atAirport ?? record(anyHour, [.text(origin)]),
               strength: Self.airportStrength, as: Basis.airport)

        // An airline new to a route still learns from the others flying it.
        let everyone = "SELECT outcomes FROM route WHERE origin = ? AND destination = ?"
        let ends: [Value] = [.text(origin), .text(destination)]
        let own = airline.flatMap { record(everyone + " AND airline = ?", ends + [.text($0)]) }
        narrow(to: own ?? record(everyone, ends), strength: Self.routeStrength,
               atLeast: Self.minimumRouteEvidence, as: Basis.route)

        if let airline, let number = number.flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }) {
            let leg = record("SELECT outcomes FROM flight WHERE airline = ? AND number = ? "
                             + "AND origin = ? AND destination = ?",
                             [.text(airline), .integer(number)] + ends)
            narrow(to: leg, strength: Self.flightStrength, as: Basis.flight)
        }
        return (estimate, basis)
    }

    private func isKnown(_ airport: String) -> Bool {
        !rows("SELECT 1 FROM slot WHERE origin = ? LIMIT 1", [.text(airport)]) { _ in true }.isEmpty
    }

    /// The matching histograms added together; nil if there are none.
    private func record(_ sql: String, _ values: [Value] = []) -> DelayProfile? {
        let found = rows(sql, values) { Self.outcomes($0, 0) }
        guard let first = found.first else { return nil }
        return found.dropFirst().reduce(first, +)
    }

    private func usualFlights(_ filter: String, _ values: [Value]) -> [UsualFlight] {
        let sql = "SELECT airline, number, origin, destination, operator, departure, arrival, "
            + "weekdays, last_seen, outcomes FROM flight " + filter
        return rows(sql, values) { statement in
            guard let airline = Self.text(statement, 0), let origin = Self.text(statement, 2),
                  let destination = Self.text(statement, 3), let record = Self.outcomes(statement, 9)
            else { return nil }
            let mask = Self.integer(statement, 7)
            let seen = Self.integer(statement, 8)
            return UsualFlight(airlineCode: airline,
                               number: String(Self.integer(statement, 1)),
                               operatedBy: Self.text(statement, 4),
                               origin: origin,
                               destination: destination,
                               departureMinutes: Self.integer(statement, 5),
                               arrivalMinutes: Self.integer(statement, 6),
                               weekdays: Set((1...7).filter { mask & (1 << ($0 - 1)) != 0 }),
                               lastSeen: Month(year: seen / 12, month: seen % 12 + 1),
                               record: record)
        }
    }

    /// Clock order is wrong once a later leg is past midnight or in an earlier
    /// time zone, so follow the airports: start where no other leg lands.
    private static func inOrderFlown(_ legs: [UsualFlight]) -> [UsualFlight] {
        var waiting = legs  // already by departure time
        var ordered: [UsualFlight] = []
        while !waiting.isEmpty {
            let landings = Set(waiting.map(\.destination))
            var next: Int? = waiting.firstIndex { !landings.contains($0.origin) } ?? 0
            while let index = next {
                let leg = waiting.remove(at: index)
                ordered.append(leg)
                next = waiting.firstIndex { $0.origin == leg.destination }
            }
        }
        return ordered
    }

    // MARK: - SQLite

    private enum Value {
        case text(String)
        case integer(Int)
    }

    /// Runs one query. Any error gives no rows at all, so a damaged file never
    /// yields a partial answer.
    private func rows<Row>(_ sql: String, _ values: [Value] = [], read: (OpaquePointer) -> Row?) -> [Row] {
        guard let database else { return [] }
        lock.lock()
        defer { lock.unlock() }

        var prepared: OpaquePointer?
        defer { sqlite3_finalize(prepared) }
        guard sqlite3_prepare_v2(database, sql, -1, &prepared, nil) == SQLITE_OK, let statement = prepared
        else { return [] }

        // Tells SQLite to copy the string before Swift releases it.
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in values.enumerated() {
            let position = Int32(offset + 1)
            let status: Int32
            switch value {
            case .text(let text): status = sqlite3_bind_text(statement, position, text, -1, transient)
            case .integer(let number): status = sqlite3_bind_int64(statement, position, Int64(number))
            }
            guard status == SQLITE_OK else { return [] }
        }

        var result: [Row] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                if let row = read(statement) { result.append(row) }
            case SQLITE_DONE:
                return result
            default:
                return []
            }
        }
    }

    private static func text(_ statement: OpaquePointer, _ column: Int32) -> String? {
        sqlite3_column_text(statement, column).map { String(cString: $0) }
    }

    private static func integer(_ statement: OpaquePointer, _ column: Int32) -> Int {
        Int(sqlite3_column_int64(statement, column))
    }

    /// Twelve varints: the ten delay bins, then cancelled, then diverted. Nil
    /// for anything else.
    private static func outcomes(_ statement: OpaquePointer, _ column: Int32) -> DelayProfile? {
        guard let start = sqlite3_column_blob(statement, column) else { return nil }
        let length = Int(sqlite3_column_bytes(statement, column))
        var counts: [Double] = []
        var value: UInt64 = 0
        var shift: UInt64 = 0
        for byte in UnsafeRawBufferPointer(start: start, count: length) {
            guard shift < 35 else { return nil }
            value |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 {
                counts.append(Double(value))
                value = 0
                shift = 0
            } else {
                shift += 7
            }
        }
        let bins = DelayProfile.binCount
        guard shift == 0, counts.count == bins + 2 else { return nil }
        return DelayProfile(bins: Array(counts.prefix(bins)), cancelled: counts[bins], diverted: counts[bins + 1])
    }
}
