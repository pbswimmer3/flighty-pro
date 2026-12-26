import Foundation

/// The flights someone follows live, as the app last had them, where the alert
/// extension can read them.
///
/// The app itself can't be counted on when an alert comes: iOS starts it when it
/// likes, minutes later or not at all. The extension always runs, before the
/// alert is shown, but can't see the app's files. So it works on this copy, and
/// leaves what it was told here for the app.
struct KeptFlights: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var flight: Flight
        /// Both ends of it, because the extension has no database of airports:
        /// iOS gives it too little memory for one.
        var airports: [Airport]
        /// Until the app has taken it in.
        var news: News?
    }

    struct News: Codable, Equatable {
        var answer: ScheduleAnswer
        /// When this phone heard it.
        var heard: Date

        /// - Returns: the flight with this news in it, or `nil` if it isn't about
        ///   that flight or says nothing that isn't known.
        func applied(to flight: Flight) -> Flight? {
            guard answer.live == true, let told = answer.told, flight.told.map({ told > $0 }) ?? true,
                  let found = answer.asFlight(at: heard).flatMap({ [$0].answer(about: flight) }) else { return nil }
            return found.keepingOwnDetails(of: flight, at: heard)
        }
    }

    var entries: [UUID: Entry] = [:]
    var preferences = NotificationPreferences()

    /// The app's list, as it is now. What an alert brought and the app hasn't
    /// seen yet outlasts that.
    static func keep(_ flights: [Flight], preferences: NotificationPreferences) {
        let old = load()
        guard !flights.isEmpty else {
            if old != nil { clear() }
            return
        }
        var new = KeptFlights(preferences: preferences)
        for flight in flights {
            var entry = Entry(flight: flight, airports: [flight.originAirport, flight.destinationAirport].compactMap { $0 })
            if let news = old?.entries[flight.id]?.news, let updated = news.applied(to: flight) { (entry.flight, entry.news) = (updated, news) }
            // Neither is in an alert or on a widget, so they stay in the app.
            (entry.flight.seat, entry.flight.note) = (nil, nil)
            new.entries[flight.id] = entry
        }
        if new != old { new.save() }
    }

    static func load() -> KeptFlights? {
        SharedKeychain.data(for: .followedFlights).flatMap { try? JSONDecoder().decode(KeptFlights.self, from: $0) }
    }

    func save() { SharedKeychain.set(try? JSONEncoder().encode(self), for: .followedFlights) }

    static func clear() { SharedKeychain.set(nil as Data?, for: .followedFlights) }
}
