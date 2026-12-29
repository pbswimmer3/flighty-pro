import Foundation
import UserNotifications

/// What an alert from the live service changes besides being shown.
///
/// Run by the extension while the alert waits. Whatever goes wrong here, the
/// alert is delivered as it came.
@MainActor
enum AlertNews {
    private static var last: Task<Void, Never>?

    /// Brings the widget and the flight's planned alerts in line, and keeps the
    /// news for the app.
    ///
    /// One after the other: a new time and a new gate come as two alerts in the
    /// same moment.
    /// - Parameter knowing: called with the airports before anything asks for one.
    static func take(_ info: [AnyHashable: Any], center: any PlannedAlertCenter = UNUserNotificationCenter.current(),
                     now: Date = .now, knowing: @escaping ([Airport]) -> Void = { _ in }) async {
        guard let id = PushedFlight.id(in: info) else { return }
        let answer = PushedFlight.answer(in: info), before = last
        let mine = Task {
            await before?.value
            await bringInLine(id, with: answer, center: center, now: now, knowing: knowing)
        }
        last = mine
        await mine.value
    }

    private static func bringInLine(_ id: UUID, with answer: ScheduleAnswer?, center: any PlannedAlertCenter, now: Date, knowing: ([Airport]) -> Void) async {
        // Not followed any more, or deleted: nothing about it may come back.
        guard var kept = KeptFlights.load(), var entry = kept.entries[id] else { return }
        knowing(entry.airports)
        if let news = answer.map({ KeptFlights.News(answer: $0, heard: now) }), let updated = news.applied(to: entry.flight) {
            entry.flight = updated
            entry.news = news
            kept.entries[id] = entry
            kept.save()
        }
        // Also without news: the alert before this one may have been cut short.
        SnapshotPublisher.update(entry.flight, at: now)
        await PlannedAlerts.replace(for: entry.flight, preferences: kept.preferences, in: center, now: now)
    }
}

/// How an alert names its flight, and what it says about it.
enum PushedFlight {
    static func id(in info: [AnyHashable: Any]) -> UUID? {
        ((info["aps"] as? [String: Any])?["thread-id"] as? String).flatMap(UUID.init)
    }

    static func answer(in info: [AnyHashable: Any]) -> ScheduleAnswer? {
        guard let news = info["news"] as? [String: Any], JSONSerialization.isValidJSONObject(news),
              let data = try? JSONSerialization.data(withJSONObject: news) else { return nil }
        return try? JSONDecoder().decode(ScheduleAnswer.self, from: data)
    }
}
