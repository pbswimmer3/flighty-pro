import Foundation

/// Lifecycle phase of a tracked flight.
enum FlightPhase: String, Codable, CaseIterable {
    case scheduled
    case boarding
    case enRoute
    case landed
    case arrived      // landed + at gate
    case cancelled
    case diverted

    var label: String {
        switch self {
        case .scheduled: return "Scheduled"
        case .boarding: return "Boarding"
        case .enRoute: return "En Route"
        case .landed: return "Landed"
        case .arrived: return "Arrived"
        case .cancelled: return "Cancelled"
        case .diverted: return "Diverted"
        }
    }

    var isAirborne: Bool { self == .enRoute }
    var isComplete: Bool { self == .landed || self == .arrived }
}

/// The flight the aircraft is on before this one. If it runs late, so does
/// this one.
struct InboundFlight: Codable, Hashable {
    var flightNumber: String        // e.g. "DL 1187"
    var originIATA: String          // where the aircraft is coming from
    var scheduledArrival: Date      // when it should arrive at *our* origin
    var estimatedArrival: Date?
    var isDelayed: Bool { delayMinutes > 10 }
    var delayMinutes: Int {
        guard let est = estimatedArrival else { return 0 }
        return Int(est.timeIntervalSince(scheduledArrival) / 60)
    }
}

/// Where to go at both airports.
struct GroundDetails: Codable, Hashable {
    var departureTerminal: String?
    var departureGate: String?
    var arrivalTerminal: String?
    var arrivalGate: String?
    var baggageClaim: String?

    init() {}

    init(of flight: Flight) {
        departureTerminal = flight.departureTerminal
        departureGate = flight.departureGate
        arrivalTerminal = flight.arrivalTerminal
        arrivalGate = flight.arrivalGate
        baggageClaim = flight.baggageClaim
    }

