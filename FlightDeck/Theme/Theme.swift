import SwiftUI

/// Central design tokens. Colours live in `Palette`, which the widgets share;
/// views use the names here.
///
/// The look is the app's own: ink on paper in light mode, instrument lights on
/// navy in dark, condensed signage type for airport codes, and the dashed
/// route (`DashBar`) as the one recurring mark.
enum Theme {
    // MARK: Colors

    static let background = Palette.background
    static let card = Palette.card
    static let cardElevated = Palette.cardElevated
    static let separator = Palette.separator
    static let track = Palette.track

    static let accent = Palette.accent
    static let onAccent = Palette.onAccent
    static let textPrimary = Palette.textPrimary
    static let textSecondary = Palette.textSecondary
    static let textTertiary = Palette.textTertiary

    static let green = Palette.green
    static let orange = Palette.orange
    static let red = Palette.red
    static let purple = Palette.purple
    static let cyan = Palette.cyan

    /// Semantic colour for anything generated rather than real: the sample
    /// trip, "Sample" badges, the simulated-history warning.
    static let sample = purple

    // MARK: Corner radii

    /// Top-level cards and full-width banners.
    static let radiusCard: CGFloat = 18
    /// Elements nested inside a card.
    static let radiusInner: CGFloat = 12
    /// Chips, legends and small overlays.
    static let radiusChip: CGFloat = 10
}

// MARK: - Card container

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusCard, style: .continuous))
    }
}

extension View {
    func cardStyle(padding: CGFloat = 16) -> some View {
        modifier(CardBackground(padding: padding))
    }
}

// MARK: - Section header used across screens

struct SectionHeader: View {
    let title: String
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .scaledFont(12, weight: .bold, design: .default)
                    .accessibilityHidden(true)
            }
            Text(title.uppercased())
                .scaledFont(12, weight: .bold)
                .kerning(1.2)
            Spacer()
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 4)
    }
}

// MARK: - Text buttons

/// A text-only button with the 44-point tap area Apple asks for. A frame put
/// around a `Button` from outside makes room for it but isn't tappable.
struct TextButtonStyle: ButtonStyle {
    var color: Color = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(color)
            .opacity(configuration.isPressed ? 0.5 : 1)
            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}

// MARK: - Dynamic Type

/// Dynamic-Type-aware replacement for `.font(.system(size:weight:design:))`.
/// `@ScaledMetric` scales the point size with the user's text size relative
/// to `style`, so the default-size look is unchanged.
struct ScaledSystemFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

extension View {
    /// Airport codes and other headline numerals: condensed and heavy, like the
    /// boards they are read from.
    func signageFont(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> some View {
        scaledFont(size, weight: .heavy, relativeTo: style).fontWidth(.condensed)
    }

    func scaledFont(_ size: CGFloat,
                    weight: Font.Weight = .regular,
                    design: Font.Design = .default,
                    relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(ScaledSystemFont(size: size, weight: weight, design: design, relativeTo: style))
    }
}
