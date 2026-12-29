import SwiftUI

/// Home tab: the user's live flights, in Today / Upcoming sections.
///
/// Only flights that haven't been archived yet appear here — a flight retires
/// itself 30 minutes after landing and moves to the Logbook's Past Flights
/// list. See `Flight.archivesAt`.
struct MyFlightsView: View {
    @EnvironmentObject private var store: FlightStore
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        NavigationStack(path: $router.flightsPath) {
            ScrollView {
                // Not lazy on purpose. As a lazy stack the app stopped answering
                // here, laying the rows out again and again; see FullListTests.
                // The list is short: flights still to come and three flown.
                VStack(spacing: 14) {
                    if store.flights.isEmpty {
                        emptyState
                    } else {
                        DemoBanner()

                        section("Today", flights: store.todayFlights, icon: "sun.max.fill")
                        section("Upcoming", flights: store.upcomingFlights, icon: "calendar")

                        if store.todayFlights.isEmpty && store.upcomingFlights.isEmpty {
                            allClearState
                        }

                        // Renders nothing once alerts are decided or the
                        // card was dismissed, so no padding of its own here.
                        AlertsPromptCard()

                        pastFlightsLink
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .navigationTitle("My Flights")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        router.sheet = .add
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .accessibilityLabel("Add Flight")
                }
            }
            .refreshable {
                await store.refreshActive()
            }
            .navigationDestination(for: Flight.self) { flight in
                // An alert or a link swaps one flight for another while a page
                // is open. Without its own identity the page would stay, and
                // take the seat being typed, the aircraft and the question
                // before removing along to the other flight.
                FlightDetailView(flightID: flight.id).id(flight.id)
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, flights: [Flight], icon: String) -> some View {
        if !flights.isEmpty {
            SectionHeader(title: title, systemImage: icon)
                .padding(.top, 6)
            ForEach(flights) { flight in
                NavigationLink(value: flight) {
                    FlightCard(flight: flight)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) {
                        store.remove(flight)
                    } label: {
                        Label("Remove Flight", systemImage: "trash")
                    }
                }
            }
        }
    }

    /// Shown once every tracked flight has been archived — better than an
    /// empty screen that looks like the app lost the user's data.
    private var allClearState: some View {
        ContentUnavailableView {
            Label {
                Text("Nothing in the air")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.green)
            }
        } description: {
            Text("All of your flights are in the past. Add the next one whenever you're ready.").foregroundStyle(Theme.textSecondary)
        } actions: {
            addFlightButton
        }
        .padding(.top, 20)
    }

    /// A peek at the most recent completed flights, with the full log a tap
    /// away in the Logbook.
    @ViewBuilder
    private var pastFlightsLink: some View {
        if !store.pastFlights.isEmpty {
            SectionHeader(title: "Recently Flown", systemImage: "clock.arrow.circlepath")
                .padding(.top, 10)

            ForEach(store.pastFlights.prefix(3)) { flight in
                NavigationLink(value: flight) {
                    PastFlightRow(flight: flight)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) {
                        store.remove(flight)
                    } label: {
                        Label("Remove Flight", systemImage: "trash")
                    }
                }
            }

            NavigationLink {
                PastFlightsView()
            } label: {
                HStack {
                    Text("All \(store.pastFlights.count) past flights")
                        .scaledFont(14, weight: .bold)
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .scaledFont(12, weight: .bold, design: .default)
                        .foregroundStyle(Theme.textTertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label {
                Text("No flights yet")
            } icon: {
                Image(systemName: "airplane.circle.fill")
                    .foregroundStyle(Theme.accent)
            }
        } description: {
            Text("Add one by number, or from a boarding pass, your calendar or a confirmation email.").foregroundStyle(Theme.textSecondary)
        } actions: {
            addFlightButton
            Button("Load Sample Trip") {
                store.addSampleTrip()
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(TextButtonStyle())
        }
        .padding(.top, 60)
    }

    private var addFlightButton: some View {
        Button {
            router.sheet = .add
        } label: {
            Label("Add Flight", systemImage: "plus")
                .font(.headline)
                .padding(.horizontal, 20)
                .frame(minHeight: 44)
                .background(Theme.accent, in: Capsule())
                .foregroundStyle(Theme.onAccent)
        }
        .buttonStyle(.plain)
    }
}
