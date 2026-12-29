import Foundation

/// One flight at one moment, reduced to what fits in a glance: what it is
/// doing, the one time that matters next, and how far to trust it.
///
/// Every widget and the Live Activity take their words from here, so they can't
/// disagree. The rule behind all of it: nothing outside the app can learn news.
/// The clock may move a countdown, but it may not decide that a flight took off
/// or landed. Until something reports that, the wording is "due", not "lands".
struct FlightFace {
    enum Moment: Equatable {
        case ahead          // more than three hours to go
        case soon
        case boarding       // boarding should have started
        case underway       // past the departure time
        case down           // past the arrival time, or known to have landed
        case cancelled
        case diverted
    }

    /// The one airport and time to look at.
    struct Next: Equatable {
        var label: String
        var airport: String
        var date: Date
        var zone: String
    }

    let flight: FlightSnapshot
    let now: Date
    let moment: Moment

    init(flight: FlightSnapshot, now: Date) {
        self.flight = flight
        self.now = now
        moment = flight.moment(at: now)
    }

    // MARK: - What is known

    /// Whether something reported this moment, as opposed to the clock reaching
    /// it. Samples run on the clock by design.
    var isConfirmed: Bool {
        switch moment {
        case .underway: return flight.isSample || flight.phase == .inAir
        case .down: return flight.isSample || flight.phase == .landed
        default: return true
        }
    }

    /// Live times that nothing has checked for a while.
    var timesAreOld: Bool {
        guard !flight.isSample, flight.timesFrom == .live || flight.timesFrom == nil else { return false }
        switch moment {
        case .ahead, .cancelled: return false
        case .down where flight.phase == .landed: return false
        default: return now.timeIntervalSince(flight.updated) >= FlightSnapshot.staysFresh
        }
    }

    /// Share of the flight's time that has gone. Nobody knows where a diverted
    /// flight is headed, so it has none.
    var progress: Double {
        moment == .diverted ? 0 : flight.progress(at: now)
    }

    // MARK: - Words

    /// The one thing to say about how it is going. `nil` when the times
    /// already say it all.
    var status: String? {
        switch moment {
        case .cancelled: return "Cancelled"
        case .diverted: return "Diverted"
        case .ahead, .soon: return departureChange
        case .boarding:
            if flight.phase == .boarding { return "Boarding" }
            return "Go to gate"
        case .underway:
            guard isConfirmed else { return "Not confirmed" }
            if let arrivalChange { return arrivalChange }
            return now < flight.departure.addingTimeInterval(FlightSnapshot.taxiOut) ? "Departed" : "In the air"
        case .down:
            return isConfirmed ? "Landed" : "Not confirmed"
        }
    }

    /// "Delayed 25 min". Small slips are left to the times themselves.
    var departureChange: String? {
        Self.change(minutes: flight.departureDelayMinutes, late: "Delayed")
    }

    /// "Late 14 min"
    var arrivalChange: String? {
        Self.change(minutes: flight.arrivalDelayMinutes, late: "Late")
    }

    private static func change(minutes: Int, late: String) -> String? {
        if minutes > 10 { return "\(late) \(FlightWords.short(minutes: minutes))" }
        if minutes < -10 { return "\(FlightWords.short(minutes: -minutes)) early" }
        return nil
    }

    /// For the drawing the system makes at the stale date, which may stay up
    /// for hours. Only what stays true belongs on it: no "Boarding", no "In the
    /// air", and "due" in place of a countdown.
    func status(isStale: Bool) -> String? {
        isStale && moment != .cancelled && moment != .diverted ? nil : status
    }

    func dueLine(isStale: Bool) -> String? {
        guard isStale else { return nil }
        switch moment {
        case .ahead, .soon, .boarding: return "Due to leave \(nextTime)"
        case .underway: return "Due \(nextTime)"
        case .down, .cancelled, .diverted: return nil
        }
    }

