import StoreKit
import SwiftUI

/// The subscription: what it does, what it costs, and what happens to followed
/// flights when it ends.
struct LivePlanView: View {
    @EnvironmentObject private var plans: LivePlanStore
    @EnvironmentObject private var live: LiveStore
    @Environment(\.dismiss) private var dismiss
    @State private var isBuying = false
    @State private var message: String?
    @State private var managesPlan = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Know before the board does").scaledFont(28, weight: .bold)
                    row("door.left.hand.open", "Gates and belts", "Your gate when it's posted, and again if it moves. The baggage belt when you land.")
                    row("clock.badge.exclamationmark", "Delays and cancellations", "The new time, or that it isn't going, as soon as the airline's data says so.")
                    row("airplane", "Up to \(live.flightsPerMonth) flights a month", "Flights you add are followed without a tap, in the US and abroad, until \(live.flightsPerMonth) that leave in the same month are. More than that stay in your list with their usual times and the aircraft's own signal.")
                    Text("Airlines and airports publish this data, and now and then it is late or wrong. The screens at the airport come first.")
                        .scaledFont(14).foregroundStyle(Theme.textSecondary)

                    state
                    if let message, !plans.plan.isActive { Text(message).scaledFont(14).accessibilityAddTraits(.updatesFrequently) }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("When it ends").scaledFont(15, weight: .semibold)
                        Text("Nothing is deleted. Flights in the air or leaving within two days keep their live updates until they land. Later ones go back to what Flight Dash does for free: usual times, and the aircraft's own signal on the day. After a refund, live updates stop at once.")
                            .scaledFont(14).foregroundStyle(Theme.textSecondary)
                        Text("Separate from Plus, which stays yours either way.").scaledFont(14).foregroundStyle(Theme.textSecondary)
                    }
                    HStack(spacing: 20) {
                        link("Privacy", to: PlusView.privacy)
                        link("Terms", to: PlusView.terms)
                    }
                    .scaledFont(14)
                }
                .padding(24)
            }
            .background(Theme.background)
            .navigationTitle("Flight Dash Live")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } } }
            .manageSubscriptionsSheet(isPresented: $managesPlan)
            .task {
                await plans.refresh()
                await live.checkService()
                await plans.loadProduct()
            }
        }
    }

    @ViewBuilder
    private var state: some View {
        switch plans.plan {
        case .active(let until, let renews):
            Label(renews ? "You have Live. It renews on \(day(until))." : "You have Live until \(day(until)). It won't renew.", systemImage: "checkmark.circle.fill")
                .scaledFont(17, weight: .semibold).foregroundStyle(Theme.green)
            Text("\(live.usedThisMonth) of \(live.flightsPerMonth) live flights used this month.").scaledFont(15)
            Button("Manage or Cancel") { managesPlan = true }.buttonStyle(TextButtonStyle())
        case .ended(let date):
            Text("Your subscription ended on \(day(date)).").scaledFont(15, weight: .semibold)
            purchase
        case .refunded:
            Text("Your subscription was refunded.").scaledFont(15, weight: .semibold)
            purchase
        case .none:
            purchase
        }
    }

    @ViewBuilder
    private var purchase: some View {
        // Nobody should pay for something that can't be delivered today.
        if !live.isReachable || live.isFull {
            Text(live.isFull ? "Live updates are full right now, so they aren't for sale." : "The live service can't be reached right now, so there's nothing to buy yet.").scaledFont(15)
            Button("Try Again") { Task { await live.checkService() } }.buttonStyle(TextButtonStyle())
        } else if let product = plans.product {
            Button { Task { await buy() } } label: {
                Text(isBuying ? "One moment…" : "Subscribe for \(product.displayPrice) a year")
                    .scaledFont(17, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(Theme.onAccent)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(isBuying)
            Text("\(product.displayPrice) each year for up to \(live.flightsPerMonth) live flights a month, charged to your Apple Account until you cancel. Cancel any time in your App Store subscriptions, at least a day before it renews.")
                .scaledFont(14).foregroundStyle(Theme.textSecondary)
        } else if plans.isLoading {
            ProgressView("Checking the price")
        } else {
            Text("Live can't be bought right now. Everything else works without it.").scaledFont(15)
            Button("Try Again") { Task { await plans.loadProduct() } }.buttonStyle(TextButtonStyle())
        }
        Button("Restore Purchase") {
            Task {
                switch await plans.restore() {
                case .found, .cancelled: message = nil
                case .notFound: message = "No running subscription was found for this Apple Account."
                case .failed: message = "The App Store can't be reached right now, so this couldn't be checked. Try again when you're online."
                }
            }
        }
        .buttonStyle(TextButtonStyle())
    }

    private func buy() async {
        isBuying = true
        defer { isBuying = false }
        switch await plans.buy() {
        case .bought, .cancelled: message = nil
        case .pending: message = "Waiting for approval. Live turns on by itself once it's approved."
        case .failed(let reason): message = reason
        }
    }

    private func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

    private func link(_ title: String, to url: URL) -> some View {
        Link(destination: url) {
            Text(title).frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
    }

    private func row(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).scaledFont(20).foregroundStyle(Theme.accent).frame(minWidth: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).scaledFont(17, weight: .semibold)
                Text(detail).scaledFont(15).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
