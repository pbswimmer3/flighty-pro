import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var router: AppRouter
    @AppStorage("hasSeenWelcome") private var hasSeenWelcome = false

    var body: some View {
        if let scene = ScreenshotMode.scene, scene.tab == nil {
            ScreenshotRoot(scene: scene)
        } else {
            tabs
        }
    }

    private var tabs: some View {
        TabView(selection: $router.tab) {
            MyFlightsView()
                .tabItem { Label("Flights", systemImage: "airplane") }
                .tag(0)

            OddsView()
                .tabItem { Label("Odds", systemImage: "chart.bar.fill") }
                .tag(3)

            PassportView()
                .tabItem { Label("Logbook", systemImage: "book.closed.fill") }
                .tag(1)

            AirportsView()
                .tabItem { Label("Airports", systemImage: "building.2.fill") }
                .tag(2)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(4)
        }
        .background(Theme.background)
        // Beyond this the airport codes alone fill the width of a phone.
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .overlay(alignment: .bottom) { UndoRemoveBar() }
        // Never in screenshot mode: the store captures must open on the
        // flights, not on a sheet covering them.
        .onAppear {
            guard !hasSeenWelcome, !ScreenshotMode.isActive, router.sheet == nil else { return }
            router.sheet = .welcome
        }
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .welcome:
                // Seen as soon as it's shown, so however it is closed it
                // can't come back on the next launch.
                WelcomeView(onAdd: { router.sheet = .add })
                    .onAppear { hasSeenWelcome = true }
            case .add:
                AddFlightView()
            case .review(let found):
                ImportReviewView(drafts: found.drafts, onAdded: { router.tab = 0 })
            }
        }
        .alert("Couldn't add from that file", isPresented: Binding(
            get: { router.problem != nil }, set: { if !$0 { router.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(router.problem ?? "")
        }
    }
}

/// Removing a flight takes it out of the logbook too, so it can be taken back.
private struct UndoRemoveBar: View {
    @EnvironmentObject private var store: FlightStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if let flight = store.lastRemoved {
            HStack {
                Text("Removed \(flight.displayNumber)").scaledFont(15, weight: .medium)
                Spacer()
                Button("Undo") { store.restore(flight) }
                    .fontWeight(.semibold)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, 16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16)
            // Clear of the tab bar.
            .padding(.bottom, 60)
            .transition(.opacity)
            // Only while someone can see it: back in the app, it is there again.
            .task(id: [flight.id.uuidString, "\(scenePhase == .background)"]) {
                guard scenePhase != .background else { return }
                AccessibilityNotification.Announcement("Removed \(flight.displayNumber). Undo is at the bottom of the screen.").post()
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { await store.forgetRemoved() }
            }
        }
    }
}

#Preview {
    let settings = SettingsStore()
    let history = DelayHistoryStore()
    RootTabView()
        .environmentObject(settings)
        .environmentObject(history)
        .environmentObject(FlightStore(settings: settings, history: history))
        .environmentObject(NotificationService.shared)
        .environmentObject(PlusStore())
        .environmentObject(AppRouter())
}