    var next: Next {
        switch moment {
        case .ahead, .soon, .boarding:
            return Next(label: "Departs", airport: flight.origin, date: flight.departure, zone: flight.originTimeZone)
        case .underway:
            return Next(label: isConfirmed ? "Lands" : "Due", airport: flight.destination,
                        date: flight.arrival, zone: flight.destinationTimeZone)
        case .down:
            return Next(label: isConfirmed ? "Landed" : "Was due", airport: flight.destination,
                        date: flight.arrival, zone: flight.destinationTimeZone)
        case .cancelled:
            return Next(label: "Was due out", airport: flight.origin,
                        date: flight.scheduledDeparture, zone: flight.originTimeZone)
        case .diverted:
            return Next(label: "Was due", airport: flight.destination,
                        date: flight.scheduledArrival, zone: flight.destinationTimeZone)
        }
    }

    var nextTime: String { FlightWords.time(next.date, in: next.zone) }

    /// What to count down to. Nothing further than a day out, and nothing that
    /// isn't known to be coming.
    var countdownTarget: Date? {
        switch moment {
        case .ahead: return flight.departure.timeIntervalSince(now) <= FlightSnapshot.countdownLead ? flight.departure : nil
        case .soon, .boarding: return flight.departure
        case .underway: return isConfirmed ? flight.arrival : nil
        case .down, .cancelled, .diverted: return nil
        }
    }

    /// "Today", "Tomorrow" or "Wed, Dec 23", at the airport it leaves from.
    var departureDay: String {
        FlightWords.day(flight.departure, in: flight.originTimeZone, now: now)
    }

    /// "Gate C11", or the terminal when that is all there is.
    var gate: String? {
        flight.gate.map { "Gate \($0)" } ?? flight.terminal.map { "Terminal \($0)" }
    }

    /// Where to be: terminal and gate before departure, the belt afterwards.
    var place: String? {
        switch moment {
        case .ahead, .soon, .boarding:
            let parts = [flight.terminal.map { "Terminal \($0)" }, flight.gate.map { "Gate \($0)" }].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .down where isConfirmed:
            return flight.baggage.map { "Baggage claim \($0)" }
        default:
            return nil
        }
    }

    /// Said in place of a countdown when there is nothing to count down to.
    var situation: String? {
        let airline = flight.airlineName.isEmpty ? "the airline" : flight.airlineName
        switch moment {
        case .cancelled: return "Check with \(airline) about rebooking"
        case .diverted: return "Check with \(airline) for the new plan"
        case .underway where !isConfirmed: return "Takeoff not confirmed"
        case .down where !isConfirmed: return "Landing not confirmed"
        default: return nil
        }
    }

    /// Airlines don't publish boarding times, so this is always "about".
    var boardingLine: String? {
        guard moment == .ahead || moment == .soon else { return nil }
        return "Boards about \(FlightWords.time(flight.boardsAt, in: flight.originTimeZone))"
    }

    // MARK: - How far to trust it

    /// The short form, for the corner of a widget.
    var note: String? {
        guard hasNote else { return nil }
        switch flight.timesFrom {
        case .ticket: return "Ticket times"
        case .timetable: return "Usual times"
        case .live, nil: return timesAreOld ? "As of \(FlightWords.asOf(flight.updated, now: now))" : nil
        }
    }

    /// The Live Activity's form. `isStale` comes from the system, which redraws
    /// the activity once its stale date passes.
    func note(isStale: Bool) -> String? {
        guard hasNote else { return nil }
        let isOld = isStale || timesAreOld
        let times: String
        switch flight.timesFrom {
        case .ticket: times = "Ticket times"
        case .timetable: times = "Usual times"
        case .live, nil:
            guard isOld else { return nil }
            times = "Times as of \(FlightWords.asOf(flight.updated, now: now))"
        }
        return isOld ? "\(times) · open to update" : times
    }

    /// A sample says so elsewhere; a cancelled or landed flight has no times
    /// left to doubt.
    private var hasNote: Bool {
        if flight.isSample || moment == .cancelled { return false }
        return !(moment == .down && isConfirmed)
    }

    // MARK: - One line

    /// The line above the clock on the Lock Screen.
    var inline: String { flight.isSample ? "Sample: \(inlineWords)" : inlineWords }

    private var inlineWords: String {
        let time = nextTime
        switch moment {
        case .ahead:
            let day = departureDay
            return "\(flight.number) departs \(day == "Today" ? time : day)"
        case .soon: return "\(flight.number) departs \(time)"
        case .boarding: return ([flight.number] + [gate, time].compactMap { $0 }).joined(separator: " · ")
        case .underway: return "\(flight.number) \(isConfirmed ? "lands" : "due") \(time)"
        case .down: return isConfirmed ? "\(flight.number) landed" : "\(flight.number) was due \(time)"
        case .cancelled: return "\(flight.number) cancelled"
        case .diverted: return "\(flight.number) diverted"
        }
    }

