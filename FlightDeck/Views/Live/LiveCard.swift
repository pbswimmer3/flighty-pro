import SwiftUI

/// Live updates for one flight, on its page: start them, see that they work,
/// stop them. Not there at all without a live data service.
struct LiveCard: View {
    let flight: Flight
    @EnvironmentObject private var live: LiveStore
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var store: FlightStore
    @State private var isWorking = false
    @State private var problem: String?
    @State private var confirmStop = false

    var body: some View {
        // Someone's own key already brings the same things.
        if settings.ownService == nil {
            if let follow = live.follows[flight.id], live.isAvailable {
                if !flight.hasFlown() { following(follow).cardStyle() }
            } else if live.canFollow(flight) {
                offer.cardStyle()
            }
        }
    }

    // MARK: Not followed

    private var offer: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Live updates", systemImage: "dot.radiowaves.left.and.right")
            Text("The gate, delays, a cancellation and the baggage belt for this flight, as they change.")
                .scaledFont(14).fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem).scaledFont(13, weight: .medium).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
            Button { Task { await start() } } label: {
                Text(isWorking ? "One moment…" : "Follow Live")
                    .scaledFont(16, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(Theme.onAccent)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func start() async {
        isWorking = true
        defer { isWorking = false }
        problem = nil
        do {
            if let first = try await live.follow(flight) { store.beginLive(first) }
        } catch {
            problem = Self.explain(error as? LiveError ?? .unavailable, flight: flight)
            if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
    }

    /// What went wrong, and that nothing was lost by it.
    static func explain(_ error: LiveError, flight: Flight) -> String {
        switch error {
        case .trialUsed: "Your free live flights are used."
        case .notFound, .outOfReach: "The live service doesn't know \(flight.displayNumber) on this day and route. Check them against your ticket."
        case .limit: "That's the most live flights for today. Try again tomorrow."
        case .noProof: "Apple couldn't confirm this iPhone just now, so live updates can't start. Try again in a while."
        case .budgetUsed: "Live updates are full for this month. Flight Dash goes on following the aircraft's own signal."
        case .noPass, .unavailable: "Live updates can't be started right now. Flight Dash goes on following the aircraft's own signal."
        }
    }

    // MARK: Followed

    private func following(_ follow: LiveFollow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Live updates", systemImage: "dot.radiowaves.left.and.right")
            Label {
                Text(state(follow)).scaledFont(14).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: isWell ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(isWell ? Theme.green : Theme.orange)
            }
            if let credit = live.credits[flight.id] {
                Link("Flight data from \(credit)", destination: URL(string: "https://www.avinor.no")!)
                    .scaledFont(12).foregroundStyle(Theme.textSecondary)
            }
            Button("Stop Live Updates") { confirmStop = true }.buttonStyle(TextButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog("Stop live updates for \(flight.displayNumber)?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop Live Updates", role: .destructive) { Task { await live.stop(flight.id) } }
        } message: {
            Text("The flight stays in your list, and Flight Dash goes on following the aircraft's own signal.")
        }
    }

    private var isWell: Bool { live.isReachable }

    private func state(_ follow: LiveFollow) -> String {
        if !live.isReachable {
            return "The live service can't be reached. Until it can, Flight Dash follows the aircraft's own signal, which has no gates or cancellations."
        }
        if follow.state == .waiting { return "On. Gates and delays start to come in two days before departure." }
        guard let heard = live.lastHeard(of: flight.id) else { return "On." }
        return "On. Last checked \(Fmt.relative(heard))."
    }
}
