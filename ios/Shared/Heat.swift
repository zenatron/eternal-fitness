import SwiftUI

/// Fatigue drawn as metal cooling. The recovery model is literally
/// exponential decay with a half-life, which is how a worked billet sheds its
/// heat, so the ramp follows the colours hot steel actually passes through:
/// cold grey, dull red, orange, then a yellow-white at its hottest.
enum Heat {
    private static let stops: [(Double, (Double, Double, Double))] = [
        (0.00, (0.38, 0.37, 0.36)),
        (0.25, (0.45, 0.18, 0.11)),
        (0.55, (0.84, 0.30, 0.07)),
        (0.80, (0.96, 0.53, 0.12)),
        (1.00, (1.00, 0.82, 0.45)),
    ]

    static func color(_ heat: Double) -> Color {
        let h = min(1, max(0, heat))
        guard let upper = stops.firstIndex(where: { $0.0 >= h }), upper > 0 else {
            let c = stops[0].1; return Color(red: c.0, green: c.1, blue: c.2)
        }
        let (t0, c0) = stops[upper - 1], (t1, c1) = stops[upper]
        let f = (h - t0) / (t1 - t0)
        return Color(red: c0.0 + (c1.0 - c0.0) * f, green: c0.1 + (c1.1 - c0.1) * f, blue: c0.2 + (c1.2 - c0.2) * f)
    }
}
