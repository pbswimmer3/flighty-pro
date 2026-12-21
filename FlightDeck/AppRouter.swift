import SwiftUI

/// Where the app is, for everything that can send someone there from outside:
/// widgets, the Live Activity, alerts, and files opened with the app.
@MainActor
final class AppRouter: ObservableObject {
    /// One screen over the tabs at a time. Setting another replaces it.
    enum Sheet: Identifiable {
        case welcome
        case add
        case review(ImportedFlights)

        var id: String {
            switch self {
            case .welcome: "welcome"
            case .add: "add"
            case .review(let found): found.id.uuidString
            }
        }
    }

    enum Link: Equatable {
        case flight(UUID)
        case add
        case file(URL)
    }

    @Published var tab = ScreenshotMode.scene?.tab ?? 0
    @Published var flightsPath = NavigationPath()
    @Published var sheet: Sheet?
    /// Why an opened file led nowhere.
    @Published var problem: String?

    /// `nil` for anything the app didn't write itself.
    nonisolated static func link(from url: URL) -> Link? {
        if url.isFileURL { return .file(url) }
        guard url.scheme?.lowercased() == "flightdash" else { return nil }
        switch url.host()?.lowercased() {
        case "add": return .add
        case "flight": return UUID(uuidString: url.lastPathComponent).map(Link.flight)
        default: return nil
        }
    }

    func open(_ url: URL, in store: FlightStore) {
        switch Self.link(from: url) {
        case .add:
            tab = 0
            sheet = .add
        case .flight(let id):
            show(flight: id, in: store)
        case .file(let url):
            do { sheet = .review(ImportedFlights(drafts: try FlightImporter.drafts(fromFile: url))) }
            catch { problem = error.localizedDescription }
            // iOS hands over a copy, and a pass holds a name and a booking code.
            if url.deletingLastPathComponent().lastPathComponent == "Inbox" {
                try? FileManager.default.removeItem(at: url)
            }
        case nil:
            break
        }
    }

    func show(flight id: UUID, in store: FlightStore) {
        tab = 0
        sheet = nil
        // Deleted since the widget was drawn: the list is still the right place.
        guard let flight = store.flights.first(where: { $0.id == id }) else {
            flightsPath = NavigationPath()
            return
        }
        flightsPath = NavigationPath([flight])
    }
}
