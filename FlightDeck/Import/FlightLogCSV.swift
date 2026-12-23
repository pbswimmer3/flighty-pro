import Foundation

/// The logbook as a spreadsheet file: out in full, and in from this app or
/// most others.
///
/// Import matches columns by name, so it reads any file whose headings say
/// what they hold. Rows it can't place (no flight number, an unknown airport)
/// are counted and reported, never guessed at.
enum FlightLogCSV {
    struct Result {
        var flights: [Flight] = []
        /// Rows left out because something essential was missing.
        var unreadable = 0
    }

    enum Problem: LocalizedError {
        case notALog
        var errorDescription: String? {
            "This file needs a first row of headings with at least Date, Flight, From and To."
        }
    }

    // MARK: - Out

    private static let headings = [
        "Date", "Flight", "Airline", "From", "To",
        "Scheduled Departure", "Scheduled Arrival", "Actual Departure", "Actual Arrival",
        "Status", "Departure Terminal", "Departure Gate", "Seat", "Aircraft", "Registration", "Note",
        "Operated By", "Usual Times",
    ]

    static func export(_ flights: [Flight]) -> String {
        let rows = flights.filter { !$0.isSample }
            .sorted { $0.scheduledDeparture < $1.scheduledDeparture }
            .map { flight -> [String] in
                let from = FlightDraft.calendar(at: flight.originIATA).timeZone
                let to = FlightDraft.calendar(at: flight.destinationIATA).timeZone
                let hasTimes = flight.timesAreGuessed != true
                let status = flight.phase == .cancelled ? "Cancelled" : flight.phase == .diverted ? "Diverted" : ""
                return [
                    String(stamp(flight.scheduledDeparture, in: from).prefix(10)),
                    flight.displayNumber, flight.airlineName, flight.originIATA, flight.destinationIATA,
                    hasTimes ? stamp(flight.scheduledDeparture, in: from) : "",
                    hasTimes ? stamp(flight.scheduledArrival, in: to) : "",
                    flight.actualDeparture.map { stamp($0, in: from) } ?? "",
                    flight.actualArrival.map { stamp($0, in: to) } ?? "",
                    status, flight.departureTerminal ?? "", flight.departureGate ?? "", flight.seat ?? "",
                    flight.aircraftModel ?? "", flight.registration ?? "", flight.note ?? "",
                    flight.operatedBy ?? "", hasTimes && flight.hasUsualTimes ? "Yes" : "",
                ]
            }
        return ([headings] + rows).map { $0.map(quoted).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    private static func quoted(_ cell: String) -> String {
        guard cell.contains(where: { ",\"\n\r;".contains($0) }) else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Local time with its offset: readable, and exact when read back.
    private static func stamp(_ date: Date, in zone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = zone
        return formatter.string(from: date)
    }

    // MARK: - In

    private enum Column: CaseIterable {
        case date, flight, airline, from, to, departure, arrival, actualDeparture, actualArrival
        case duration, cancelled, status, terminal, gate, seat, aircraft, registration, note
        case divertedTo, operatedBy, usualTimes

        /// Headings that mean this, letters and digits only, best first.
        var names: [String] {
            switch self {
            case .date: ["date", "flightdate", "departuredate"]
            case .flight: ["flight", "flightnumber", "flightno", "number"]
            case .airline: ["airline", "carrier"]
            case .from: ["from", "origin", "departureairport", "fromairport"]
            case .to: ["to", "destination", "arrivalairport", "toairport"]
            case .departure: ["scheduleddeparture", "gatedeparturescheduled", "takeoffscheduled", "deptime", "departuretime", "departure"]
            case .arrival: ["scheduledarrival", "gatearrivalscheduled", "landingscheduled", "arrtime", "arrivaltime", "arrival"]
            case .actualDeparture: ["actualdeparture", "gatedepartureactual", "takeoffactual"]
            case .actualArrival: ["actualarrival", "gatearrivalactual", "landingactual"]
            case .duration: ["duration", "flighttime"]
            case .cancelled: ["canceled", "cancelled"]
            case .status: ["status"]
            case .terminal: ["departureterminal", "depterminal"]
            case .gate: ["departuregate", "depgate"]
            case .seat: ["seat", "seatnumber"]
            case .aircraft: ["aircraft", "aircrafttypename", "aircrafttype", "plane"]
            case .registration: ["registration", "tailnumber", "tail"]
            case .note: ["note", "notes", "comment"]
            case .divertedTo: ["divertedto"]
            case .operatedBy: ["operatedby"]
            case .usualTimes: ["usualtimes"]
            }
        }
    }

    static func read(_ text: String, now: Date = .now) throws -> Result {
        var rows = cells(in: text)
        guard !rows.isEmpty else { throw Problem.notALog }
        let titles = rows.removeFirst().map { $0.lowercased().filter { $0.isLetter || $0.isNumber } }
        var positions: [Column: Int] = [:]
        for column in Column.allCases {
            positions[column] = column.names.lazy.compactMap { titles.firstIndex(of: $0) }.first
        }
        guard positions[.date] != nil || positions[.departure] != nil,
              positions[.flight] != nil, positions[.from] != nil, positions[.to] != nil
        else { throw Problem.notALog }

        var result = Result()
        for row in rows where row.contains(where: { !$0.isEmpty }) {
            func cell(_ column: Column) -> String {
                guard let index = positions[column], index < row.count else { return "" }
                return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let flight = flight(from: cell, now: now) { result.flights.append(flight) } else { result.unreadable += 1 }
        }
        return result
    }

    private static func flight(from cell: (Column) -> String, now: Date) -> Flight? {
        guard let from = airport(cell(.from)), let to = airport(cell(.to)), from != to,
              let number = designator(flight: cell(.flight), airline: cell(.airline)) else { return nil }
        let origin = FlightDraft.calendar(at: from), destination = FlightDraft.calendar(at: to)
        let day = cell(.date)
        // Leaving and landing on the stroke of midnight is how some logs write
        // "no times".
        let hasClocks = ![cell(.departure), cell(.arrival)].allSatisfy { $0.wholeMatch(of: /0?0:00(:00)?/) != nil }

        var leaves = hasClocks ? date(cell(.departure), day: day, calendar: origin) : nil
        var lands = hasClocks ? date(cell(.arrival), day: day, calendar: destination) : nil
        let length = duration(cell(.duration))
        if lands == nil, let leaves, let length { lands = leaves.addingTimeInterval(length) }
        // An arrival given as a bare clock time is the next time the clock
        // there reads that.
        // The date line can make that two days, or none.
        if let start = leaves, let end = lands, isClock(cell(.arrival)) {
            lands = next(end, after: start, calendar: destination)
        }

        var isGuessed = false
        if leaves == nil || lands == nil {
            // Old logs often hold only a day. That's worth keeping for a flight
            // already taken, marked as a guess. For one still to come it would
            // be a wrong time to leave for the airport. When the log says when
            // it really left and landed, that is where it goes.
            guard let start = leaves ?? date(cell(.actualDeparture), day: day, calendar: origin)
                    ?? date("12:00", day: day, calendar: origin), start < now.addingTimeInterval(-24 * 3600),
                  let flying = length ?? typicalDuration(from: from, to: to) else { return nil }
            var landed = date(cell(.actualArrival), day: day, calendar: destination)
            if let bare = landed, isClock(cell(.actualArrival)) { landed = next(bare, after: start, calendar: destination) }
            leaves = start
            lands = landed.flatMap { $0 > start && $0.timeIntervalSince(start) < 24 * 3600 ? $0 : nil } ?? start.addingTimeInterval(flying)
            isGuessed = true
        }
        guard let leaves, let lands, lands > leaves, lands.timeIntervalSince(leaves) < 24 * 3600 else { return nil }

        let airline = AirlineDirectory.airline(iata: number.airlineCode)
        let operatedBy = AirlineDirectory.airline(iata: cell(.operatedBy))?.iata
        var flight = Flight(
            airlineName: airline?.name ?? number.airlineCode, airlineCode: number.airlineCode, flightNumber: number.number,
            callSign: AirlineDirectory.callsign(airlineCode: operatedBy ?? number.airlineCode, number: number.number),
            originIATA: from, destinationIATA: to, scheduledDeparture: leaves, scheduledArrival: lands)
        flight.source = .importedLog
        flight.timesAreGuessed = isGuessed ? true : nil
        flight.operatedBy = operatedBy
        flight.timesAreUsual = cell(.usualTimes).lowercased() == "yes" ? true : nil
        flight.actualDeparture = actual(cell(.actualDeparture), day: day, scheduled: leaves, calendar: origin)
        flight.actualArrival = actual(cell(.actualArrival), day: day, scheduled: lands, calendar: destination)
        flight.departureTerminal = value(cell(.terminal))
        flight.departureGate = value(cell(.gate))
        flight.seat = value(cell(.seat))
        flight.aircraftModel = value(cell(.aircraft))
        flight.registration = value(cell(.registration))
        flight.note = value(cell(.note))
        let status = cell(.status).lowercased()
        if status.hasPrefix("cancel") || ["true", "yes", "1"].contains(cell(.cancelled).lowercased()) {
            flight.phase = .cancelled
        } else if status.hasPrefix("divert") || !cell(.divertedTo).isEmpty {
            flight.phase = .diverted
        } else if flight.actualArrival != nil {
            flight.phase = .arrived
        }
        return flight
    }

    private static func value(_ text: String) -> String? { text.isEmpty ? nil : text }

    /// "8:05" or "08:05:00": a time with no date.
    private static func isClock(_ text: String) -> Bool { (1...8).contains(text.count) }

    /// "LAX", or a name with codes in brackets: "Los Angeles (LAX/KLAX)".
    private static func airport(_ text: String) -> String? {
        let code = bracketed(text) ?? text.uppercased()
        guard code.count == 3, AirportDatabase.shared.airport(iata: code) != nil else { return nil }
        return code
    }

    private static func bracketed(_ text: String) -> String? {
        guard let range = text.range(of: #"\([A-Z0-9]{2,3}(?=[/)])"#, options: .regularExpression) else { return nil }
        return String(text[range].dropFirst())
    }

    /// The number may carry its airline ("DL482"), or leave it to the airline
    /// column, which holds a code or a name.
    private static func designator(flight: String, airline: String) -> FlightDesignator? {
        var code = bracketed(airline) ?? airline
        if let known = AirlineDirectory.airline(icao: code) { code = known.iata }
        else if code.count > 3, let known = AirlineDirectory.airline(namedAtEndOf: code) { code = known.iata }

        let isBareNumber = !flight.isEmpty && flight.allSatisfy(\.isNumber)
        guard var found = isBareNumber ? FlightDesignator("\(code)\(flight)") : FlightDesignator(flight) else { return nil }
        if found.airlineCode.count == 3 {
            guard let known = AirlineDirectory.airline(icao: found.airlineCode) else { return nil }
            found.airlineCode = known.iata
        }
        return found
    }

    // MARK: - Dates

    /// A full timestamp with an offset, a local date and time, or a clock time
    /// that needs `day`. Dates must be year first: "03/04/2026" means two
    /// different days depending on who wrote it.
    private static func date(_ text: String, day: String, calendar: Calendar) -> Date? {
        guard !text.isEmpty else { return nil }
        if let exact = ISO8601DateFormatter().date(from: text) { return exact }
        if let match = text.firstMatch(of: /^(\d{4})-(\d{2})-(\d{2})[T ](\d{1,2}):(\d{2})/) {
            return make(match.1, match.2, match.3, match.4, match.5, calendar)
        }
        guard let clock = text.firstMatch(of: /^(\d{1,2}):(\d{2})(?::\d{2})?$/),
              let on = day.firstMatch(of: /^(\d{4})-(\d{2})-(\d{2})/) else { return nil }
        return make(on.1, on.2, on.3, clock.1, clock.2, calendar)
    }

    /// The first moment after `start` with the same clock time as `date`.
    private static func next(_ date: Date, after start: Date, calendar: Calendar) -> Date? {
        var clock = calendar.dateComponents([.hour, .minute], from: date)
        clock.second = 0
        return calendar.nextDate(after: start, matching: clock, matchingPolicy: .nextTime)
    }

    /// A bare clock time for what really happened is the one nearest the
    /// schedule: a 23:50 departure that left at 00:05 left the next day.
    private static func actual(_ text: String, day: String, scheduled: Date, calendar: Calendar) -> Date? {
        guard let found = date(text, day: day, calendar: calendar) else { return nil }
        return isClock(text) ? next(found, after: scheduled.addingTimeInterval(-12 * 3600), calendar: calendar) : found
    }

    private static func make(_ year: Substring, _ month: Substring, _ day: Substring, _ hour: Substring, _ minute: Substring,
                             _ calendar: Calendar) -> Date? {
        let parts = DateComponents(year: Int(year), month: Int(month), day: Int(day), hour: Int(hour), minute: Int(minute))
        // `date(from:)` turns the 31st of February into March.
        guard let date = calendar.date(from: parts), calendar.component(.day, from: date) == parts.day else { return nil }
        return date
    }

    private static func duration(_ text: String) -> TimeInterval? {
        guard let match = text.firstMatch(of: /^(\d{1,2}):(\d{2})/), let hours = Double(match.1), let minutes = Double(match.2),
              hours * 60 + minutes > 0 else { return nil }
        return (hours * 60 + minutes) * 60
    }

    /// Half an hour on the ground and in the climb, then 500 mph.
    static func typicalDuration(from: String, to: String) -> TimeInterval? {
        guard let a = AirportDatabase.shared.airport(iata: from), let b = AirportDatabase.shared.airport(iata: to) else { return nil }
        let miles = GreatCircle.distanceMiles(from: a.coordinate, to: b.coordinate)
        return ((0.5 + miles / 500) * 3600 / 300).rounded() * 300
    }

    // MARK: - Cells

    /// Splits quoted CSV. The separator is whichever of comma, semicolon and
    /// tab the first line uses most; spreadsheets in much of Europe write
    /// semicolons.
    static func cells(in text: String) -> [[String]] {
        let text = text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let first = text.prefix { $0 != "\n" }
        let separator = [",", ";", "\t"].map(Character.init).max { a, b in
            first.filter { $0 == a }.count < first.filter { $0 == b }.count
        } ?? ","

        var rows: [[String]] = [], row: [String] = [], cell = "", isQuoted = false
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if isQuoted {
                if character != "\"" { cell.append(character) }
                else if next < text.endIndex, text[next] == "\"" { cell.append("\""); index = next }
                else { isQuoted = false }
            } else if character == "\"" { isQuoted = true }
            else if character == separator { row.append(cell); cell = "" }
            else if character == "\n" { rows.append(row + [cell]); row = []; cell = "" }
            else { cell.append(character) }
            index = text.index(after: index)
        }
        if !cell.isEmpty || !row.isEmpty { rows.append(row + [cell]) }
        return rows
    }
}
