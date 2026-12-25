import ActivityKit
import SwiftUI
import WidgetKit

/// The flight on the Lock Screen and in the Dynamic Island.
///
/// The system draws this when the app sends an update and once more at the
/// stale date. In between, only the timers and the progress bar move. So every
/// word here has to stay true until the next redraw, however long that takes.
struct FlightLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivityAttributes.self) { context in
            let face = context.face
            LockScreenFlightView(face: face, isStale: context.isStale)
                .widgetURL(face.flight.url)
        } dynamicIsland: { context in
            let face = context.face
            let isStale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    IslandEnd(code: face.flight.origin, isTrailing: false,
                              time: ChangedTime(scheduled: face.flight.scheduledDeparture, best: face.flight.departure,
                                                zone: face.flight.originTimeZone, font: .subheadline.weight(.semibold)))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandEnd(code: face.flight.destination, isTrailing: true,
                              time: ChangedTime(scheduled: face.flight.scheduledArrival, best: face.flight.arrival,
                                                zone: face.flight.destinationTimeZone, font: .subheadline.weight(.semibold),
                                                isTrailing: true))
                }
                DynamicIslandExpandedRegion(.center) {
                    IslandCenter(face: face, isStale: isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        ActivityBar(face: face, isStale: isStale)
                        ActivityFooter(face: face, isStale: isStale)
                    }
                    .padding(.top, 4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(face.spoken(relative: false, isStale: isStale))
                }
            } compactLeading: {
                // Read across, the two halves are a line from a timetable:
                // "SFO 3:10 PM", then "JFK 6:25 PM" once it has left. A clock
                // time, not a countdown, because it is still right when the
                // app hasn't been opened for an hour.
                Text(face.next.airport)
                    .font(.subheadline.weight(.heavy))
                    .fontWidth(.condensed)
                    .accessibilityHidden(true)
            } compactTrailing: {
                Text(face.isOff ? (face.status ?? "") : face.nextTime)
                    .font(.subheadline.weight(.semibold))
                    .fontWidth(.condensed)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel(face.spoken(relative: false, isStale: isStale))
            } minimal: {
                IslandMinimal(face: face, isStale: isStale)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(face.spoken(relative: false, isStale: isStale))
            }
            .widgetURL(face.flight.url)
            .keylineTint(Palette.accent)
        }
    }
}

private extension ActivityViewContext where Attributes == FlightActivityAttributes {
    /// Drawn for the moment of drawing, which is either an update from the app
    /// or the system marking the activity stale.
    var face: FlightFace { FlightFace(flight: attributes.snapshot(state), now: .now) }
}

private extension FlightFace {
    var isOff: Bool { moment == .cancelled || moment == .diverted }
}

// MARK: - Lock Screen

private struct LockScreenFlightView: View {
    let face: FlightFace
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(face.flight.number)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.textSecondary)
                if face.flight.isSample { SampleTag() }
                Spacer(minLength: 8)
                if let status = face.status(isStale: isStale) {
                    Text(status)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(face.statusColor)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            RouteTimes(flight: face.flight, size: 28)
            ActivityBar(face: face, isStale: isStale)
            ActivityFooter(face: face, isStale: isStale)
        }
        .foregroundStyle(Palette.textPrimary)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // The Lock Screen cuts an activity off at 160 points. Larger type than
        // this would lose the last line, which is the one that says how old the
        // times are.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(face.spoken(relative: false, isStale: isStale))
    }
}

private struct ActivityBar: View {
    let face: FlightFace
    let isStale: Bool

    var body: some View {
        if !face.isOff {
            // Grey once stale: the bar still follows the clock, but nothing has
            // confirmed the flight is keeping to it.
            RunningDashBar(face: face, color: isStale ? Palette.textTertiary : face.barColor)
        }
    }
}

/// What to do now, and what the times are worth.
private struct ActivityFooter: View {
    let face: FlightFace
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                headline
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isStale ? Palette.textSecondary : Palette.textPrimary)
                    // A running countdown asks for more room than it fills.
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let place = face.place {
                    Text(place)
                        .font(.subheadline.weight(.semibold))
                        .layoutPriority(1)
                }
            }
            if let last = face.note(isStale: isStale) ?? face.boardingLine {
                Text(last)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var headline: Text {
        if let due = face.dueLine(isStale: isStale) { return Text(due) }
        if let target = face.countdownTarget, target > face.now {
            // Stops at zero by itself, unlike a relative date, which would
            // start counting up past a departure nobody has confirmed.
            return Text("\(face.next.label) in \(timerInterval: face.now...target, countsDown: true)")
        }
        return Text(face.situation ?? "\(face.next.label) \(face.nextTime)")
    }
}

// MARK: - Dynamic Island

private struct IslandEnd: View {
    let code: String
    let isTrailing: Bool
    let time: ChangedTime

    var body: some View {
        VStack(alignment: isTrailing ? .trailing : .leading, spacing: 0) {
            AirportCode(code, size: 26)
            time
        }
        // The bottom region reads the whole flight out in one go.
        .accessibilityHidden(true)
    }
}

private struct IslandCenter: View {
    let face: FlightFace
    let isStale: Bool

    var body: some View {
        VStack(spacing: 1) {
            Text(face.flight.isSample ? "Sample" : face.flight.number)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
            if let status = face.status(isStale: isStale) {
                Text(status)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(face.statusColor)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityHidden(true)
    }
}

/// Room for one thing: the time that matters next, or a ring in the air.
private struct IslandMinimal: View {
    let face: FlightFace
    let isStale: Bool

    var body: some View {
        if face.isOff {
            Image(systemName: face.moment == .cancelled ? "xmark" : "arrow.triangle.branch")
                .font(.caption.weight(.heavy))
        } else if face.moment == .underway, face.isConfirmed, !isStale, face.flight.arrival > face.flight.departure {
            ProgressView(timerInterval: face.flight.departure...face.flight.arrival, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.circular)
            .tint(Palette.accent)
        } else {
            Text(FlightWords.shortTime(face.next.date, in: face.next.zone))
                .font(.caption2.weight(.heavy))
                .fontWidth(.condensed)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}
