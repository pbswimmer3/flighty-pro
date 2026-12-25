import SwiftUI

/// Everything an import found, before any of it is added. Flights that are
/// missing something say what, and can't be added until it's filled in.
struct ImportReviewView: View {
    private struct Row: Identifiable {
        let id = UUID()
        var draft: FlightDraft
        var isIncluded: Bool
        /// The times came from the timetable, not from what was imported.
        var usesUsualTimes: Bool
    }

    @EnvironmentObject private var store: FlightStore
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [Row]
    @State private var editing: Row?
    private let onAdded: () -> Void

    init(drafts: [FlightDraft], onAdded: @escaping () -> Void) {
        _rows = State(initialValue: drafts.map { draft in
            var draft = draft
            let usual = OnTimeHistory.shared.flights(airline: draft.airlineCode, number: draft.flightNumber)
            let filled = draft.fillGaps(from: usual)
            return Row(draft: draft, isIncluded: draft.isComplete, usesUsualTimes: filled)
        })
        self.onAdded = onAdded
    }

    private var ready: [Flight] {
        rows.filter(\.isIncluded).compactMap { $0.draft.flight() }.filter { !store.contains(sameLegAs: $0) }
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    ForEach($rows) { $row in
                        Section { rowView($row) }
                    }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(rows.count == 1 ? "Check Flight" : "Check \(rows.count) Flights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(ready.count > 1 ? "Add \(ready.count)" : "Add") {
                        store.add(ready)
                        onAdded()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(ready.isEmpty)
                }
            }
            .sheet(item: $editing) { row in
                FlightFormView(draft: row.draft, onSave: { saved in
                    guard let index = rows.firstIndex(where: { $0.id == row.id }) else { return }
                    rows[index].draft = saved
                    rows[index].isIncluded = saved.isComplete
                    rows[index].usesUsualTimes = false
                })
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: Binding<Row>) -> some View {
        let draft = row.wrappedValue.draft
        let flight = draft.flight()
        Toggle(isOn: row.isIncluded) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(draft.airlineCode) \(draft.flightNumber)").scaledFont(17, weight: .semibold)
                Text("\(draft.originIATA.isEmpty ? "?" : draft.originIATA) to \(draft.destinationIATA.isEmpty ? "?" : draft.destinationIATA)")
                    .scaledFont(15)
                if let flight {
                    Text("\(day(of: flight)), \(Fmt.time(flight.scheduledDeparture, airportIATA: flight.originIATA)) to \(Fmt.time(flight.scheduledArrival, airportIATA: flight.destinationIATA))")
                        .scaledFont(14)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
                if let note = note(for: row.wrappedValue, flight: flight) {
                    Text(note)
                        .scaledFont(13, weight: .medium)
                        .foregroundStyle(Theme.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .disabled(flight.map(store.contains(sameLegAs:)) ?? true)
        Button(flight == nil ? "Fill In What's Missing" : "Change Details") { editing = row.wrappedValue }
    }

    /// With the year when it isn't this one: an old pass doesn't print one, so
    /// it is the app's reading that needs checking.
    private func day(of flight: Flight) -> String {
        let isThisYear = flight.departureYear == FlightDraft.phoneCalendar.component(.year, from: .now)
        let zone = flight.originAirport?.timeZone
        return isThisYear ? Fmt.dayAndDate(flight.scheduledDeparture, tz: zone) : Fmt.fullDate(flight.scheduledDeparture, tz: zone)
    }

    private func note(for row: Row, flight: Flight?) -> String? {
        guard let flight else {
            let missing = [(row.draft.originIATA.count != 3 || row.draft.destinationIATA.count != 3, "airports"),
                           (row.draft.day == nil, "date"),
                           (row.draft.departure == nil || row.draft.arrival == nil, "times")]
                .filter(\.0).map(\.1)
            return missing.isEmpty ? "Something doesn't add up. Check the details." : "Missing: \(missing.joined(separator: ", "))"
        }
        if store.contains(sameLegAs: flight) { return "Already in your list." }
        return row.usesUsualTimes ? "Usual times for this flight. Check them against your ticket." : nil
    }
}
