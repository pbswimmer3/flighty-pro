import SwiftUI

/// One line at the top of a tab saying the flights on it are samples. Shown
/// only while there are any, and hidden for store screenshots.
struct DemoBanner: View {
    @EnvironmentObject private var store: FlightStore
    var text = "These are sample flights with made-up times. They go when you add a real one."

    var body: some View {
        if store.showsSamples && !ScreenshotMode.isActive {
            HStack(spacing: 8) {
                Image(systemName: "wand.and.stars").accessibilityHidden(true)
                Text(text).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Remove") { store.removeSamples() }
                    .fontWeight(.semibold)
                    .buttonStyle(TextButtonStyle(color: Theme.sample))
                    .accessibilityLabel("Remove sample flights")
            }
            .scaledFont(13, weight: .medium)
            .foregroundStyle(Theme.sample)
            .padding(12)
            .background(Theme.sample.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.radiusInner, style: .continuous))
        }
    }
}
