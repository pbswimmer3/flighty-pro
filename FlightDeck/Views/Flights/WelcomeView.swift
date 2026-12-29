import SwiftUI

/// The one-time first-run sheet: what the app does, what it can't, and one
/// button that goes straight to adding a flight.
struct WelcomeView: View {
    var onAdd: () -> Void = {}
    @EnvironmentObject private var live: LiveStore

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    Image(systemName: "airplane.circle.fill")
                        .scaledFont(72, design: .default)
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                    Text("Welcome to Flight Dash")
                        .scaledFont(28, weight: .heavy)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text("No account and no setup. Add a flight and it's ready.")
                        .scaledFont(15, weight: .medium)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 12)

                VStack(alignment: .leading, spacing: 18) {
                    featureRow(icon: "airplane",
                               title: "Track your flight",
                               detail: "The aircraft on a map, a countdown to boarding, and when you'll really land.")
                    featureRow(icon: "chart.line.uptrend.xyaxis",
                               title: "See it coming",
                               detail: "How often your flight is late, from US government records.")
                    featureRow(icon: "book.closed.fill",
                               title: "Keep a logbook",
                               detail: "Miles, hours and airports, counted from your flights and kept on this iPhone.")
                }

                Text(live.isAvailable
                     ? "Gates, delays and cancellations can be followed live. Every iPhone gets two live flights for free."
                     : "Gate changes and cancellations come from your airline, so keep its app handy too.")
                    .scaledFont(13)
                    .foregroundStyle(Theme.textSecondary)

                Button {
                    onAdd()
                } label: {
                    Text("Add a Flight")
                        .scaledFont(17, weight: .heavy)
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Theme.accent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(24)
        }
        .background(Theme.background)
        .presentationDragIndicator(.visible)
    }

    private func featureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .scaledFont(16, weight: .bold, design: .default)
                .foregroundStyle(Theme.accent)
                .frame(minWidth: 36, minHeight: 36)
                .background(Theme.cardElevated,
                            in: RoundedRectangle(cornerRadius: Theme.radiusChip, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .scaledFont(15, weight: .heavy)
                Text(detail)
                    .scaledFont(13, weight: .medium)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    WelcomeView()
}
