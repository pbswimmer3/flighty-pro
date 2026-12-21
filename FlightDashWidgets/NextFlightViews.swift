import SwiftUI
import WidgetKit

struct NextFlightView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextFlightEntry

    var body: some View {
        content
            // Same ceiling as the app. Past it the layouts below would have to
            // drop the times, which are the point.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .containerBackground(Palette.background, for: .widget)
            .widgetURL(url)
    }

    /// Nothing to open means there is something to add; either way the app
    /// comes up.
    private var url: URL? {
        if case .flight(let flight) = entry.content { return flight.url }
        return URL(string: "flightdash://add")
    }

    @ViewBuilder
    private var content: some View {
        switch entry.content {
        case .flight(let flight):
            flightView(FlightFace(flight: flight, now: entry.date))
        case .none:
            NoFlightView(family: family, title: "No flights ahead", detail: "Add one and it shows up here.")
        case .unread:
            NoFlightView(family: family, title: "Open Flight Dash", detail: "Your next flight will show here.")
        }
    }

    @ViewBuilder
    private func flightView(_ face: FlightFace) -> some View {
        let label = face.spoken(relative: true)
        switch family {
        case .accessoryInline:
            Text(face.inline).accessibilityLabel(label)
        case .accessoryCircular:
            CircularFlightView(face: face)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        case .accessoryRectangular:
            RectangularFlightView(face: face)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        case .systemMedium:
            MediumFlightView(face: face)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        default:
            SmallFlightView(face: face)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        }
    }
}

// MARK: - Shared rows

private struct FlightNumber: View {
    let number: String

    var body: some View {
        Text(number)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Palette.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

private struct FaceBar: View {
    let face: FlightFace
    var color: Color?

    var body: some View {
        DashBar(progress: face.progress, duration: face.flight.duration, color: color ?? face.barColor)
            .widgetAccentable()
    }
}

/// One line under the time.
private enum FaceLine {
    case words(String, Color)
    /// Counts down by itself between redraws.
    case countdown(Date)
}

private struct FaceLineView: View {
    let line: FaceLine

    var body: some View {
        Group {
            switch line {
            case .words(let words, let color): Text(words).foregroundStyle(color)
            case .countdown(let date): Text("in \(date, style: .relative)").foregroundStyle(.secondary)
            }
        }
        .font(.caption.weight(.semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

private extension FlightFace {
    /// What to add under the time, most useful first. A small widget shows as
    /// many as fit.
    var lines: [FaceLine] {
        var lines: [FaceLine] = []
        switch moment {
        case .ahead:
            lines.append(.words(departureDay, Palette.textPrimary))
            if let status { lines.append(.words(status, statusColor)) }
            if let countdownTarget {
                lines.append(.countdown(countdownTarget))
            } else {
                let days = FlightWords.days(from: now, to: flight.departure, in: flight.originTimeZone)
                if days > 1 { lines.append(.words("in \(days) days", Palette.textSecondary)) }
            }
            if let gate { lines.append(.words(gate, Palette.textPrimary)) }
        case .soon:
            if let status { lines.append(.words(status, statusColor)) }
            lines.append(.countdown(flight.departure))
            if let gate { lines.append(.words(gate, Palette.textPrimary)) }
        case .boarding:
            if flight.phase == .boarding {
                lines.append(.words([status, gate].compactMap { $0 }.joined(separator: " · "), statusColor))
            } else {
                lines.append(.words(flight.gate.map { "Go to gate \($0)" } ?? "Go to gate", statusColor))
            }
            lines.append(.countdown(flight.departure))
            if let departureChange { lines.append(.words(departureChange, Palette.orange)) }
        case .underway:
            if let status { lines.append(.words(status, statusColor)) }
            if let countdownTarget { lines.append(.countdown(countdownTarget)) }
        case .down:
            if isConfirmed {
                if let place { lines.append(.words(place, Palette.textPrimary)) }
            } else if let status {
                lines.append(.words(status, statusColor))
            }
        case .cancelled, .diverted:
            if let status { lines.append(.words(status, statusColor)) }
        }
        return lines
    }
}

// MARK: - Home Screen

private struct SmallFlightView: View {
    let face: FlightFace

    var body: some View {
        ViewThatFits(in: .vertical) {
            layout(lines: 3)
            layout(lines: 2)
            layout(lines: 1)
        }
    }

    private func layout(lines count: Int) -> some View {
        let lines = Array(face.lines.prefix(count))
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                FlightNumber(number: face.flight.number)
                Spacer(minLength: 2)
                TrustNote(face: face)
            }
            RouteCodes(flight: face.flight, size: 25)
            if face.hasBar { FaceBar(face: face).padding(.top, 1) }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(face.next.label)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                    Text(face.nextTime)
                        .font(.title3.weight(.heavy))
                        .monospacedDigit()
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                ForEach(lines.indices, id: \.self) { FaceLineView(line: lines[$0]) }
            }
        }
        .foregroundStyle(Palette.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MediumFlightView: View {
    let face: FlightFace
    private var flight: FlightSnapshot { face.flight }

    var body: some View {
        ViewThatFits(in: .vertical) {
            roomy
            compact
        }
        .foregroundStyle(Palette.textPrimary)
    }

    private var roomy: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                FlightNumber(number: flight.number)
                Text(flight.airlineName)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                TrustNote(face: face)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                AirportCode(flight.origin, size: 32)
                Spacer(minLength: 0)
                status
                Spacer(minLength: 0)
                AirportCode(flight.destination, size: 32)
            }
            if face.hasBar { FaceBar(face: face) }
            HStack(alignment: .firstTextBaseline) {
                ChangedTime(scheduled: flight.scheduledDeparture, best: flight.departure, zone: flight.originTimeZone)
                Spacer(minLength: 8)
                ArrivalTime(flight: flight)
            }
            Spacer(minLength: 0)
            footer
        }
    }

    /// For large text: the times move up beside the airport codes.
    private var compact: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                FlightNumber(number: flight.number)
                status
                Spacer(minLength: 4)
                TrustNote(face: face)
            }
            RouteTimes(flight: flight, size: 26)
            if face.hasBar { FaceBar(face: face) }
            Spacer(minLength: 0)
            footer
        }
    }

