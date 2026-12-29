import SwiftUI

/// The flight as a row of dashes, one for every ten minutes in the air.
///
/// This is the app's signature mark, the dashed route from its icon. A
/// one-hour hop is six dashes and a transatlantic night is forty, so length is
/// something you see, and "three dashes left" means half an hour. Long flights
/// switch to twenty or thirty minutes a dash so they stay readable.
struct DashBar: View {
    /// 0 at the gate, 1 on arrival.
    let progress: Double
    let duration: TimeInterval
    var color: Color = Palette.accent
    var height: CGFloat = 6

    static func dashCount(for duration: TimeInterval) -> Int {
        let minutes = max(duration / 60, 0)
        let perDash: Double = minutes <= 300 ? 10 : minutes <= 600 ? 20 : 30
        return min(max(Int((minutes / perDash).rounded()), 3), 36)
    }

    var body: some View {
        let count = Self.dashCount(for: duration)
        let filled = min(max(progress, 0), 1) * Double(count)
        Canvas { context, size in
            let gap: CGFloat = count > 24 ? 2 : 3
            let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            for index in 0..<count {
                let rect = CGRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: size.height)
                let dash = Path(roundedRect: rect, cornerRadius: min(size.height / 2, 3))
                context.fill(dash, with: .color(Palette.track))
                let share = min(max(filled - Double(index), 0), 1)
                guard share > 0 else { continue }
                context.drawLayer { layer in
                    layer.clip(to: dash)
                    layer.fill(Path(CGRect(x: rect.minX, y: 0, width: width * share, height: size.height)),
                               with: .color(color))
                }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("\(Int(min(max(progress, 0), 1) * 100)) percent of the way")
    }
}

#Preview {
    VStack(spacing: 20) {
        DashBar(progress: 0.4, duration: 70 * 60)
        DashBar(progress: 0.62, duration: 5.5 * 3600)
        DashBar(progress: 1, duration: 14 * 3600, color: Palette.green)
    }
    .padding()
}