    // MARK: - Aloud

    /// The whole face as sentences.
    ///
    /// `relative` adds "in 1 hour 20 minutes". A widget redraws often enough to
    /// keep that true. A Live Activity doesn't, so it only speaks clock times.
    func spoken(relative: Bool, isStale: Bool = false) -> String {
        var sentences = [flight.isSample ? "Sample flight" : nil, mainSentence(relative: relative, isStale: isStale)]
        switch moment {
        case .ahead, .soon, .boarding:
            sentences.append(Self.spokenChange(minutes: flight.departureDelayMinutes))
            if moment == .boarding, !isStale { sentences.append(flight.phase == .boarding ? "Boarding now" : "Time to go to the gate") }
        case .underway:
            sentences.append(isConfirmed ? Self.spokenChange(minutes: flight.arrivalDelayMinutes) : situation)
        case .down:
            sentences.append(isConfirmed ? flight.baggage.map { "Baggage claim \($0)" } : situation)
        case .cancelled, .diverted:
            sentences.append(situation)
        }
        sentences.append(spokenNote(isStale: isStale))
        return sentences.compactMap { $0 }.joined(separator: ". ") + "."
    }

    private func mainSentence(relative: Bool, isStale: Bool) -> String {
        let subject = "\(spokenName) to \(flight.destinationCity)"
        let from = spokenPlace.map { " from \($0)" } ?? ""
        let time = nextTime
        switch moment {
        case .ahead:
            let day = departureDay
            let when = day == "Today" ? "today" : day == "Tomorrow" ? "tomorrow" : "on \(day)"
            return "\(subject) departs \(when) at \(time)\(from)"
        case .soon, .boarding:
            return "\(subject) departs \(spokenWait(until: flight.departure, relative: relative))at \(time)\(from)"
        case .underway:
            guard isConfirmed, !isStale else { return "\(subject) is due to land at \(time)" }
            return "\(subject) lands \(spokenWait(until: flight.arrival, relative: relative))at \(time)"
        case .down: return "\(subject) \(isConfirmed ? "landed" : "was due to land") at \(time)"
        case .cancelled: return "\(subject) is cancelled"
        case .diverted: return "\(subject) has been diverted"
        }
    }

    /// "in 1 hour 20 minutes, " or nothing.
    private func spokenWait(until date: Date, relative: Bool) -> String {
        relative ? "in \(FlightWords.spoken(date.timeIntervalSince(now))), " : ""
    }

    /// "Delta Air Lines 482" is easier on the ear than "D L 482".
    private var spokenName: String {
        guard !flight.airlineName.isEmpty, let digits = flight.number.split(separator: " ").last else { return flight.number }
        return "\(flight.airlineName) \(digits)"
    }