    /// "T5", "Terminal 5" and "5" are one place, whoever says it.
    static func plain(_ terminal: String) -> String {
        terminal.replacingOccurrences(of: "^(terminal\\s+|t(?=\\d))", with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// Whether both are known, and not the same.
    static func isAnother(_ terminal: String?, than known: String?) -> Bool {
        guard let terminal, let known else { return false }
        return plain(terminal) != plain(known)
    }
}

/// How a flight got into the list. Decides what the app may say about it: a
/// sample is never counted, and times typed in or read off a pass are only ever
/// as good as the ticket they came from.
enum FlightSource: String, Codable {
    case sample
    case manual
    case boardingPass
    case calendar
    case pastedText
    case importedLog
    /// Times from the bundled US timetable, adjusted by the user if needed.
    case timetable
    /// A live schedule service answered for this exact date.
    case liveLookup
}

/// A tracked flight. All times are absolute `Date`s (UTC under the hood);
/// views format them in the airport's local timezone.
struct Flight: Identifiable, Codable, Hashable {
    var id: UUID = UUID()

    // Identity
    var airlineName: String         // "Delta Air Lines"
    var airlineCode: String         // "DL"
    var flightNumber: String        // "482"
    var callSign: String?           // "DAL482" — used for ADS-B position lookup

    // Route (IATA codes; resolved against AirportDatabase)
    var originIATA: String
    var destinationIATA: String

    // Times
    var scheduledDeparture: Date
    var estimatedDeparture: Date?
    var actualDeparture: Date?
    var scheduledArrival: Date
    var estimatedArrival: Date?
    var actualArrival: Date?

    // Ground details
    var departureTerminal: String?
    var departureGate: String?
    var arrivalTerminal: String?
    var arrivalGate: String?
    var baggageClaim: String?

    // Aircraft
    var aircraftModel: String?      // "Airbus A321neo"
    var registration: String?       // "N301DN"

    /// Where the user sat. Optional and user-entered — no provider supplies it,
    /// but the Passport's "top seat" stat is worth the one text field.
    var seat: String?

    var phase: FlightPhase = .scheduled
    var inbound: InboundFlight?

    /// Set when fetched from a live provider so we know refresh is possible.
    var isLiveData: Bool = false
    var lastUpdated: Date = .now

    /// Non-nil when these times weren't looked up for this date at all: they
    /// were carried over from the same flight number on a nearer day (this is
    /// that day's departure), because the live feed doesn't reach this far
    /// out. See `ScheduleProjection`. Any successful refresh replaces the whole
    /// flight with a fresh one from the provider, which clears it.
    var projectedFrom: Date?

    // Everything below was added after the first release. Each must stay
    // optional: `flights.json` files written before them have no such key.

    /// `nil` on flights saved before this existed.
    var source: FlightSource?

    /// The airline whose aircraft it is, when that isn't the one on the ticket:
    /// "DL 4012" flown by SkyWest. ADS-B knows the flight by this name.
    var operatedBy: String?

    /// An imported log gave the day but no times. These are filled in so the
    /// flight can be placed, and must never be shown as if they were recorded.
    var timesAreGuessed: Bool?

    /// The times came from the bundled timetable because whatever brought the
    /// flight in, a boarding pass say, had none. They are not the ticket's.
    var timesAreUsual: Bool?

    /// Free text the user keeps with the flight.
    var note: String?

    /// What a live service last said about terminals, gates and the belt. What
    /// is still the same came from there, and the service can take it back.
    /// Anything else was typed in or read off a ticket.
    var heard: GroundDetails?

    /// When the live service was told what it last said here. Of two answers, or
    /// an answer and an alert, the later one counts, whichever arrives last.
    var told: Date?

    /// The terminal `departureGate` was typed for, while nobody names one any
    /// more. When a terminal is named again, it may be another.
    var gateTerminal: String?

    // MARK: - Derived

    /// The times are the ones this flight usually keeps, not ones anyone gave
    /// for this day.
    var hasUsualTimes: Bool { source == .timetable || timesAreUsual == true }

    /// Invented flights. The registration check covers sample trips saved
    /// before flights recorded their source.
    var isSample: Bool {
        if let source { return source == .sample }
        guard !isLiveData, let registration else { return false }
        return Self.legacySampleTails.contains(registration)
            // Demo Mode used to invent a flight for any number searched, with a
            // tail like "N512DM".
            || registration.range(of: "^N\\d{3}DM$", options: .regularExpression) != nil
    }

    private static let legacySampleTails: Set<String> = ["N512DA", "N407DX", "N37522", "N632QX"]

    /// Whether anything ever told us how this flight actually ran. A flight
    /// typed in by hand and never seen on ADS-B has scheduled times only, and
    /// "arrived exactly on schedule" would be a guess dressed up as a record.
    ///
    /// Nor does an estimate made while it sat at the gate count, or a real
    /// landing in a log that never said when it was due.
    var hasObservedArrival: Bool {
        if phase == .cancelled || phase == .diverted { return true }
        guard timesAreGuessed != true else { return false }
        return actualArrival != nil || (estimatedArrival != nil && departureIsKnown) || isLiveData
    }

    /// Whether today's weather and airport delays say anything about this
    /// flight. They mean nothing for next month's, or for one that is over.
    func isShapedByConditions(at now: Date = .now) -> Bool {
        now >= bestDeparture.addingTimeInterval(-12 * 3600) && now < bestArrival
    }

    /// Whether anything beyond the timetable is known about this flight. Until
    /// then, "on time" and "en route" would only be the clock talking.
    var hasLiveInformation: Bool {
        isLiveData || isSample || phase == .cancelled || phase == .diverted
            || estimatedDeparture != nil || actualDeparture != nil
            || estimatedArrival != nil || actualArrival != nil
    }

    /// Whether this came from the live service, which also keeps it up to date.
    func isHeard(_ detail: KeyPath<Flight, String?>, _ place: KeyPath<GroundDetails, String?>) -> Bool {
        self[keyPath: detail] != nil && self[keyPath: detail] == whatWasHeard[keyPath: place]
    }

    /// Before versions noted who said what, a live answer replaced everything.
    var whatWasHeard: GroundDetails { heard ?? (isLiveData ? GroundDetails(of: self) : GroundDetails()) }

    var displayNumber: String { "\(airlineCode) \(flightNumber)" }

    var isScheduleProjected: Bool { projectedFrom != nil }

    /// Best-known departure/arrival (actual > estimated > scheduled).
    var bestDeparture: Date { actualDeparture ?? estimatedDeparture ?? scheduledDeparture }
    var bestArrival: Date { actualArrival ?? estimatedArrival ?? scheduledArrival }

    /// Against a guessed schedule there is no such thing as late.
    var departureDelayMinutes: Int {
        guard timesAreGuessed != true else { return 0 }
        return Int(bestDeparture.timeIntervalSince(scheduledDeparture) / 60)
    }
    var arrivalDelayMinutes: Int {
        guard timesAreGuessed != true else { return 0 }
        return Int(bestArrival.timeIntervalSince(scheduledArrival) / 60)
    }

    var isDelayed: Bool {
        phase != .cancelled && (departureDelayMinutes > 10 || arrivalDelayMinutes > 10)
    }

    var duration: TimeInterval { bestArrival.timeIntervalSince(bestDeparture) }

    /// 0…1 progress along the flight based on the current clock.
    var progress: Double { progress(at: .now) }

    /// Progress at an arbitrary instant — lets a display-linked clock advance
    /// the plane smoothly instead of only on refresh.
    func progress(at date: Date) -> Double {
        if phase.isComplete { return 1 }
        if phase == .cancelled { return 0 }
        let start = bestDeparture, end = bestArrival
        guard end > start else { return 0 }
        let p = date.timeIntervalSince(start) / end.timeIntervalSince(start)
        return min(max(p, 0), 1)
    }

    /// Phase inferred from the clock — lets demo flights stay "live" and
    /// gives sensible fallbacks when a provider omits status.
    ///
    /// Collapsed out of `stage(at:)` rather than computed separately, so the
    /// coarse phase and the fine-grained stage on screen can never disagree
    /// about whether the flight has left. See `FlightStage`.
    var effectivePhase: FlightPhase { stage().phase }

    /// True while the flight is worth auto-refreshing / showing live.
    var isActive: Bool {
        let now = Date.now
        return now > scheduledDeparture.addingTimeInterval(-6 * 3600)
            && now < bestArrival.addingTimeInterval(2 * 3600)
            && phase != .cancelled
    }

    /// Sort key: active first, then by departure.
    var sortDate: Date { scheduledDeparture }

    // MARK: - Archival

    /// A flight stays in the live list for half an hour after it lands — long
    /// enough to still be the thing on screen at baggage claim, short enough
    /// that the next trip is what greets you when you reopen the app.
    static let archiveDelay: TimeInterval = 30 * 60

    /// The instant this flight moves itself into Past Flights.
    var archivesAt: Date {
        // A cancelled flight never lands, so hang it off the schedule instead.
        phase == .cancelled
            ? scheduledArrival.addingTimeInterval(Self.archiveDelay)
            : bestArrival.addingTimeInterval(Self.archiveDelay)
    }

    func isArchived(at date: Date = .now) -> Bool { date >= archivesAt }

    /// Counted by the Passport: a flight that actually happened. Cancellations
    /// are tracked separately — they're a delay statistic, not a trip.
    func hasFlown(at date: Date = .now) -> Bool {
        guard phase != .cancelled else { return false }
        if phase == .diverted { return date >= bestArrival }
        return date >= bestArrival
    }

    // MARK: - Passport inputs

    var originAirport: Airport? { AirportDatabase.shared.airport(iata: originIATA) }
    var destinationAirport: Airport? { AirportDatabase.shared.airport(iata: destinationIATA) }

    /// Great-circle route length. `nil` when either endpoint is missing from the
    /// bundled airport database — the Passport reports that gap rather than
    /// quietly undercounting the user's mileage.
    var routeDistanceMiles: Double? {
        guard let origin = originAirport, let destination = destinationAirport else { return nil }
        return GreatCircle.distanceMiles(from: origin.coordinate, to: destination.coordinate)
    }

    /// Aircraft type with the blanks trimmed off, or `nil` if we never learned it.
    var aircraftType: String? {
        guard let trimmed = aircraftModel?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    var tailNumber: String? {
        guard let trimmed = registration?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed.uppercased()
    }

    /// US DOT counts an arrival as delayed at 15 minutes, not 10 — the Passport
    /// and the arrival forecast both use that definition so the numbers here
    /// mean the same thing as published on-time statistics.
    static let delayThresholdMinutes = 15

    var isDelayedByDOT: Bool {
        phase != .cancelled && arrivalDelayMinutes >= Self.delayThresholdMinutes
    }

    /// Calendar in the departure airport's timezone — a red-eye out of SFO
    /// belongs to the day it left California on, not the day it was in UTC.
    var originCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = originAirport?.timeZone ?? .current
        return calendar
    }

    var departureYear: Int { originCalendar.component(.year, from: scheduledDeparture) }
    var departureWeekday: Int { originCalendar.component(.weekday, from: scheduledDeparture) }
    var departureHourLocal: Int { originCalendar.component(.hour, from: scheduledDeparture) }

    var isInternational: Bool {
        guard let origin = originAirport, let destination = destinationAirport else { return false }
        return origin.country != destination.country
    }

    /// Six hours in the air is the usual long-haul cutoff.
    var isLongHaul: Bool { duration >= 6 * 3600 }

    /// Departs late evening or overnight and is long enough to sleep on.
    var isRedEye: Bool {
        let hour = departureHourLocal
        return (hour >= 21 || hour < 5) && duration >= 3 * 3600
    }
}
