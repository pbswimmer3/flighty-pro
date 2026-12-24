import SwiftUI

/// Launch-argument harness for cloud screenshots (see scripts/capture_screens.py
/// and the `screenshots` workflow in codemagic.yaml).
///
/// Inert unless the app is launched with `-FDScreenshot <scene>`. In that mode:
/// the sample trip is loaded, no permission prompt is ever shown, and the root
/// view jumps straight to the requested scene.
///
/// To add a scene: add a case, give it a `tab` (or `.none` if it needs a
/// standalone screen), and handle it in `ScreenshotRoot.body` if standalone.
enum ScreenshotMode {

    enum Scene: String, CaseIterable {
        case welcome, add, plus, compare
        case flights, odds, detail, tracking, passport, airports, airportTraffic, delays, connection, settings
        // `forecast` is deliberately absent: FlightDetailView has no scroll
        // anchor for the forecast card, and adding one means editing a view.

        /// Tab to select, or nil when the scene is a standalone screen.
        var tab: Int? {
            switch self {
            case .flights: 0
            case .passport: 1
            case .odds: 3
            case .settings: 4
            case .welcome, .add, .plus, .compare: nil
            case .connection, .detail, .tracking, .airports, .airportTraffic, .delays: nil
            }
        }

        /// Scenes that read the logbook totals get ~10 extra past flights.
        var showsPastFlights: Bool { self == .passport || self == .delays }
    }

    /// The requested scene, parsed once from the process arguments.
    static let scene: Scene? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-FDScreenshot"), i + 1 < args.count else { return nil }
        return Scene(rawValue: args[i + 1])
    }()

    static var isActive: Bool { scene != nil }

    /// Call right after the store is built. In-memory only, screenshot mode only:
    /// without a scene, every start would put made-up flights in someone's list.
    @MainActor
    static func seed(_ store: FlightStore, for scene: Scene? = ScreenshotMode.scene) {
        guard let scene else { return }
        store.seedScreenshotFlights(DemoFlightProvider.sampleFlights())
        guard scene.showsPastFlights else { return }
        store.seedScreenshotFlights(DemoFlightProvider.screenshotPastFlights())
    }

}

/// Standalone screens for scenes that are normally reached by tapping.
struct ScreenshotRoot: View {
    let scene: ScreenshotMode.Scene
    @EnvironmentObject private var store: FlightStore

    private var inAir: Flight? {
        store.flights.first { $0.effectivePhase.isAirborne } ?? store.flights.first
    }

    var body: some View {
        NavigationStack {
            switch scene {
            case .detail:
                if let f = inAir { FlightDetailView(flightID: f.id) }
            case .tracking:
                if let f = inAir { TrackingScene(flight: f) }
            case .airports:
                if let a = AirportDatabase.shared.airport(iata: "JFK") { AirportDetailView(airport: a) }
            case .airportTraffic:
                if let a = AirportDatabase.shared.airport(iata: "JFK") { AirportTrafficView(airport: a) }
            case .connection:
                ConnectionView()
            case .compare:
                if let route = RouteComparison(from: "SFO", to: "JFK") { RouteComparisonView(comparison: route) }
            // These bring their own navigation bar, so they stand as sheets do.
            case .welcome:
                Color.clear.sheet(isPresented: .constant(true)) { WelcomeView() }
            case .add:
                Color.clear.sheet(isPresented: .constant(true)) { AddFlightView() }
            case .plus:
                Color.clear.sheet(isPresented: .constant(true)) { PlusView() }
            case .delays:
                DelayTrackerView(stats: store.passport())
            default:
                EmptyView()
            }
        }
    }
}

private struct TrackingScene: View {
    let flight: Flight
    @StateObject private var tracker = AircraftTracker()

    var body: some View {
        FlightTrackingMapView(flight: flight, tracker: tracker, initialScope: .route)
            .onAppear { if let cs = flight.callSign { tracker.start(callSign: cs) } }
    }
}
