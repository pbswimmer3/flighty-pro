import Foundation
import SwiftUI

/// A live FAA National Airspace System event affecting an airport —
/// the raw material for Airport Intelligence.
struct AirportEvent: Identifiable, Hashable {
    enum Kind: String {
        case groundStop = "Ground Stop"
        case groundDelay = "Ground Delay Program"
        case departureDelay = "Departure Delays"
        case arrivalDelay = "Arrival Delays"
        case closure = "Airport Closed"
    }

    var id = UUID()
    var airportIATA: String
    var kind: Kind
    var reason: String?             // FAA free text, e.g. "WX:Thunderstorms"
    var avgDelay: String?           // "45 minutes" / "1 hour and 12 minutes"
    var maxDelay: String?
    var endTime: String?            // FAA-provided end/reopen estimate
    /// Only for a closure, the one kind that says when it holds.
    var notice: ClosureNotice?
    var startTime: String?

    /// `false` for a closure whose notice the app can't read: it counts, but isn't told as a fact.
    var isCertain: Bool { notice?.isClear ?? true }
    var title: String { isCertain ? kind.rawValue : "Closure Listed" }

    func holds(at time: Date, now: Date = .now) -> Bool { notice?.holds(at: time, now: now) ?? true }

    /// Whether this can hold up the flight at its first or last airport. A closure
    /// that ends before the flight gets there, or starts after it has gone, can't.
    func concerns(_ flight: Flight, isOrigin: Bool, now: Date) -> Bool {
        holds(at: isOrigin ? flight.bestDeparture : flight.bestArrival, now: now)
    }

    var severityColor: Color {
        switch kind {
        case .closure, .groundStop: return Theme.red
        case .groundDelay: return Theme.orange
        case .departureDelay, .arrivalDelay: return Theme.orange
        }
    }

    var icon: String {
        switch kind {
        case .groundStop: return "hand.raised.fill"
        case .groundDelay: return "clock.badge.exclamationmark.fill"
        case .departureDelay: return "airplane.departure"
        case .arrivalDelay: return "airplane.arrival"
        case .closure: return "xmark.octagon.fill"
        }
    }

    /// Plain-English one-liner for the airport page.
    var summary: String {
        var s: String
        switch kind {
        case .groundStop:
            s = "Departures to this airport are held at their origin"
        case .groundDelay:
            s = "Inbound flights are being metered"
            if let avg = avgDelay { s += " — average delay \(avg)" }
        case .departureDelay:
            s = "Departures delayed"
            if let avg = avgDelay { s += " \(avg)" }
            if let mx = maxDelay { s += " (up to \(mx))" }
        case .arrivalDelay:
            s = "Arrivals delayed"
            if let avg = avgDelay { s += " \(avg)" }
            if let mx = maxDelay { s += " (up to \(mx))" }
        case .closure:
            s = isCertain ? "The airport is closed" : "The FAA lists a closure at \(airportIATA)"
            if let start = startTime { s += " from \(start)" }
            if let end = endTime { s += " \(startTime == nil ? "until" : "to") \(end)" }
            if let schedule = notice?.schedule { s += ", only at certain times: \(schedule), in UTC" }
            s += "."
        }
        // The reason of a closure is the notice itself, in the FAA's shorthand.
        if kind != .closure, let reason = reasonDescription { s += ". Cause: \(reason)." }
        return s
    }

    /// FAA reasons look like "WX:Thunderstorms" or "VOL:Volume" — humanize.
    var reasonDescription: String? {
        guard var r = reason, !r.isEmpty else { return nil }
        r = r.replacingOccurrences(of: "WX:", with: "weather — ")
        r = r.replacingOccurrences(of: "WEATHER:", with: "weather — ")
        r = r.replacingOccurrences(of: "VOL:", with: "traffic volume — ")
        r = r.replacingOccurrences(of: "EQ:", with: "equipment — ")
        r = r.replacingOccurrences(of: "RWY:", with: "runway — ")
        r = r.replacingOccurrences(of: "STAFF:", with: "staffing — ")
        r = r.replacingOccurrences(of: "/", with: " / ")
        return r.lowercased()
    }
}
