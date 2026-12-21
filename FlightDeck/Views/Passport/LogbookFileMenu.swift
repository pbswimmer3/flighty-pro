import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Take the logbook out as a spreadsheet file, or bring one in.
struct LogbookFileMenu: View {
    @EnvironmentObject private var store: FlightStore
    @State private var isPicking = false
    @State private var result: String?

    private var hasFlights: Bool { store.flights.contains { !$0.isSample } }

    var body: some View {
        Menu {
            Button { isPicking = true } label: { Label("Import CSV", systemImage: "square.and.arrow.down") }
            if hasFlights {
                ShareLink(item: LogbookFile(flights: store.flights), preview: SharePreview("Flight Dash logbook")) {
                    Label("Export CSV", systemImage: "square.and.arrow.up")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Import or export")
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.commaSeparatedText, .plainText]) { picked in
            guard case .success(let url) = picked else { return }
            result = load(url)
        }
        .alert("Import", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(result ?? "")
        }
    }

    private func load(_ url: URL) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { return "That file couldn't be opened." }
        do {
            let found = try FlightLogCSV.read(text)
            return Self.summary(added: store.add(found.flights), of: found)
        } catch {
            return error.localizedDescription
        }
    }

    static func summary(added: Int, of found: FlightLogCSV.Result) -> String {
        func flights(_ count: Int) -> String { "\(count) \(count == 1 ? "flight" : "flights")" }
        var parts = ["Added \(flights(added))."]
        let known = found.flights.count - added
        if known > 0 { parts.append("\(flights(known)) already in your logbook.") }
        if found.unreadable > 0 {
            parts.append("\(found.unreadable) \(found.unreadable == 1 ? "row" : "rows") left out: no flight number, airport or usable date.")
        }
        return parts.joined(separator: " ")
    }
}

private struct LogbookFile: Transferable {
    var flights: [Flight]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data(FlightLogCSV.export($0.flights).utf8) }
            .suggestedFileName("Flight Dash logbook.csv")
    }
}
