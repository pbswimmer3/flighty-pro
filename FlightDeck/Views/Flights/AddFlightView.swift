import SwiftUI

/// Sheet for adding a flight: by number and date, or out of something the user
/// already has (`ImportSection`), or typed in by hand.
///
/// Whatever finds the flight, times that nobody confirmed for that exact date
/// go through `FlightFormView` first, next to a request to check the ticket.
struct AddFlightView: View {
    @EnvironmentObject private var store: FlightStore
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var live: LiveStore
    @Environment(\.dismiss) private var dismiss

    @State private var flightNumber = ""
    @State private var date = Date.now
    @State private var isSearching = false
    @State private var results: [Flight] = []
    @State private var message: String?
    @State private var route: FlightRouteService.Route?
    @State private var form: FormRequest?
    @StateObject private var importing = FlightImport()
    @State private var didAdd = false

    private struct FormRequest: Identifiable {
        let id = UUID()
        var draft: FlightDraft
        var hint: String?
    }

    private var designator: FlightDesignator? { FlightDesignator(flightNumber) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    searchSection
                    if !results.isEmpty { resultsSection }
                    ImportSection(work: importing)
                    manualSection
                    if store.flights.isEmpty { sampleSection }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add Flight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            // Closing this screen from inside a child's dismissal is racy;
            // `onDismiss` lets the inner sheet finish first.
            .sheet(item: $form, onDismiss: closeIfAdded) { request in
                FlightFormView(draft: request.draft, hint: request.hint, onAdded: { didAdd = true })
            }
            .sheet(item: $importing.found, onDismiss: closeIfAdded) { found in
                ImportReviewView(drafts: found.drafts, onAdded: { didAdd = true })
            }
            .importPages(importing)
            // Results belong to the number and day they were searched for.
            .onChange(of: flightNumber) { reset() }
            .onChange(of: date) { reset() }
            // Worth asking as soon as there is a plausible number: by the time
            // the search comes up empty, the form can already know the route.
            // `task(id:)` cancels the last one on each keystroke.
            .task(id: flightNumber) {
                route = nil
                guard designator != nil else { return }
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                let found = await FlightRouteService.shared.route(for: flightNumber)
                if !Task.isCancelled { route = found }
            }
        }
    }

    // MARK: - Sections

    private var searchSection: some View {
        Section {
            TextField("Flight number, like DL 482", text: $flightNumber)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .scaledFont(17, weight: .semibold)
                .submitLabel(.search)
                .onSubmit { Task { await search() } }
            DatePicker("Date", selection: $date, displayedComponents: .date)
            Button {
                Task { await search() }
            } label: {
                if isSearching {
                    HStack(spacing: 8) { ProgressView(); Text("Looking…") }
                } else {
                    Label("Find Flight", systemImage: "magnifyingglass")
                }
            }
            .disabled(designator == nil || isSearching)
        } footer: {
            if let message {
                Text(message).foregroundStyle(Theme.textPrimary)
            } else if settings.ownService == nil, !live.isAvailable {
                Text("Finds flights within the US on \(OnTimeHistory.airlineNames). For any other flight, import it or enter it below.").foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var resultsSection: some View {
        Section {
            ForEach(results) { flight in
                Button { choose(flight) } label: { resultRow(flight) }
            }
        } header: {
            Text(results.count == 1 ? "Found" : "Which leg?").foregroundStyle(Theme.textSecondary)
        } footer: {
            if let note = results.lazy.compactMap({ OnDeviceProvider.weekdayNote(for: $0) }).first {
                Text(note).foregroundStyle(Theme.textPrimary)
            } else if results.contains(where: { $0.source == .timetable }) {
                Text("Usual times, from US government records for \(OnTimeHistory.shared.coverage). You can check them against your ticket next.").foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var manualSection: some View {
        Section {
            Button {
                form = FormRequest(draft: manualDraft, hint: route == nil ? nil : "The route is where this number usually flies. Check it's your flight.")
            } label: {
                Label("Enter It Yourself", systemImage: "square.and.pencil")
            }
        } footer: {
            if let route { Text("\(route.displayNumber ?? flightNumber) usually flies \(route.arrow).").foregroundStyle(Theme.textSecondary) }
        }
    }

    private var sampleSection: some View {
        Section {
            Button {
                store.addSampleTrip()
                dismiss()
            } label: {
                Label("Look Around With a Sample Trip", systemImage: "wand.and.stars")
            }
        } footer: {
            Text("Four made-up flights, labelled as samples. They disappear when you add a real one.").foregroundStyle(Theme.textSecondary)
        }
    }

    private func resultRow(_ flight: Flight) -> some View {
        HStack(spacing: 12) {
            AirlineBadge(code: flight.airlineCode, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(flight.originIATA) to \(flight.destinationIATA)")
                    .scaledFont(16, weight: .semibold)
                    .foregroundStyle(Theme.textPrimary)
                Text("\(Fmt.time(flight.scheduledDeparture, airportIATA: flight.originIATA)) to \(Fmt.time(flight.scheduledArrival, airportIATA: flight.destinationIATA)), \(Fmt.dayAndDate(flight.scheduledDeparture, tz: flight.originAirport?.timeZone))")
                    .scaledFont(13)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                if let reference = flight.projectedFrom {
                    Text("Times copied from \(Fmt.dayAndDate(reference, tz: flight.originAirport?.timeZone))")
                        .scaledFont(13)
                        .foregroundStyle(Theme.orange)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .scaledFont(13, weight: .semibold)
                .foregroundStyle(Theme.textTertiary)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Actions

    private var manualDraft: FlightDraft {
        var draft = FlightDraft()
        if let designator {
            draft.airlineCode = AirlineDirectory.airline(icao: designator.airlineCode)?.iata ?? designator.airlineCode
            draft.flightNumber = designator.number
        }
        draft.day = FlightDraft.phoneCalendar.dateComponents([.year, .month, .day], from: date)
        // A number that covers several legs doesn't say which one is theirs.
        if let route, route.isSingleLeg {
            draft.originIATA = route.origin.iata
            draft.destinationIATA = route.destination.iata
            draft.callSign = route.callsignICAO
        }
        return draft
    }

    private func choose(_ flight: Flight) {
        guard flight.source == .timetable else {
            store.add([flight])
            dismiss()
            return
        }
        form = FormRequest(draft: FlightDraft(editing: flight),
                           hint: OnDeviceProvider.weekdayNote(for: flight)
                               ?? "These are the usual times for \(flight.displayNumber). Check them against your ticket.")
    }

    private func reset() {
        results = []
        message = nil
    }

    private func closeIfAdded() {
        if didAdd { dismiss() }
    }

    private func search() async {
        guard designator != nil, !isSearching else { return }
        reset()
        isSearching = true
        defer { isSearching = false }
        let asked = (flightNumber, date)
        do {
            let found = try await settings.searchProvider.searchFlights(number: flightNumber, date: date)
            guard asked == (flightNumber, date) else { return }
            results = found
        } catch {
            guard asked == (flightNumber, date) else { return }
            message = error.localizedDescription
        }
    }
}
