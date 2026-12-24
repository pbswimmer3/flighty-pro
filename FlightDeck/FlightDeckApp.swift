import SwiftUI

@main
struct FlightDeckApp: App {
    @StateObject private var settings: SettingsStore
    @StateObject private var flightStore: FlightStore
    @StateObject private var delayHistory: DelayHistoryStore
    @StateObject private var notifications = NotificationService.shared
    @StateObject private var plus = PlusStore()
    @StateObject private var live: LiveStore
    @StateObject private var plans: LivePlanStore
    @StateObject private var router = AppRouter()

    init() {
        FreshInstall.clearLeftovers()
        let settings = SettingsStore()
        let history = DelayHistoryStore()
        // Screenshots are of made-up flights, which no service knows.
        let live = ScreenshotMode.isActive ? LiveStore(client: nil) : LiveStore()
        settings.live = live
        _live = StateObject(wrappedValue: live)
        let plans = LivePlanStore(isOffered: live.isAvailable)
        plans.onChange = { [weak live, weak plans] in await live?.use(plans?.proof, isActive: plans?.plan.isActive == true) }
        _plans = StateObject(wrappedValue: plans)
        _settings = StateObject(wrappedValue: settings)
        _delayHistory = StateObject(wrappedValue: history)
        let store = FlightStore(settings: settings, history: history)
        ScreenshotMode.seed(store)
        live.onBegin = { [weak store] in store?.beginLive($0) }
        live.onEnd = { [weak store] in store?.endLive($0) }
        _flightStore = StateObject(wrappedValue: store)
    }

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(settings)
                .environmentObject(flightStore)
                .environmentObject(delayHistory)
                .environmentObject(notifications)
                .environmentObject(plus)
                .environmentObject(live)
                .environmentObject(plans)
                .environmentObject(router)
                .tint(Theme.accent)
                .task {
                    guard !ScreenshotMode.isActive else { return }
                    LiveActivityController.shared.restore()
                    notifications.onOpen = { router.show(flight: $0, in: flightStore) }
                    await syncAlerts()
                }
                .onOpenURL { router.open($0, in: flightStore) }
                .onChange(of: scenePhase) { _, phase in
                    // Coming back to the app is the moment to re-derive the
                    // schedule: times may have moved while it was away, and
                    // the user may have changed permission in system Settings.
                    guard !ScreenshotMode.isActive else { return }
                    switch phase {
                    case .active: Task { await syncAlerts() }
                    case .background: BackgroundRefresh.schedule(for: flightStore.flights)
                    default: break
                    }
                }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await flightStore.refreshInBackground()
        }
    }

    private func syncAlerts() async {
        guard !ScreenshotMode.isActive else { return }
        // Again, for a start before the first unlock, when it couldn't leave its
        // mark. It has to come before a key is moved into the Keychain, or the
        // next launch would take that key for a leftover.
        FreshInstall.clearLeftovers()
        settings.reload()
        delayHistory.loadIfNeeded()
        flightStore.loadIfNeeded()
        await notifications.refreshAuthorization()
        flightStore.syncOutside()
        await plus.refresh()
        await plans.refresh()
        await live.refresh(flights: flightStore.flights, removed: flightStore.lastRemoved)
    }
}