    private var spokenPlace: String? {
        let parts = [flight.terminal.map { "terminal \($0)" }, flight.gate.map { "gate \($0)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func spokenChange(minutes: Int) -> String? {
        guard abs(minutes) > 10 else { return nil }
        let length = FlightWords.spoken(TimeInterval(abs(minutes) * 60))
        return "\(length) \(minutes > 0 ? "later" : "earlier") than scheduled"
    }

    private func spokenNote(isStale: Bool) -> String? {
        guard hasNote else { return nil }
        switch flight.timesFrom {
        case .ticket: return "Times are from your ticket"
        case .timetable: return "These are the usual times, not confirmed"
        case .live, nil:
            return isStale || timesAreOld ? "Times as of \(FlightWords.asOf(flight.updated, now: now))" : nil
        }
    }
}

// MARK: - Moments

extension FlightSnapshot {
    static let soonLead: TimeInterval = 3 * 3600
    /// Further out than this a countdown is just a big number.
    static let countdownLead: TimeInterval = 24 * 3600
    /// Same half hour the app keeps a landed flight in the live list.
    static let afterLanding: TimeInterval = 30 * 60
    static let taxiOut: TimeInterval = 15 * 60
    static let fallbackBoardingLead: TimeInterval = 35 * 60
    /// How long a live time passes as current. Delays and gate moves on the day
    /// are routinely announced within the hour, so not much longer.
    static let staysFresh: TimeInterval = 45 * 60

    var boardsAt: Date { boarding ?? departure.addingTimeInterval(-Self.fallbackBoardingLead) }
    var duration: TimeInterval { max(arrival.timeIntervalSince(departure), 0) }

    /// Calendar days between leaving and landing, each on its own airport's
    /// calendar. The "+1" of a printed timetable; -1 crossing the date line.
    var arrivalDayOffset: Int {
        let parts: Set<Calendar.Component> = [.year, .month, .day]
        let left = FlightWords.calendar(originTimeZone).dateComponents(parts, from: departure)
        let landed = FlightWords.calendar(destinationTimeZone).dateComponents(parts, from: arrival)
        return FlightWords.calendar("GMT").dateComponents([.day], from: left, to: landed).day ?? 0
    }

    /// When this flight stops being worth showing. A cancelled one never lands,
    /// so it hangs off the time it should have left.
    var endsAt: Date {
        (phase == .cancelled ? scheduledDeparture : arrival).addingTimeInterval(Self.afterLanding)
    }

    func moment(at now: Date) -> FlightFace.Moment {
        switch phase {
        case .cancelled: return .cancelled
        case .diverted: return .diverted
        case .landed: return .down
        case .scheduled, .boarding, .inAir: break
        }
        if now >= arrival { return .down }
        if phase == .inAir || now >= departure { return .underway }
        if phase == .boarding || now >= boardsAt { return .boarding }
        return now >= departure.addingTimeInterval(-Self.soonLead) ? .soon : .ahead
    }
}

// MARK: - Wording

/// Times and spans as text. Flight times are always in the airport's own zone.
enum FlightWords {
    static func time(_ date: Date, in zone: String) -> String {
        formatter(zone).string(from: date)
    }

    /// "3:10" for places too small for "PM". Unchanged on a 24-hour clock.
    static func shortTime(_ date: Date, in zone: String) -> String {
        let formatter = Self.formatter(zone)
        var text = formatter.string(from: date)
        for symbol in [formatter.amSymbol, formatter.pmSymbol].compactMap({ $0 }) where !symbol.isEmpty {
            text = text.replacingOccurrences(of: symbol, with: "")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func day(_ date: Date, in zone: String, now: Date) -> String {
        switch days(from: now, to: date, in: zone) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        default:
            let formatter = DateFormatter()
            formatter.timeZone = timeZone(zone)
            formatter.setLocalizedDateFormatFromTemplate("EEEMMMd")
            return formatter.string(from: date)
        }
    }

    /// Midnights crossed between two instants, on that airport's calendar.
    static func days(from start: Date, to end: Date, in zone: String) -> Int {
        let calendar = Self.calendar(zone)
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                       to: calendar.startOfDay(for: end)).day ?? 0
    }

    /// When the app last heard something. The exception to the airport-zone
    /// rule: this is read against the phone's own clock, so it uses the phone's
    /// zone.
    static func asOf(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = calendar.timeZone
        if calendar.isDate(date, inSameDayAs: now) {
            formatter.timeStyle = .short
        } else {
            formatter.setLocalizedDateFormatFromTemplate("MMMd")
        }
        return formatter.string(from: date)
    }

    /// "25 min", "2 hr", "3 hr 10 min"
    static func short(minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest) min"
    }

    /// "Dec 23"
    static func monthAndDay(_ date: Date, in zone: String) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone(zone)
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }

    /// "1 hour 20 minutes"
    static func spoken(_ interval: TimeInterval) -> String {
        let minutes = max(Int((interval / 60).rounded()), 0)
        guard minutes > 0 else { return "less than a minute" }
        let hours = minutes / 60, rest = minutes % 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours) hour\(hours == 1 ? "" : "s")") }
        if rest > 0 { parts.append("\(rest) minute\(rest == 1 ? "" : "s")") }
        return parts.joined(separator: " ")
    }

    static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone(zone)
        return calendar
    }

    private static func timeZone(_ zone: String) -> TimeZone { TimeZone(identifier: zone) ?? .current }

    private static func formatter(_ zone: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.timeZone = timeZone(zone)
        return formatter
    }
}
