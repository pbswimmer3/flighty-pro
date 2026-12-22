import SwiftUI

/// "If this one goes wrong": the next flights on the same route that day, from
/// the bundled timetable, so it works with no signal.
struct BackupFlightsCard: View {
    let flight: Flight
    /// From `backups(for:in:)`, looked up once by the page.
    let options: [UsualFlight]
    @EnvironmentObject private var plus: PlusStore
    @State private var showsPlus = false

    /// Later departures on the same weekday, soonest first.
    static func backups(for flight: Flight, in usual: [UsualFlight]) -> [UsualFlight] {
        let parts = flight.originCalendar.dateComponents([.hour, .minute, .weekday], from: flight.scheduledDeparture)
        let leaves = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return usual.filter {
            $0.departureMinutes > leaves && $0.weekdays.contains(parts.weekday ?? 0)
                && !($0.airlineCode == flight.airlineCode && $0.number == flight.flightNumber)
        }
    }

    var body: some View {
        if !options.isEmpty, !flight.hasFlown(), flight.actualDeparture == nil {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "If this one goes wrong", systemImage: "arrow.triangle.swap")
                if plus.isUnlocked {
                    ForEach(options.prefix(5)) { option in row(option) }
                    Text("Usual times, not live seats. Ask the airline what's open.")
                        .scaledFont(12).foregroundStyle(Theme.textSecondary)
                } else {
                    Text("\(options.count) later \(options.count == 1 ? "flight" : "flights") usually \(options.count == 1 ? "runs" : "run") to \(flight.destinationIATA) that day.")
                        .scaledFont(14)
                    Button("See them with Plus") { showsPlus = true }.buttonStyle(TextButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
            .sheet(isPresented: $showsPlus) { PlusView() }
            .closesForLinks($showsPlus)
        }
    }

    private func row(_ option: UsualFlight) -> some View {
        let clock = FlightDraft.Clock(minutesAfterMidnight: option.departureMinutes)
        let time = Calendar.current.date(from: DateComponents(year: 2001, month: 7, day: 1, hour: clock.hour, minute: clock.minute)) ?? .now
        return HStack {
            Text(time, style: .time).monospacedDigit().scaledFont(15, weight: .semibold)
            Text("\(option.airlineCode) \(option.number)").scaledFont(15)
            Spacer()
            Text("\(Int((option.record.chanceOnTime * 100).rounded()))% on time").scaledFont(14).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}
