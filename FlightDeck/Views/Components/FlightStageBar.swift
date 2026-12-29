import SwiftUI

/// "Boarding · Boards in 42m · Gate C11" — the one line that answers "what
/// happens next, and when".
///
/// Both halves move on their own: the stage comes from `Flight.stage(at:)`, so
/// the wording advances from Boarding through Taxiing to In the air without
/// anyone refreshing anything, and the countdown is driven by a `TimelineView`
/// so it actually ticks. The timeline is wrapped tightly around the text
/// rather than the whole card, because a card in a scrolling list should not
/// be re-laying itself out once a second.
struct FlightStageBar: View {
    let flight: Flight
    /// The card in a list wants one quiet line; the flight page wants the
    /// full-width panel.
    var compact: Bool = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(at: context.date)
        }
    }

    @ViewBuilder
    private func content(at now: Date) -> some View {
        let stage = flight.stage(at: now)
        if compact {
            HStack(spacing: 6) {
                // The icon tracks the *headline*, not the stage: the line
                // reads "Boards in 3h 38m" while the flight is still merely
                // checked-in-open, and a check-in glyph next to it looks like
                // a bug.
                Image(systemName: flight.nextMilestone(at: now)?.kind.systemImage ?? stage.systemImage)
                    .scaledFont(11, weight: .bold, design: .default)
                Text(flight.stageHeadline(at: now))
                    .scaledFont(12, weight: .heavy)
                    .monospacedDigit()
                if let detail = detail(stage) {
                    Text("· \(detail)")
                        .scaledFont(12, weight: .semibold)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(stage.tint)
            .accessibilityElement(children: .combine)
        } else {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: stage.systemImage)
                    .font(.title3)
                    .frame(minWidth: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(flight.stageLabel(at: now).uppercased())
                        .scaledFont(11, weight: .heavy)
                        .kerning(1.1)
                    Text(flight.stageHeadline(at: now))
                        .scaledFont(19, weight: .heavy)
                        .monospacedDigit()
                    Text(flight.stageSubtitle(at: now))
                        .scaledFont(13, weight: .medium)
                        .foregroundStyle(Theme.textSecondary)
                    // Beside the text it would squeeze large type into a
                    // sliver and cut the countdown short.
                    if typeSize.isAccessibilitySize { lateBadge(stage) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize { lateBadge(stage) }
            }
            // Tinted panel, same grammar as `StatusPill`: coloured text on a
            // faint fill of the same colour. White on the old solid fill was
            // ~2:1 on orange.
            .foregroundStyle(bannerColor(stage))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(bannerColor(stage).opacity(0.14))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusCard, style: .continuous)
                         .strokeBorder(bannerColor(stage).opacity(0.35), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusCard, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func lateBadge(_ stage: FlightStage) -> some View {
        if let late = minutesLate(stage) {
            Text("+\(late) min")
                .scaledFont(13, weight: .heavy)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .foregroundStyle(Theme.onAccent)
                .background(bannerColor(stage), in: Capsule())
        }
    }

    /// The banner leans on delay colour over stage colour: on a flight page,
    /// "this is running late" outranks "this is boarding".
    private func bannerColor(_ stage: FlightStage) -> Color {
        switch stage {
        case .cancelled, .diverted: return Theme.red
        case .taxiingIn, .atGate, .arrived: return flight.landingIsKnown ? Theme.green : stage.tint
        default: return minutesLate(stage) != nil ? Theme.orange : stage.tint
        }
    }

    /// Once it has left, late means late to land: the number the list shows.
    private func minutesLate(_ stage: FlightStage) -> Int? {
        guard flight.phase != .cancelled else { return nil }
        let late: Int
        switch stage {
        case .airborne, .landingSoon, .taxiingIn, .atGate, .arrived: late = flight.arrivalDelayMinutes
        default: late = max(flight.departureDelayMinutes, flight.arrivalDelayMinutes)
        }
        return late > 10 ? late : nil
    }

    // MARK: - Wording

    /// The single most useful extra fact for the compact line.
    private func detail(_ stage: FlightStage) -> String? {
        switch stage {
        case .boardingSoon, .boarding, .gateClosing:
            return flight.departureGate.map { "Gate \($0)" } ?? (flight.isLiveData ? "Gate not posted" : nil)
        case .atGate, .arrived:
            return flight.baggageClaim.map { "Claim \($0)" }
        case .taxiingIn:
            return flight.arrivalGate.map { "Gate \($0)" }
        default:
            return nil
        }
    }
}
