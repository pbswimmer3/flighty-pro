import SwiftUI

/// "If this one goes wrong": the next flights on the same route that day, from
/// the bundled timetable, so it works with no signal.
struct BackupFlightsCard: View {
    let flight: Flight
    /// From `backups(for:in:)`, looked up once by the page.
    let options: [UsualFlight]
    /// The page's clock, so the list moves on while someone waits at the gate.
    let now: Date
    @EnvironmentObject private var plus: PlusStore
    @State private var showsPlus = false
    @State private var showsAll = false

    /// Later departures on the same weekday, soonest first.
    static func backups(for flight: Flight, in usual: [UsualFlight]) -> [UsualFlight] {
        let parts = flight.originCalendar.dateComponents([.hour, .minute, .weekday], from: flight.scheduledDeparture)
        let leaves = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return usual.filter {
            $0.departureMinutes > leaves && $0.weekdays.contains(parts.weekday ?? 0)
                && !($0.airlineCode == flight.airlineCode && $0.number == flight.flightNumber)
        }
    }

    /// Without the ones that have usually left by now. A late flight keeps this
    /// card up for hours after its own time.
    static func stillAhead(_ options: [UsualFlight], for flight: Flight, at now: Date) -> [UsualFlight] {
        let calendar = flight.originCalendar
        let today = calendar.startOfDay(for: now), day = calendar.startOfDay(for: flight.scheduledDeparture)
        guard today >= day else { return options }
        guard today == day else { return [] }
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return options.filter { $0.departureMinutes > minutes }
    }

    var body: some View {
        let left = Self.stillAhead(options, for: flight, at: now)
        if !left.isEmpty, !flight.hasFlown(), flight.actualDeparture == nil {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "If this one goes wrong", systemImage: "arrow.triangle.swap")
                if plus.isUnlocked {
                    ForEach(showsAll ? left : Array(left.prefix(5))) { option in row(option) }
                    if left.count > 5, !showsAll {
                        Button("Show all \(left.count)") { showsAll = true }.buttonStyle(TextButtonStyle())
                    }
                    Text("Usual times, not live seats. Ask the airline what's open.")
                        .scaledFont(12).foregroundStyle(Theme.textSecondary)
                } else {
                    Text("\(left.count) later \(left.count == 1 ? "flight" : "flights") usually \(left.count == 1 ? "runs" : "run") to \(flight.destinationIATA) that day.")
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
