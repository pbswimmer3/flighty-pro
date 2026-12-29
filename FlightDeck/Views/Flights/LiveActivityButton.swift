import SwiftUI
import UIKit

/// Puts one flight on the Lock Screen and in the Dynamic Island, or says when
/// that will be possible. Shows nothing for a flight that is over.
struct LiveActivityButton: View {
    let flight: Flight

    @ObservedObject private var controller = LiveActivityController.shared
    @Environment(\.openURL) private var openURL
    @State private var didFail = false

    private var started: Date? { controller.running[flight.id] }

    var body: some View {
        // Decided out here so a finished flight leaves no gap in the page.
        if started != nil || availability(at: .now) != .over {
            // The page can sit open across the moment this becomes possible.
            TimelineView(.everyMinute) { context in
                row(at: context.date)
            }
        }
    }

    private func snapshot(at now: Date) -> FlightSnapshot { SnapshotPublisher.snapshot(of: flight, at: now) }

    private func availability(at now: Date) -> LiveActivityPolicy.Availability {
        LiveActivityPolicy.availability(of: snapshot(at: now), at: now, isAllowed: controller.isAllowed)
    }

    private func row(at now: Date) -> some View {
        let state = availability(at: now)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(started == nil ? "Show on Lock Screen" : "On your Lock Screen")
                    .scaledFont(15, weight: .heavy)
                Text(message(state, at: now))
                    .scaledFont(13, weight: .medium)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            action(state)
        }
        .cardStyle()
    }

    private func message(_ availability: LiveActivityPolicy.Availability, at now: Date) -> String {
        if let started { return LiveActivityPolicy.runningMessage(for: snapshot(at: now), started: started) }
        if didFail, availability == .ready { return "iPhone didn't start it. Try again in a moment." }
        return LiveActivityPolicy.message(for: availability, flight: snapshot(at: now), at: now)
    }

    @ViewBuilder
    private func action(_ availability: LiveActivityPolicy.Availability) -> some View {
        if started != nil {
            button("Stop", hint: "Takes this flight off your Lock Screen", isProminent: false) {
                controller.stop(flight.id)
            }
        } else if availability == .ready {
            button("Start", hint: "Puts this flight on your Lock Screen", isProminent: true) {
                didFail = !controller.start(flight)
            }
        } else if availability == .turnedOff {
            button("Settings", hint: "Opens Flight Dash in iOS Settings", isProminent: false) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        }
    }

    private func button(_ title: String, hint: String, isProminent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .scaledFont(15, weight: .heavy)
                .foregroundStyle(isProminent ? Theme.onAccent : Theme.accent)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(isProminent ? Theme.accent : Theme.cardElevated, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
    }
}
