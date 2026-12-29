import SwiftUI
import WidgetKit

/// The next flight, on the Home Screen, the Lock Screen and in StandBy.
struct NextFlightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FlightSnapshot.widgetKind, provider: NextFlightProvider()) { entry in
            NextFlightView(entry: entry)
        }
        .configurationDisplayName("Next Flight")
        .description("When your next flight leaves, where from, and when it lands.")
        .supportedFamilies([.systemSmall, .systemMedium,
                            .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct NextFlightEntry: TimelineEntry {
    enum Content {
        case flight(FlightSnapshot)
        /// The app has no flights ahead.
        case none
        /// The list can't be read: see `FlightSnapshot.stored()`.
        case unread
    }

    let date: Date
    let content: Content
    var relevance: TimelineEntryRelevance?

    init(date: Date, flights: [FlightSnapshot]?) {
        self.date = date
        let next = flights.flatMap { FlightTimeline.next(in: $0, at: date) }
        if let next {
            content = .flight(next)
        } else {
            content = flights == nil ? .unread : .none
        }
        relevance = TimelineEntryRelevance(score: FlightTimeline.relevance(of: next, at: date))
    }
}

struct NextFlightProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextFlightEntry {
        NextFlightEntry(date: .now, flights: [.example(at: .now)])
    }

    func getSnapshot(in context: Context, completion: @escaping (NextFlightEntry) -> Void) {
        let stored = FlightSnapshot.stored()
        let now = Date.now
        // The gallery is there to show what the widget looks like, so with no
        // flight to use it draws an invented one, labelled like any sample.
        let hasFlight = stored.map { FlightTimeline.next(in: $0, at: now) != nil } ?? false
        completion(NextFlightEntry(date: now, flights: context.isPreview && !hasFlight ? [.example(at: now)] : stored))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextFlightEntry>) -> Void) {
        let now = Date.now
        guard let flights = FlightSnapshot.stored() else {
            // Most likely a restart with the phone still locked. Look again soon.
            completion(Timeline(entries: [NextFlightEntry(date: now, flights: nil)],
                                policy: .after(now.addingTimeInterval(15 * 60))))
            return
        }
        let moments = FlightTimeline.moments(for: flights, from: now)
        let entries = moments.map { NextFlightEntry(date: $0, flights: flights) }
        let reload = FlightTimeline.reloadDate(after: moments, for: flights)
        completion(Timeline(entries: entries, policy: reload.map { TimelineReloadPolicy.after($0) } ?? .never))
    }
}

extension FlightSnapshot {
    /// For the widget gallery and Xcode previews.
    static func example(at now: Date) -> FlightSnapshot {
        let departure = now.addingTimeInterval(80 * 60)
        let arrival = departure.addingTimeInterval(5.4 * 3600)
        return FlightSnapshot(id: UUID(), number: "DL 482", airlineName: "Delta Air Lines",
                              origin: "SFO", destination: "JFK",
                              originCity: "San Francisco", destinationCity: "New York",
                              originTimeZone: "America/Los_Angeles", destinationTimeZone: "America/New_York",
                              scheduledDeparture: departure, scheduledArrival: arrival,
                              departure: departure, arrival: arrival,
                              phase: .scheduled, terminal: "1", gate: "C11", baggage: nil, seat: nil,
                              isSample: true, updated: now)
    }
}

#Preview("Small", as: .systemSmall) {
    NextFlightWidget()
} timeline: {
    NextFlightEntry(date: .now, flights: [.example(at: .now)])
    NextFlightEntry(date: .now.addingTimeInterval(2 * 3600), flights: [.example(at: .now)])
    NextFlightEntry(date: .now, flights: [])
}

#Preview("Medium", as: .systemMedium) {
    NextFlightWidget()
} timeline: {
    NextFlightEntry(date: .now, flights: [.example(at: .now)])
    NextFlightEntry(date: .now.addingTimeInterval(2 * 3600), flights: [.example(at: .now)])
}
