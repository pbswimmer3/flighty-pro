import SwiftUI

/// Settings, for the live service: whether it works, the subscription, and
/// deleting what the service holds. Not there without a service.
struct LiveSettingsSection: View {
    @EnvironmentObject private var live: LiveStore
    @EnvironmentObject private var plans: LivePlanStore
    @EnvironmentObject private var settings: SettingsStore
    @State private var showsPlan = false
    @State private var confirmForget = false
    @State private var result: String?

    var body: some View {
        if live.isAvailable, settings.ownService == nil || plans.plan.isActive {
            Section {
                // Pages and questions hang on one row each. On the section, every
                // row would get them.
                Button { showsPlan = true } label: { LabeledContent("Flight Dash Live") { Text(plan) } }
                    .sheet(isPresented: $showsPlan) { LivePlanView() }
                    .closesForLinks($showsPlan)
                LabeledContent("Live data") { Text(state) }
                LabeledContent("Flights followed live") { Text("\(live.follows.count)").monospacedDigit() }
                if plans.plan.isActive {
                    LabeledContent("Live flights this month") { Text("\(live.usedThisMonth) of \(live.flightsPerMonth)").monospacedDigit() }
                } else if let left = live.freeLeft {
                    LabeledContent("Free live flights left") { Text("\(left)").monospacedDigit() }
                }
                if live.isKnown {
                    Button(role: .destructive) { confirmForget = true } label: {
                        Label("Delete My Live Data", systemImage: "icloud.slash").foregroundStyle(Theme.red)
                    }
                    .confirmationDialog("Delete your live data?", isPresented: $confirmForget, titleVisibility: .visible) {
                        Button("Delete My Live Data", role: .destructive) {
                            Task { result = await live.forgetMe() ? "Deleted." : "The live service can't be reached. Nothing was deleted; try again later." }
                        }
                    } message: {
                        Text("Live updates stop for every flight. Your flights stay in the app. Live flights already used stay counted, free ones and this month's. A subscription goes on until you cancel it with Apple: flights you add from then on are followed again.")
                    }
                }
                if let result { Text(result).font(.footnote) }
            } header: {
                Text("Live updates").foregroundStyle(Theme.textSecondary)
            } footer: {
                Text("For live updates, the numbers and dates of flights you follow or look up go to Flight Dash's own service, with a random number for this copy of the app. Never your name, seat or notes. A flight is deleted there two days after it lands; the automatic backup of our host keeps a copy for up to 30 days more. Before you follow or look up a flight, nothing about you is sent.")
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var plan: String {
        switch plans.plan {
        case .active(let until, let renews): "\(renews ? "Renews" : "Ends") \(until.formatted(date: .abbreviated, time: .omitted))"
        case .ended: "Ended"
        case .refunded: "Refunded"
        case .none: "See what's in it"
        }
    }

    private var state: String {
        if !live.isReachable { return "Can't be reached" }
        if live.isFull { return "Limit reached" }
        return live.isKnown ? "Working" : "Not in use"
    }
}
