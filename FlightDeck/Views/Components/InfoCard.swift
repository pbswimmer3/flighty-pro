import SwiftUI

/// A labeled key/value row used inside detail cards.
struct InfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = Theme.textPrimary
    var strikethroughValue: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .scaledFont(14, weight: .medium)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            HStack(spacing: 6) {
                if let old = strikethroughValue {
                    Text(old)
                        .strikethrough()
                        .scaledFont(14, weight: .medium)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
                Text(value)
                    .scaledFont(15, weight: .bold)
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    /// A strikethrough means nothing to VoiceOver, so say what it means.
    private var accessibilityText: String {
        if let old = strikethroughValue {
            return "\(label): \(value), originally \(old)"
        }
        return "\(label): \(value)"
    }
}

/// Big stat block: value on top, caption underneath (gate, terminal, etc.).
struct StatBlock: View {
    let caption: String
    let value: String
    var color: Color = Theme.textPrimary

    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .scaledFont(22, weight: .heavy)
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 4)
            Text(caption.uppercased())
                .scaledFont(11, weight: .bold)
                .kerning(0.8)
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(caption): \(value == "—" ? "not posted" : value)")
    }
}

/// Circular airline monogram: the two-letter code in a coloured disc, so no
/// airline's trademarked art is used.
struct AirlineBadge: View {
    let code: String
    var size: CGFloat = 40

    private var color: Color {
        // Stable pseudo-random hue per carrier code.
        let hues: [Color] = [Theme.accent, Theme.purple, Theme.cyan,
                             Theme.orange, Theme.green, Color(red: 0.95, green: 0.4, blue: 0.55)]
        let idx = abs(code.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % hues.count
        return hues[idx]
    }

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.22))
            Text(code)
                .scaledFont(max(11, size * 0.38), weight: .heavy)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.horizontal, 3)
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
        // The airline name is always printed next to the badge.
        .accessibilityHidden(true)
    }
}
