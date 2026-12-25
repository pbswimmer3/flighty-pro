import SwiftUI

/// Live updates for one flight, on its page: start them, see that they work,
/// stop them. Not there at all without a live data service.
struct LiveCard: View {
    let flight: Flight
    @EnvironmentObject private var live: LiveStore
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var plans: LivePlanStore
    @State private var isWorking = false
    @State private var problem: String?
    @State private var confirmStop = false
    @State private var showsPlan = false

    var body: some View {
        if isShown {
            VStack {
                if let follow = live.follows[flight.id] { following(follow) } else { offer }
            }
            .cardStyle()
            // On what stays, not on the offer: buying turns the one into the
            // other while this page is still open.
            .sheet(isPresented: $showsPlan) { LivePlanView() }
            .closesForLinks($showsPlan)
        }
    }

    private var isShown: Bool {
        // Someone's own key already brings the same things.
        guard live.isAvailable, settings.ownService == nil else { return false }
        return live.follows[flight.id] == nil ? live.canFollow(flight) : !flight.hasFlown()
    }

    // MARK: Not followed

    private var offer: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Live updates", systemImage: "dot.radiowaves.left.and.right")
            Text("The gate, delays, a cancellation and the baggage belt for this flight, as they change.")
                .scaledFont(14).fixedSize(horizontal: false, vertical: true)
            if live.isMonthUsed(for: flight) {
                Text(Self.monthUsed(flight, limit: live.flightsPerMonth)).scaledFont(14, weight: .medium).fixedSize(horizontal: false, vertical: true)
            } else {
                start
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var start: some View {
        if let problem {
            Text(problem).scaledFont(13, weight: .medium).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
        }
        if Self.needsPlan(flight, live: live, plan: plans.plan) {
            button("See Flight Dash Live") { showsPlan = true }
        } else {
            button(isWorking ? "One moment…" : "Follow Live") { Task { await follow() } }.disabled(isWorking)
        }
        Text(Self.price(of: flight, live: live, plan: plans.plan)).scaledFont(13).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .scaledFont(16, weight: .semibold)
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(Theme.onAccent)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    /// Whether following this flight takes a subscription.
    static func needsPlan(_ flight: Flight, live: LiveStore, plan: LivePlanStore.Plan) -> Bool {
        !plan.isActive && live.freeLeft == 0 && !live.isCounted(flight)
    }

    /// What a tap would cost, before the tap.
    static func price(of flight: Flight, live: LiveStore, plan: LivePlanStore.Plan) -> String {
        if plan.isActive {
            return "Part of your subscription: \(live.used(inMonthOf: flight)) of \(live.flightsPerMonth) live flights used for \(Self.month(of: flight))."
                + (live.isCounted(flight) ? " You've followed this flight before, so it doesn't use another one." : "")
        }
        let left = live.isCounted(flight) ? "You've followed this flight before, so it doesn't use another one." : Self.freeFlights(left: live.freeLeft)
        guard case .ended(let date) = plan else { return left }
        return "Your subscription ended on \(date.formatted(date: .abbreviated, time: .omitted)). \(left)"
    }

    /// Without word from the service nobody knows: Apple counts them for an
    /// iPhone, also over a new install of the app.
    static func freeFlights(left: Int?) -> String {
        switch left {
        case nil: "Each iPhone gets \(LiveStore.freeFlights) free live flights. If this one has had them, nothing starts and nothing is charged."
        case 0: "Your \(LiveStore.freeFlights) free live flights are used. Live is a yearly subscription."
        case 1: "Uses your last free live flight."
        case let some?: "Uses one of your \(some) free live flights."
        }
    }

    private func follow() async {
        isWorking = true
        defer { isWorking = false }
        problem = nil
        do {
            try await live.follow(flight)
        } catch {
            let reason = error as? LiveError ?? .unavailable
            problem = reason == .trialUsed && plans.plan.isActive
                ? "The live service couldn't confirm your subscription. Try again in a minute, or restore it in Settings."
                : Self.explain(reason, flight: flight, limit: live.flightsPerMonth)
            if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
    }

    /// What went wrong, and that nothing was lost by it.
    static func explain(_ error: LiveError, flight: Flight, limit: Int) -> String {
        switch error {
        case .trialUsed: "Your free live flights are used."
        case .notFound, .outOfReach: "The live service doesn't know \(flight.displayNumber) on this day and route. Check them against your ticket."
        case .limit: "That's the most live flights and look-ups for one day. Try again tomorrow."
        case .networkLimit: LiveError.tooManyFromHere
        case .monthLimit: monthUsed(flight, limit: limit)
        case let .searchesUsed(limit, again): "\(LiveError.searchesUsed(limit, again)) Until then, this flight keeps its usual times and the aircraft's own signal."
        case .tooMany: "\(LiveStore.mostFollows) flights are followed live already, the most at one time. When one has landed, this one can follow."
        case .noProof: "Apple couldn't confirm this iPhone just now, so live updates can't start. Try again in a while."
        case .budgetUsed: "Live updates are full for this month. Flight Dash goes on following the aircraft's own signal."
        case .guestsFull: "Free live updates are full for everyone right now. A subscription still has room. Flight Dash goes on following the aircraft's own signal."
        case .noPass, .unavailable: "Live updates can't be started right now. Flight Dash goes on following the aircraft's own signal."
        }
    }

    /// The subscription's month is full: what that means for this flight, and
    /// from when on there are more.
    static func monthUsed(_ flight: Flight, limit: Int) -> String {
        let calendar = flight.originCalendar
        let next = calendar.dateInterval(of: .month, for: flight.scheduledDeparture)?.end ?? flight.scheduledDeparture
        var day = Date.FormatStyle.dateTime.month(.wide).day()
        day.timeZone = calendar.timeZone
        return "The \(limit) live flights your subscription includes for \(month(of: flight)) are used. The next \(limit) are for flights leaving from \(next.formatted(day)). This one stays in your list with its usual times and the aircraft's own signal."
    }

    private static func month(of flight: Flight) -> String {
        var month = Date.FormatStyle.dateTime.month(.wide)
        month.timeZone = flight.originCalendar.timeZone
        return flight.scheduledDeparture.formatted(month)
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
            if follow.kind == .paid, case .ended = plans.plan {
                Text("Your subscription has ended. This flight keeps its live updates until it lands.").scaledFont(13).foregroundStyle(Theme.textSecondary)
            }
            Button("Stop Live Updates") { confirmStop = true }.buttonStyle(TextButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog("Stop live updates for \(flight.displayNumber)?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop Live Updates", role: .destructive) { Task { await live.stop(flight.id) } }
        } message: {
            Text("The flight stays in your list, and Flight Dash goes on following the aircraft's own signal.\(afterStopping)")
        }
    }

    /// What stopping doesn't give back.
    private var afterStopping: String {
        switch live.follows[flight.id]?.kind {
        case .free: " Live updates begin two days before departure. From then on the free live flight stays used, and you can follow this same flight again without using another. Before that, it comes back."
        case .paid where plans.plan.isActive: " Live updates begin two days before departure. From then on this flight counts for \(Self.month(of: flight)), and you can follow it again without it counting twice. Before that, it gives its place back."
        default: ""
        }
    }

    private var isWell: Bool { live.isReachable }

    private func state(_ follow: LiveFollow) -> String {
        if !live.isReachable {
            return "The live service can't be reached. Until it can, Flight Dash follows the aircraft's own signal, which has no gates or cancellations."
        }
        if follow.state == .waiting { return "On. Gates and delays start to come in two days before departure." }
        guard let heard = live.lastHeard(of: flight.id) else { return "On." }
        return "On. Last checked \(Date.now.timeIntervalSince(heard) < 60 ? "just now" : Fmt.relative(heard))."
    }
}
