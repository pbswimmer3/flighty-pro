import SwiftUI
import UIKit

/// The app's colours, shared with the widgets and Live Activity.
///
/// Two looks from one set of names: ink on paper by day, instrument lights on
/// navy by night. Every text colour is at least 4.5:1 on the surfaces it is
/// used on, in both.
enum Palette {
    static let background = dynamic(light: 0xF3F1EC, dark: 0x0C1120)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x171E30)
    static let cardElevated = dynamic(light: 0xECE8DF, dark: 0x222B42)
    static let separator = dynamic(light: 0x12182B, dark: 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.10)
    /// Unfilled part of a bar or track.
    static let track = dynamic(light: 0x12182B, dark: 0xFFFFFF, lightAlpha: 0.14, darkAlpha: 0.16)

    static let accent = dynamic(light: 0x1D56C4, dark: 0x6AA3FF)
    /// Text and icons on a solid accent fill.
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x0C1120)

    static let textPrimary = dynamic(light: 0x12182B, dark: 0xFFFFFF)
    static let textSecondary = dynamic(light: 0x4B5163, dark: 0xA9B0C2)
    static let textTertiary = dynamic(light: 0x646A7B, dark: 0x8F97AC)

    static let green = dynamic(light: 0x0A7440, dark: 0x3DD98A)
    static let orange = dynamic(light: 0x9C4F00, dark: 0xFFA63D)
    static let red = dynamic(light: 0xBF2030, dark: 0xFF6B6E)
    static let purple = dynamic(light: 0x6A3CC2, dark: 0xB394FF)
    static let cyan = dynamic(light: 0x0B6880, dark: 0x54CBE8)

    private static func dynamic(light: UInt32, dark: UInt32,
                                lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? color(dark, alpha: darkAlpha)
                : color(light, alpha: lightAlpha)
        })
    }

    private static func color(_ hex: UInt32, alpha: CGFloat) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255,
                green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha)
    }
}
