import Foundation

/// One flight as a schedule service describes it: a subset of the AeroDataBox
/// schema, all of it optional. The app's own live service answers in the same
/// words, and its alerts bring one of these along.
///
/// Also compiled into the alert extension, so that an alert and a refresh can't
/// read the same answer differently.
struct ScheduleAnswer: Codable, Equatable {
    struct Movement: Codable, Equatable {
        var airport: Airport?
        var scheduledTime: Time?
        var revisedTime: Time?
        var runwayTime: Time?
        var terminal: String?
        var gate: String?
        var baggageBelt: String?
    }

    struct Airport: Codable, Equatable { var iata: String?; var icao: String?; var name: String? }
    struct Time: Codable, Equatable { var utc: String?; var local: String? }
    struct Aircraft: Codable, Equatable { var model: String?; var reg: String? }
    struct Airline: Codable, Equatable { var name: String?; var iata: String? }

    var number: String?
    var callSign: String?
    var status: String?
    var departure: Movement?
    var arrival: Movement?
    var aircraft: Aircraft?
    var airline: Airline?
    // Only in answers from the app's own service (`LiveClient`).
    /// `false` on a schedule given to someone who isn't following it.
    var live: Bool?
    var operatedBy: String?
    var credit: String?
    /// When the service was told this: "2027-01-12T10:00:01.000Z". Of two
    /// answers, the one with the later time counts.
    var updated: String?

    var told: Date? {
        updated.flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) }
    }

    // MARK: - Conversion

    func asFlight(at now: Date = .now) -> Flight? {
        guard
            let originIATA = departure?.airport?.iata,
            let destIATA = arrival?.airport?.iata,
            let schedDep = Self.date(departure?.scheduledTime),
            let schedArr = Self.date(arrival?.scheduledTime)
        else { return nil }

        let designator = FlightDesignator(number ?? "")
        let code = designator?.airlineCode ?? "??", num = designator?.number ?? number ?? ""

        var f = Flight(
            airlineName: airline?.name ?? AirlineDirectory.name(for: code),
            airlineCode: airline?.iata ?? code,
            flightNumber: num,
            callSign: callSign?.replacingOccurrences(of: " ", with: ""),
            originIATA: originIATA,
            destinationIATA: destIATA,
            scheduledDeparture: schedDep,
            scheduledArrival: schedArr,
            departureTerminal: Self.said(departure?.terminal),
            departureGate: Self.said(departure?.gate),
            arrivalTerminal: Self.said(arrival?.terminal),
            arrivalGate: Self.said(arrival?.gate),
            baggageClaim: Self.said(arrival?.baggageBelt),
            aircraftModel: Self.said(aircraft?.model),
            registration: Self.said(aircraft?.reg))

        f.estimatedDeparture = Self.date(departure?.revisedTime)
        f.estimatedArrival = Self.date(arrival?.revisedTime)
        if let runway = Self.date(departure?.runwayTime) { f.actualDeparture = runway }
        if let runway = Self.date(arrival?.runwayTime) { f.actualArrival = runway }
        f.phase = Self.phase(from: status)
        f.operatedBy = Self.said(operatedBy)
        f.isLiveData = live ?? true
        f.source = .liveLookup
        f.told = told
        f.lastUpdated = now
        return f
    }

    /// An empty text says as little as none.
    private static func said(_ text: String?) -> String? {
        text.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    static func phase(from status: String?) -> FlightPhase {
        switch (status ?? "").lowercased() {
        case "boarding", "gateclosed": return .boarding
        case "departed", "enroute", "en route", "approaching": return .enRoute
        case "arrived": return .arrived
        case "canceled", "cancelled", "canceleduncertain": return .cancelled
        case "diverted": return .diverted
        default: return .scheduled
        }
    }

    /// AeroDataBox UTC times look like "2026-07-06 14:20Z";
    /// local times like "2026-07-06 08:20-06:00". Prefer UTC.
    static func date(_ t: Time?) -> Date? {
        guard let t else { return nil }
        if let utc = t.utc {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd HH:mm'Z'"
            df.timeZone = TimeZone(identifier: "UTC")
            if let d = df.date(from: utc) { return d }
        }
        if let local = t.local {
            let iso = local.replacingOccurrences(of: " ", with: "T")
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime]
            if let d = f.date(from: iso) { return d }
        }
        return nil
    }
}
