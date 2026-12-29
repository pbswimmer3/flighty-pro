import SwiftUI
import WidgetKit

/// An airport code in the app's signage type: condensed and heavy, like the
/// boards it is read from.
struct AirportCode: View {
    let code: String
    @ScaledMetric private var size: CGFloat

    init(_ code: String, size: CGFloat) {
        self.code = code
        _size = ScaledMetric(wrappedValue: size, relativeTo: .title)
    }

    var body: some View {
        Text(code)
            .font(.system(size: size, weight: .heavy))
            .fontWidth(.condensed)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// "SFO → JFK"
struct RouteCodes: View {
    let flight: FlightSnapshot
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            AirportCode(flight.origin, size: size)
            Image(systemName: "arrow.right")
                .font(.caption.weight(.heavy))
                .foregroundStyle(.secondary)
            AirportCode(flight.destination, size: size)
        }
    }
}

/// How far to trust what's below: a sample, a time off a ticket, or live times
/// that nothing has checked for a while. Always in the same corner.
struct TrustNote: View {
    let face: FlightFace

    var body: some View {
        if face.flight.isSample {
            SampleTag()
        } else if let note = face.note {
            Text(note)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

struct SampleTag: View {
    var body: some View {
        Text("Sample")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Palette.purple)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(Palette.purple, lineWidth: 1))
    }
}

/// A time, with the one it replaced struck through beside it.
struct ChangedTime: View {
    let scheduled: Date
    let best: Date
    let zone: String
    var font: Font = .headline
    /// On the right-hand side the old time goes first, so the new one lines up
    /// with the airport code.
    var isTrailing = false

    /// The app's rule: a slip of five minutes or less isn't worth two times.
    private var isChanged: Bool { abs(best.timeIntervalSince(scheduled)) > 5 * 60 }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if isChanged, isTrailing { oldTime }
            Text(FlightWords.time(best, in: zone))
                .font(font)
                .foregroundStyle(isChanged ? Palette.orange : Palette.textPrimary)
            if isChanged, !isTrailing { oldTime }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var oldTime: some View {
        Text(FlightWords.time(scheduled, in: zone))
            .font(.caption2)
            .strikethrough()
            .foregroundStyle(Palette.textTertiary)
    }
}

/// Both ends of the flight on one line: "SFO 3:10 PM      6:25 PM JFK".
struct RouteTimes: View {
    let flight: FlightSnapshot
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            AirportCode(flight.origin, size: size)
            ChangedTime(scheduled: flight.scheduledDeparture, best: flight.departure, zone: flight.originTimeZone)
            Spacer(minLength: 8)
            ArrivalTime(flight: flight)
            AirportCode(flight.destination, size: size)
        }
    }
}

/// The arrival time, with "+1" when it lands on a later day than it left.
struct ArrivalTime: View {
    let flight: FlightSnapshot

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            ChangedTime(scheduled: flight.scheduledArrival, best: flight.arrival,
                        zone: flight.destinationTimeZone, isTrailing: true)
            if flight.arrivalDayOffset != 0 {
                Text(flight.arrivalDayOffset > 0 ? "+\(flight.arrivalDayOffset)" : "\(flight.arrivalDayOffset)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
            }
        }
    }
}

extension FlightFace {
    /// Colour only ever repeats what the words beside it say.
    var statusColor: Color {
        switch moment {
        case .cancelled, .diverted: return Palette.red
        case .ahead, .soon: return flight.departureDelayMinutes > 10 ? Palette.orange : Palette.accent
        case .boarding: return Palette.accent
        case .underway:
            guard isConfirmed else { return Palette.textSecondary }
            return flight.arrivalDelayMinutes > 10 ? Palette.orange : Palette.accent
        case .down: return isConfirmed ? Palette.green : Palette.textSecondary
        }
    }

    /// Grey while the clock is the only thing saying the flight has left.
    var barColor: Color {
        guard isConfirmed else { return Palette.textTertiary }
        return moment == .down ? Palette.green : Palette.accent
    }

    /// A cancelled or diverted flight has no progress to show.
    var hasBar: Bool { moment != .cancelled && moment != .diverted }
}

// MARK: - A bar that runs by itself

/// The dashes of `DashBar` as a shape.
struct Dashes: Shape {
    let count: Int

    func path(in rect: CGRect) -> Path {
        let gap: CGFloat = count > 24 ? 2 : 3
        let width = (rect.width - gap * CGFloat(count - 1)) / CGFloat(count)
        guard width > 0 else { return Path(rect) }
        var path = Path()
        for index in 0..<count {
            let dash = CGRect(x: rect.minX + CGFloat(index) * (width + gap), y: rect.minY, width: width, height: rect.height)
            path.addRoundedRect(in: dash, cornerSize: CGSize(width: min(rect.height / 2, 3), height: min(rect.height / 2, 3)))
        }
        return path
    }
}

/// `DashBar` for a Live Activity.
///
/// Nothing redraws an activity between updates, so a drawn bar would freeze at
/// whatever it showed last. The system's own timer bar does keep moving. This
/// is that bar, cut into dashes.
struct RunningDashBar: View {
    let face: FlightFace
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        let flight = face.flight
        let dashes = Dashes(count: DashBar.dashCount(for: flight.duration))
        if face.moment == .down || flight.arrival <= flight.departure {
            dashes.fill(color).frame(height: height)
        } else {
            ProgressView(timerInterval: flight.departure...flight.arrival, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(color)
            // The system bar is a few points tall; stretch it past the dashes
            // and let the mask decide the height.
            .scaleEffect(x: 1, y: 4)
            .frame(height: height)
            .mask { dashes }
            .accessibilityHidden(true)
        }
    }
}
