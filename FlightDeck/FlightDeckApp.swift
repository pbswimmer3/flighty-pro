import SwiftUI

@main
struct FlightDeckApp: App {
    @UIApplicationDelegateAdaptor private var push: PushDelegate
    @StateObject private var settings: SettingsStore
    @StateObject private var flightStore: FlightStore
    @StateObject private var delayHistory: DelayHistoryStore
    @StateObject private var notifications = NotificationService.shared
    @StateObject private var plus = PlusStore()
    @StateObject private var live: LiveStore
    @StateObject private var plans: LivePlanStore
    @StateObject private var router = AppRouter()

    init() {
        #if DEBUG
        BadNetwork.start()
        #endif
        FreshInstall.clearLeftovers()
        let settings = SettingsStore()
        let history = DelayHistoryStore()
        // Screenshots are of made-up flights, which no service knows.
        let live = ScreenshotMode.isActive ? LiveStore(client: nil) : LiveStore()
        settings.live = live
        _live = StateObject(wrappedValue: live)
        let plans = LivePlanStore(isOffered: live.isAvailable)
        _plans = StateObject(wrappedValue: plans)
        _settings = StateObject(wrappedValue: settings)
        _delayHistory = StateObject(wrappedValue: history)
        let store = FlightStore(settings: settings, history: history)
        ScreenshotMode.seed(store)
        LiveWiring.connect(live, to: store, settings: settings)
        plans.onChange = { [weak live, weak plans, weak store] in
            await live?.use(plans?.proof, isActive: plans?.plan.isActive == true)
            // Bought a moment ago: the flights ahead are followed right away.
            await store?.syncLive()
        }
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
                    notifications.onOpen = { id in
                        router.show(flight: id, in: flightStore)
                        // The page has to show what the alert said.
                        live.expectNews(of: id)
                        Task { await flightStore.refreshLive() }
                    }
                    await syncAlerts()
                }
                // The first live flight, or a switch in Settings.
                .onChange(of: live.isInUse) { Task { await syncPush() } }
                .onChange(of: settings.notifications) { Task { await syncPush() } }
                // A subscriber's new flight is followed without a tap.
                .onChange(of: flightStore.flights.map(\.id)) {
                    guard live.isInUse || live.isSubscribed else { return }
                    Task { await flightStore.syncLive() }
                }
                .onChange(of: notifications.isAuthorized) { Task { await syncPush() } }
                .onOpenURL { router.open($0, in: flightStore) }
                .onChange(of: scenePhase) { _, phase in
                    // Coming back to the app is the moment to re-derive the
                    // schedule: times may have moved while it was away, and
                    // the user may have changed permission in system Settings.
                    guard !ScreenshotMode.isActive else { return }
                    switch phase {
                    case .active: Task { await syncAlerts() }
                    case .background:
                        BackgroundRefresh.schedule(for: flightStore.flights)
                        letGoOfRemoved()
                    default: break
                    }
                }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await flightStore.refreshInBackground()
        }
    }

    /// With the app closed nothing would end the seconds in which a deleted
    /// flight can be taken back, and its alerts would go on coming.
    private func letGoOfRemoved() {
        guard let removed = flightStore.lastRemoved, live.isFollowing(removed) else { return }
        let time = ExtraTime()
        Task {
            await flightStore.forgetRemoved()
            time.end()
        }
    }

    private func syncAlerts() async {
        guard !ScreenshotMode.isActive else { return }
        // Again, for a start before the first unlock, when it couldn't leave its
        // mark. It has to come before a key is moved into the Keychain, or the
        // next launch would take that key for a leftover.
        FreshInstall.clearLeftovers()
        settings.reload()
        live.reload()
        delayHistory.loadIfNeeded()
        flightStore.loadIfNeeded()
        await notifications.refreshAuthorization()
        flightStore.syncOutside()
        // The App Store can take its time, and live flights shouldn't wait for it.
        async let purchases: Void = refreshPurchases()
        await refreshLive()
        await purchases
    }

    private func refreshPurchases() async {
        await plus.refresh()
        let wasActive = plans.plan.isActive
        await plans.refresh()
        // Begun or ended while the app was away.
        if plans.plan.isActive != wasActive { await refreshLive() }
    }

    private func refreshLive() async {
        guard live.isAvailable else { return }
        await flightStore.syncLive()
        await flightStore.refreshLive()
        await syncPush()
    }

    /// Only someone who follows a flight live and wants alerts gets an address
    /// from Apple for them.
    private func syncPush() async {
        guard !ScreenshotMode.isActive, live.isAvailable else { return }
        if live.isInUse, notifications.isAuthorized, settings.notifications.isEnabled, settings.ownService == nil { PushDelegate.register() }
        else { await live.setAlerts(address: nil, preferences: settings.notifications) }
    }
}

/// A few more seconds from iOS for something begun as the app was closed.
@MainActor
private final class ExtraTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask { self.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
