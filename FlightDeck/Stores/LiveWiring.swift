import Foundation

/// What live updates and the flight list tell each other, and what an alert
/// sets in motion.
///
/// Connected when the app starts, not by its first page: iOS also starts it for
/// an alert, and then there is no page.
@MainActor
enum LiveWiring {
    static func connect(_ live: LiveStore, to store: FlightStore, settings: SettingsStore, plans: LivePlanStore? = nil) {
        live.onBegin = { [weak store] in store?.beginLive($0) }
        live.onEnd = { [weak store] in store?.endLive($0) }
        live.onFollowsChange = { [weak store] in store?.keepFollowed() }
        guard live.isAvailable else { return }
        plans?.onChange = { [weak live, weak plans, weak store] in
            await live?.use(plans?.proof, isActive: plans?.plan.isActive == true)
            // Bought a moment ago: the flights ahead are followed right away.
            await store?.syncLive()
        }
        live.purchasesAreKnown = { [weak plans] in await plans?.settled() }
        PushDelegate.onAddress = { address in Task { await live.setAlerts(address: address, preferences: settings.notifications) } }
        PushDelegate.onAlert = { id in
            live.expectNews(of: id)
            await store.refreshInBackground()
        }
    }
}