    @ViewBuilder
    private var status: some View {
        if let status = face.status {
            Text(status)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(face.statusColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
        }
    }

    private var footer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            footerText
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                // A running countdown asks for more room than it fills.
                .frame(maxWidth: .infinity, alignment: .leading)
            if let place = face.place {
                Text(place)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .layoutPriority(1)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var footerText: Text {
        if let target = face.countdownTarget {
            return Text("\(face.next.label) in \(target, style: .relative)")
        }
        if face.moment == .ahead { return Text("Departs \(face.departureDay)") }
        return Text(face.situation ?? "\(face.next.label) \(face.nextTime)")
    }
}

// MARK: - Lock Screen

/// Lock Screen widgets are drawn in one tint over the wallpaper, so these use
/// weight and words, never the palette.
private struct RectangularFlightView: View {
    let face: FlightFace

    private var isOff: Bool { face.moment == .cancelled || face.moment == .diverted }
    private var time: String { "\(face.next.label) \(face.nextTime)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(face.flight.number).font(.caption.weight(.semibold))
                Text("\(face.flight.origin) → \(face.flight.destination)").font(.caption)
                if face.flight.isSample { Text("Sample").font(.caption2).foregroundStyle(.secondary) }
            }
            Text(isOff ? (face.status ?? time) : headline)
                .font(.headline)
                .widgetAccentable()
            bottom
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var headline: String {
        guard face.moment == .soon, let gate = face.gate else { return time }
        return "\(time) · \(gate)"
    }

    /// Old times say so before anything else.
    @ViewBuilder
    private var bottom: some View {
        if isOff {
            Text(time).font(.caption)
        } else if face.timesAreOld, let note = face.note {
            Text(note).font(.caption)
        } else if face.moment == .underway, face.isConfirmed {
            FaceBar(face: face, color: .primary).padding(.top, 4)
        } else {
            switch face.lines.first {
            case .words(let words, _): Text(words).font(.caption)
            case .countdown(let date): Text("in \(date, style: .relative)").font(.caption)
            case nil: EmptyView()
            }
        }
    }
}

private struct CircularFlightView: View {
    let face: FlightFace

    /// The label has to fit somewhere, even here.
    private var top: String { face.flight.isSample ? "Sample" : face.next.airport }

    var body: some View {
        if face.moment == .underway, face.isConfirmed {
            Gauge(value: face.progress) {
                EmptyView()
            } currentValueLabel: {
                Text(top).fontWidth(.condensed)
            }
            .gaugeStyle(.accessoryCircularCapacity)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text(top)
                        .font(.caption2.weight(.semibold))
                    if face.moment == .cancelled || face.moment == .diverted {
                        Image(systemName: face.moment == .cancelled ? "xmark" : "arrow.triangle.branch")
                            .font(.headline)
                    } else {
                        Text(bottom)
                            .font(.headline)
                            .monospacedDigit()
                            .widgetAccentable()
                    }
                }
                .fontWidth(.condensed)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(5)
            }
        }
    }

    private var bottom: String {
        face.moment == .ahead && face.countdownTarget == nil
            ? FlightWords.monthAndDay(face.next.date, in: face.next.zone)
            : FlightWords.shortTime(face.next.date, in: face.next.zone)
    }
}

// MARK: - Nothing to show

private struct NoFlightView: View {
    let family: WidgetFamily
    let title: String
    let detail: String

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(title)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "plus").font(.title3.weight(.semibold))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title). \(detail)")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(detail).font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Palette.textPrimary)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                Spacer(minLength: 0)
                Image(systemName: "plus")
                    .font(.headline)
                    .foregroundStyle(Palette.accent)
                    .widgetAccentable()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title). \(detail)")
        }
    }
}
