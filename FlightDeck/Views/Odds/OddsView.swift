import SwiftUI

/// Tools for before the trip: which flight on a route tends to arrive on time,
/// and whether a connection is long enough.
struct OddsView: View {
    @EnvironmentObject private var plus: PlusStore
    @State private var origin = ""
    @State private var destination = ""
    @State private var comparison: RouteComparison?
    @State private var message: String?
    @State private var showsPlus = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        airportField("From", text: $origin)
                        airportField("To", text: $destination)
                        Button("Compare Flights", action: compare)
                            .disabled(origin.count != 3 || destination.count != 3 || origin == destination)
                    } header: {
                        Text("Before you book").foregroundStyle(Theme.textSecondary)
                    } footer: {
                        Text(message ?? allowance).foregroundStyle(Theme.textSecondary)
                    }
                    Section {
                        NavigationLink { ConnectionView() } label: {
                            Label("Check a Connection", systemImage: "arrow.triangle.branch")
                        }
                    } header: {
                        Text("Between two flights").foregroundStyle(Theme.textSecondary)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Odds")
            .navigationDestination(item: $comparison) { RouteComparisonView(comparison: $0) }
            .sheet(isPresented: $showsPlus) { PlusView() }
            .closesForLinks($showsPlus)
        }
    }

    private var allowance: String {
        let scope = "How often each flight really arrived on time. Flights within the US only."
        guard !plus.isUnlocked else { return scope }
        let left = plus.comparisonsLeft
        return left == 0 ? "\(scope) You've used your free routes. More come with Plus."
            : "\(scope) \(left) free \(left == 1 ? "route" : "routes") left, then it's part of Plus."
    }

    private func airportField(_ label: String, text: Binding<String>) -> some View {
        LabeledContent {
            TextField("Code", text: text)
                .scaledFont(20, weight: .semibold)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityLabel("\(label) airport code")
                .onChange(of: text.wrappedValue) { _, new in
                    text.wrappedValue = String(new.uppercased().filter(\.isLetter).prefix(3))
                    message = nil
                }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                if let city = AirportDatabase.shared.airport(iata: text.wrappedValue)?.city {
                    Text(city).scaledFont(13).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private func compare() {
        // Look first, count second: a route with no records must not use up a
        // free comparison.
        guard let found = RouteComparison(from: origin, to: destination) else {
            message = "No nonstop flights from \(origin) to \(destination) in the US records."
            return
        }
        guard plus.useComparison(from: origin, to: destination) else { showsPlus = true; return }
        message = nil
        comparison = found
    }
}

/// The regular nonstop flights on a route, best on-time record first.
struct RouteComparison: Hashable {
    struct Entry: Identifiable, Hashable {
        var flight: UsualFlight
        /// The flight's own record steadied by its route's, so eight lucky
        /// flights don't outrank three hundred good ones. Only for the order:
        /// what is shown is `flight.record`, the plain count.
        var odds: DelayProfile
        var id: UsualFlight.ID { flight.id }
    }

    var origin: String
    var destination: String
    var entries: [Entry]

    init?(from origin: String, to destination: String, history: OnTimeHistory = .shared) {
        let entries = history.flights(from: origin, to: destination).map { flight in
            Entry(flight: flight, odds: history.profile(
                airline: flight.airlineCode, number: flight.number, from: origin, to: destination,
                departureHour: flight.departureMinutes / 60, month: nil)?.profile ?? flight.record)
        }
        guard !entries.isEmpty else { return nil }
        self.origin = origin
        self.destination = destination
        self.entries = Self.ranked(entries)
    }

    static func ranked(_ entries: [Entry]) -> [Entry] {
        entries.sorted {
            $0.odds.chanceOnTime != $1.odds.chanceOnTime
                ? $0.odds.chanceOnTime > $1.odds.chanceOnTime
                : $0.flight.departureMinutes < $1.flight.departureMinutes
        }
    }
}

struct RouteComparisonView: View {
    let comparison: RouteComparison
    @State private var byTime = false
    private let today = FlightDraft.phoneCalendar.dateComponents([.year, .month, .day], from: .now)

    private var entries: [RouteComparison.Entry] {
        byTime ? comparison.entries.sorted { $0.flight.departureMinutes < $1.flight.departureMinutes } : comparison.entries
    }

    var body: some View {
        List {
            Group {
                Section {
                    Picker("Sort", selection: $byTime) {
                        Text("Most reliable").tag(false)
                        Text("Departure time").tag(true)
                    }
                    .pickerStyle(.segmented)
                    ForEach(entries) { row($0) }
                } footer: {
                    Text("On time means under 15 minutes late. A flight with a short record is ranked nearer the route's average. US Bureau of Transportation Statistics, \(OnTimeHistory.shared.coverage). Times are the usual ones, so check them when you book.").foregroundStyle(Theme.textSecondary)
                }
            }
            .listRowBackground(Theme.card)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("\(comparison.origin) to \(comparison.destination)")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ entry: RouteComparison.Entry) -> some View {
        let flight = entry.flight
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(flight.airlineCode) \(flight.number)").scaledFont(17, weight: .semibold)
                Text("\(clock(flight.departureMinutes)) to \(clock(flight.arrivalClock(on: today).minutesAfterMidnight))")
                    .scaledFont(14).monospacedDigit().foregroundStyle(Theme.textSecondary)
                Text("\(Int(flight.record.total).formatted()) flights, \(flight.record.chanceCancelled == 0 ? "none" : share(flight.record.chanceCancelled, places: 1)) cancelled")
                    .scaledFont(13).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(share(flight.record.chanceOnTime, places: 0)).scaledFont(22, weight: .semibold).monospacedDigit()
                Text("on time").scaledFont(13).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func share(_ value: Double, places: Int) -> String {
        value.formatted(.percent.precision(.fractionLength(places)))
    }

    private func clock(_ minutes: Int) -> String {
        let time = FlightDraft.Clock(minutesAfterMidnight: minutes)
        let date = Calendar.current.date(from: DateComponents(year: 2001, month: 7, day: 1, hour: time.hour, minute: time.minute))
        return (date ?? .now).formatted(date: .omitted, time: .shortened)
    }
}
