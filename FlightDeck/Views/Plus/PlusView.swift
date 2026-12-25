import SwiftUI

/// The purchase screen. Says what is included, where it works and what it
/// costs, and closes with one tap.
struct PlusView: View {
    @EnvironmentObject private var plus: PlusStore
    @Environment(\.dismiss) private var dismiss
    @State private var isBuying = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("See how your options have done").scaledFont(28, weight: .bold)
                    row("list.number", "Compare the flights on a route", "The regular nonstops side by side: how often each arrived on time and how often it was cancelled, over the past year.")
                    row("arrow.triangle.swap", "See your backups", "The next flights on your route, ready if yours goes wrong. Works offline.")
                    Text("Past records are a guide, not a promise. Weather and the time of day matter more than the flight number.")
                        .scaledFont(14).foregroundStyle(Theme.textSecondary)
                    Text("Covers flights within the US, using US government records. Everything else in Flight Dash stays free.")
                        .scaledFont(14).foregroundStyle(Theme.textSecondary)
                    if plus.isUnlocked {
                        Label("You have Plus. Thank you.", systemImage: "checkmark.circle.fill")
                            .scaledFont(17, weight: .semibold).foregroundStyle(Theme.green)
                    } else {
                        purchase
                    }
                    if let message, !plus.isUnlocked { Text(message).scaledFont(14).accessibilityAddTraits(.updatesFrequently) }
                    HStack(spacing: 20) {
                        link("Privacy", to: Self.privacy)
                        link("Terms", to: Self.terms)
                    }
                    .scaledFont(14)
                }
                .padding(24)
            }
            .background(Theme.background)
            .navigationTitle("Flight Dash Plus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } } }
            .task { await plus.loadProduct() }
        }
    }

    @ViewBuilder
    private var purchase: some View {
        if let product = plus.product {
            Button { Task { await buy() } } label: {
                Text(isBuying ? "One moment…" : "Buy for \(product.displayPrice)")
                    .scaledFont(17, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(Theme.onAccent)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(isBuying)
            Text("One payment. Not a subscription. Shared with your Family Sharing group.")
                .scaledFont(14).foregroundStyle(Theme.textSecondary)
        } else if plus.isLoading {
            ProgressView("Checking the price")
        } else {
            // No signal, or the App Store has nothing to sell yet: StoreKit
            // doesn't say which.
            Text("Plus can't be bought right now. Everything else works without it.").scaledFont(15)
            Button("Try Again") { Task { await plus.loadProduct() } }.buttonStyle(TextButtonStyle())
        }
        Button("Restore Purchase") {
            Task {
                switch await plus.restore() {
                case .found, .cancelled: message = nil
                case .notFound: message = "No earlier purchase was found for this Apple Account."
                case .failed: message = "The App Store can't be reached right now, so this couldn't be checked. Try again when you're online."
                }
            }
        }
        .buttonStyle(TextButtonStyle())
    }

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

    private func buy() async {
        isBuying = true
        defer { isBuying = false }
        switch await plus.buy() {
        case .bought, .cancelled: message = nil
        case .pending: message = "Waiting for approval. Plus turns on by itself once it's approved."
        case .failed(let reason): message = reason
        }
    }

    static let privacy = URL(string: "https://pbswimmer3.github.io/flight-dash/privacy/")!
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
