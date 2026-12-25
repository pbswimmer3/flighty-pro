import Foundation
import SwiftUI

/// One thing that could slow a flight down: a late inbound aircraft, an FAA
/// program, bad weather.
struct IntelSignal: Identifiable, Hashable {
    enum Severity { case info, caution, warning }

    var id = UUID()
    var severity: Severity
    var icon: String
    var title: String
    var detail: String

    var color: Color {
        switch severity {
        case .info: return Theme.accent
        case .caution: return Theme.orange
        case .warning: return Theme.red
        }
    }
}

/// Gathers all available evidence about a flight and produces signals.
enum FlightIntel {

    static func signals(for flight: Flight, now: Date = .now) async -> [IntelSignal] {
        guard now < flight.bestArrival else { return [] }
        var signals: [IntelSignal] = []
        let db = AirportDatabase.shared
        // Today's fog is no news about a flight in March, so further out
        // neither airport is looked at.
        let isToday = flight.isShapedByConditions(at: now)
        let origin = isToday ? db.airport(iata: flight.originIATA) : nil
        let destination = isToday ? db.airport(iata: flight.destinationIATA) : nil
        // All at once: without a connection each takes 15 seconds to give up.
        async let originEvents = events(at: origin)
        async let destinationEvents = events(at: destination)
        async let originWeather = weather(at: origin)
        async let destinationWeather = weather(at: destination)

        // 1) Late inbound aircraft.
        if let inbound = flight.inbound, inbound.isDelayed, !flight.effectivePhase.isAirborne,
           !flight.effectivePhase.isComplete {
            signals.append(IntelSignal(
                severity: inbound.delayMinutes > 30 ? .warning : .caution,
                icon: "airplane.arrival",
                title: "Inbound aircraft running \(inbound.delayMinutes) min late",
                detail: "Your plane (\(inbound.flightNumber) from \(inbound.originIATA)) hasn't arrived yet. Departure delays often follow."))
        }

        // 2) FAA programs at origin / destination (US only).
        if let origin, origin.isUS {
            for event in await originEvents where event.concerns(flight, isOrigin: true, now: now) {
                signals.append(IntelSignal(
                    severity: event.kind == .groundStop || event.kind == .closure ? .warning : .caution,
                    icon: event.icon,
                    title: "\(event.title) at \(origin.iata)",
                    detail: event.summary))
            }
        }
        if let destination, destination.isUS {
            for event in await destinationEvents
            where (event.kind == .groundStop || event.kind == .arrivalDelay || event.kind == .closure)
                && event.concerns(flight, isOrigin: false, now: now) {
                signals.append(IntelSignal(
                    severity: .caution,
                    icon: event.icon,
                    title: "\(event.title) at \(destination.iata)",
                    detail: event.summary))
            }
        }

        var unanswered: [String] = []
        if origin?.isUS == true || destination?.isUS == true, !(await FAAStatusService.shared.hasAnswered) {
            unanswered.append("FAA airport status")
        }

        // 3) IFR/LIFR weather at either end.
        for (airport, metar) in [(origin, await originWeather), (destination, await destinationWeather)] {
            guard let airport else { continue }
            guard let metar else {
                unanswered.append("weather at \(airport.iata)")
                continue
            }
            if ["IFR", "LIFR"].contains((metar.fltCat ?? "").uppercased()) {
                var detail = "Low visibility/ceilings (\(metar.fltCat ?? "IFR") conditions)"
                if let wx = metar.conditionsSummary { detail += " — \(wx)" }
                detail += ". Expect reduced arrival rates."
                signals.append(IntelSignal(
                    severity: .caution,
                    icon: "cloud.fog.fill",
                    title: "Poor weather at \(airport.iata)",
                    detail: detail))
            }
        }

        // 4) Confirmed delay from the data itself.
        if flight.isDelayed, flight.phase != .cancelled {
            signals.append(IntelSignal(
                severity: flight.arrivalDelayMinutes >= 45 ? .warning : .caution,
                icon: "clock.badge.exclamationmark",
                title: "Running \(max(flight.departureDelayMinutes, flight.arrivalDelayMinutes)) min behind schedule",
                detail: "Times shown reflect the latest estimates."))
        }

        if signals.isEmpty, !unanswered.isEmpty {
            signals.append(IntelSignal(
                severity: .info,
                icon: "questionmark.circle.fill",
                title: "Couldn't check everything",
                detail: "No answer for \(unanswered.formatted(.list(type: .and)))."))
        } else if signals.isEmpty, isToday {
            signals.append(IntelSignal(
                severity: .info,
                icon: "checkmark.seal.fill",
                title: "Nothing flagged right now",
                detail: origin?.isUS == true || destination?.isUS == true
                    ? "No FAA delay program and no low visibility reported at either airport."
                    : "No low visibility reported at either airport."))
        }
        return signals
    }

    /// The FAA only knows US airports.
    static func events(at airport: Airport?) async -> [AirportEvent] {
        guard let airport, airport.isUS else { return [] }
        return await FAAStatusService.shared.events(for: airport.iata)
    }

    static func weather(at airport: Airport?) async -> Metar? {
        guard let airport else { return nil }
        return await WeatherService.shared.metar(for: airport)
    }
}
