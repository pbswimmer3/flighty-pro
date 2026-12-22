import SwiftUI

@main
struct FlightDeckApp: App {
    @StateObject private var settings: SettingsStore
    @StateObject private var flightStore: FlightStore
    @StateObject private var delayHistory: DelayHistoryStore
    @StateObject private var notifications = NotificationService.shared
    @StateObject private var plus = PlusStore()
    @StateObject private var router = AppRouter()

    init() {
        FreshInstall.clearLeftovers()
        let settings = SettingsStore()
        let history = DelayHistoryStore()
        _settings = StateObject(wrappedValue: settings)
        _delayHistory = StateObject(wrappedValue: history)
        let store = FlightStore(settings: settings, history: history)
        ScreenshotMode.seed(store)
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
        settings.reload()
        delayHistory.loadIfNeeded()
        flightStore.loadIfNeeded()
        await notifications.refreshAuthorization()
        flightStore.syncOutside()
        await plus.refresh()
    }
}
