// Generated from the tier workshop's model (tools/forge-tiers/gen.py): each piece
// projected isometrically and lit by one light, faces in painter's order.
// Coordinates are in a 100-point coin, fitted to the relief area (22...78).
import CoreGraphics

nonisolated enum TierPieces {
    struct Face: Sendable { let light: Double; let points: [CGPoint] }
    static let faces: [[Face]] = [
        [
            Face(light: 0.642, points: [CGPoint(x: 22.83, y: 59.75), CGPoint(x: 22.00, y: 45.85), CGPoint(x: 31.60, y: 35.36), CGPoint(x: 27.76, y: 45.25)]),
            Face(light: 0.667, points: [CGPoint(x: 27.76, y: 45.25), CGPoint(x: 31.60, y: 35.36), CGPoint(x: 51.75, y: 27.80)]),
            Face(light: 0.825, points: [CGPoint(x: 38.70, y: 70.28), CGPoint(x: 22.83, y: 59.75), CGPoint(x: 27.76, y: 45.25), CGPoint(x: 37.43, y: 51.58)]),
            Face(light: 0.355, points: [CGPoint(x: 64.59, y: 32.64), CGPoint(x: 69.39, y: 43.56), CGPoint(x: 51.75, y: 27.80)]),
            Face(light: 0.862, points: [CGPoint(x: 37.43, y: 51.58), CGPoint(x: 27.76, y: 45.25), CGPoint(x: 51.75, y: 27.80)]),
            Face(light: 0.512, points: [CGPoint(x: 78.00, y: 61.84), CGPoint(x: 62.42, y: 72.20), CGPoint(x: 54.85, y: 51.86), CGPoint(x: 69.39, y: 43.56)]),
            Face(light: 0.833, points: [CGPoint(x: 62.42, y: 72.20), CGPoint(x: 38.70, y: 70.28), CGPoint(x: 37.43, y: 51.58), CGPoint(x: 54.85, y: 51.86)]),
            Face(light: 0.875, points: [CGPoint(x: 69.39, y: 43.56), CGPoint(x: 54.85, y: 51.86), CGPoint(x: 51.75, y: 27.80)]),
            Face(light: 0.986, points: [CGPoint(x: 54.85, y: 51.86), CGPoint(x: 37.43, y: 51.58), CGPoint(x: 51.75, y: 27.80)]),
        ],
        [
            Face(light: 0.803, points: [CGPoint(x: 39.87, y: 29.36), CGPoint(x: 69.66, y: 46.56), CGPoint(x: 60.13, y: 52.06), CGPoint(x: 30.34, y: 34.87)]),
            Face(light: 0.787, points: [CGPoint(x: 60.13, y: 70.64), CGPoint(x: 22.00, y: 48.62), CGPoint(x: 30.34, y: 34.87), CGPoint(x: 60.13, y: 52.06)]),
            Face(light: 0.476, points: [CGPoint(x: 78.00, y: 60.32), CGPoint(x: 60.13, y: 70.64), CGPoint(x: 60.13, y: 52.06), CGPoint(x: 69.66, y: 46.56)]),
        ],
        [
            Face(light: 0.597, points: [CGPoint(x: 65.40, y: 72.94), CGPoint(x: 22.00, y: 47.88), CGPoint(x: 23.75, y: 33.53), CGPoint(x: 65.05, y: 57.38)]),
            Face(light: 0.803, points: [CGPoint(x: 34.95, y: 27.06), CGPoint(x: 76.25, y: 50.91), CGPoint(x: 65.05, y: 57.38), CGPoint(x: 23.75, y: 33.53)]),
            Face(light: 0.289, points: [CGPoint(x: 78.00, y: 65.66), CGPoint(x: 65.40, y: 72.94), CGPoint(x: 65.05, y: 57.38), CGPoint(x: 76.25, y: 50.91)]),
        ],
        [
            Face(light: 0.809, points: [CGPoint(x: 22.00, y: 38.16), CGPoint(x: 26.16, y: 41.02), CGPoint(x: 39.58, y: 33.27), CGPoint(x: 34.91, y: 30.71)]),
            Face(light: 0.539, points: [CGPoint(x: 22.00, y: 51.74), CGPoint(x: 26.16, y: 54.44), CGPoint(x: 26.16, y: 41.02), CGPoint(x: 22.00, y: 38.16)]),
            Face(light: 0.772, points: [CGPoint(x: 26.16, y: 41.02), CGPoint(x: 30.67, y: 42.93), CGPoint(x: 43.91, y: 35.28), CGPoint(x: 39.58, y: 33.27)]),
            Face(light: 0.557, points: [CGPoint(x: 26.16, y: 54.44), CGPoint(x: 30.67, y: 56.94), CGPoint(x: 30.67, y: 42.93), CGPoint(x: 26.16, y: 41.02)]),
            Face(light: 0.789, points: [CGPoint(x: 30.67, y: 42.93), CGPoint(x: 35.46, y: 44.97), CGPoint(x: 47.95, y: 37.76), CGPoint(x: 43.91, y: 35.28)]),
            Face(light: 0.570, points: [CGPoint(x: 30.67, y: 56.94), CGPoint(x: 35.46, y: 59.27), CGPoint(x: 35.46, y: 44.97), CGPoint(x: 30.67, y: 42.93)]),
            Face(light: 0.809, points: [CGPoint(x: 35.46, y: 44.97), CGPoint(x: 39.89, y: 47.66), CGPoint(x: 52.35, y: 40.47), CGPoint(x: 47.95, y: 37.76)]),
            Face(light: 0.554, points: [CGPoint(x: 35.46, y: 59.27), CGPoint(x: 39.89, y: 61.81), CGPoint(x: 39.89, y: 47.66), CGPoint(x: 35.46, y: 44.97)]),
            Face(light: 0.826, points: [CGPoint(x: 39.89, y: 47.66), CGPoint(x: 44.29, y: 50.93), CGPoint(x: 56.78, y: 43.73), CGPoint(x: 52.35, y: 40.47)]),
            Face(light: 0.552, points: [CGPoint(x: 39.89, y: 61.81), CGPoint(x: 44.29, y: 64.37), CGPoint(x: 44.29, y: 50.93), CGPoint(x: 39.89, y: 47.66)]),
            Face(light: 0.794, points: [CGPoint(x: 44.29, y: 50.93), CGPoint(x: 49.00, y: 53.13), CGPoint(x: 60.91, y: 46.25), CGPoint(x: 56.78, y: 43.73)]),
            Face(light: 0.566, points: [CGPoint(x: 44.29, y: 64.37), CGPoint(x: 49.00, y: 66.75), CGPoint(x: 49.00, y: 53.13), CGPoint(x: 44.29, y: 50.93)]),
            Face(light: 0.815, points: [CGPoint(x: 49.00, y: 53.13), CGPoint(x: 54.40, y: 57.77), CGPoint(x: 64.34, y: 52.03), CGPoint(x: 60.91, y: 46.25)]),
            Face(light: 0.588, points: [CGPoint(x: 49.00, y: 66.75), CGPoint(x: 54.40, y: 68.60), CGPoint(x: 54.40, y: 57.77), CGPoint(x: 49.00, y: 53.13)]),
            Face(light: 0.778, points: [CGPoint(x: 54.40, y: 57.77), CGPoint(x: 59.46, y: 59.47), CGPoint(x: 68.12, y: 54.46), CGPoint(x: 64.34, y: 52.03)]),
            Face(light: 0.579, points: [CGPoint(x: 54.40, y: 68.60), CGPoint(x: 59.46, y: 69.29), CGPoint(x: 59.46, y: 59.47), CGPoint(x: 54.40, y: 57.77)]),
            Face(light: 0.793, points: [CGPoint(x: 59.46, y: 59.47), CGPoint(x: 64.95, y: 61.18), CGPoint(x: 71.46, y: 57.42), CGPoint(x: 68.12, y: 54.46)]),
            Face(light: 0.590, points: [CGPoint(x: 59.46, y: 69.29), CGPoint(x: 64.95, y: 68.07), CGPoint(x: 64.95, y: 61.18), CGPoint(x: 59.46, y: 59.47)]),
            Face(light: 0.650, points: [CGPoint(x: 64.95, y: 61.18), CGPoint(x: 70.39, y: 60.95), CGPoint(x: 74.85, y: 58.38), CGPoint(x: 71.46, y: 57.42)]),
            Face(light: 0.589, points: [CGPoint(x: 64.95, y: 68.07), CGPoint(x: 70.39, y: 65.23), CGPoint(x: 70.39, y: 60.95), CGPoint(x: 64.95, y: 61.18)]),
            Face(light: 0.000, points: [CGPoint(x: 74.85, y: 62.65), CGPoint(x: 78.00, y: 59.48), CGPoint(x: 76.07, y: 60.59), CGPoint(x: 70.39, y: 65.23)]),
            Face(light: 0.484, points: [CGPoint(x: 70.39, y: 60.95), CGPoint(x: 76.07, y: 58.65), CGPoint(x: 78.00, y: 57.54), CGPoint(x: 74.85, y: 58.38)]),
            Face(light: 0.593, points: [CGPoint(x: 70.39, y: 65.23), CGPoint(x: 76.07, y: 60.59), CGPoint(x: 76.07, y: 58.65), CGPoint(x: 70.39, y: 60.95)]),
            Face(light: 0.223, points: [CGPoint(x: 78.00, y: 59.48), CGPoint(x: 76.07, y: 60.59), CGPoint(x: 76.07, y: 58.65), CGPoint(x: 78.00, y: 57.54)]),
        ],
    ]
}
