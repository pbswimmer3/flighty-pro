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
    /// Counts links from outside, so a screen's own sheet can get out of the
    /// way (`closesForLinks`). iOS shows one sheet at a time and drops the rest.
    @Published private(set) var linksOpened = 0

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
        let link = Self.link(from: url)
        if link != nil { linksOpened += 1 }
        switch link {
        case .add:
            tab = 0
            afterSheetsClose { $0.sheet = .add }
        case .flight(let id):
            show(flight: id, in: store)
        case .file(let url):
            let read = Result { try FlightImporter.drafts(fromFile: url) }
            afterSheetsClose {
                switch read {
                case .success(let drafts): $0.sheet = .review(ImportedFlights(drafts: drafts))
                case .failure(let error): $0.problem = error.localizedDescription
                }
            }
            // iOS hands over a copy, and a pass holds a name and a booking code.
            if url.deletingLastPathComponent().lastPathComponent == "Inbox" {
                try? FileManager.default.removeItem(at: url)
            }
        case nil:
            break
        }
    }

    /// A sheet or an alert can't open while another sheet is still closing.
    private func afterSheetsClose(_ present: @escaping @MainActor (AppRouter) -> Void) {
        sheet = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if let self { present(self) }
        }
    }

    func show(flight id: UUID, in store: FlightStore) {
        tab = 0
        sheet = nil
        linksOpened += 1
        // Deleted since the widget was drawn: the list is still the right place.
        guard let flight = store.flights.first(where: { $0.id == id }) else {
            flightsPath = NavigationPath()
            return
        }
        flightsPath = NavigationPath([flight])
    }
}

extension View {
    /// Closes this screen's own sheet when a widget, an alert or a file opens
    /// something else, which would otherwise open underneath it or not at all.
    func closesForLinks(_ isShown: Binding<Bool>) -> some View { modifier(ClosesForLinks(isShown: isShown)) }
}

private struct ClosesForLinks: ViewModifier {
    @EnvironmentObject private var router: AppRouter
    @Binding var isShown: Bool

    func body(content: Content) -> some View {
        content.onChange(of: router.linksOpened) { isShown = false }
    }
}
