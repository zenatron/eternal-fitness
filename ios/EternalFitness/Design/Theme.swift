import SwiftUI
import UIKit

/// The Forge look, translated to iOS.
///
/// Surfaces are the web's warm charcoals (dark) and a warm paper white
/// (light), so the app reads as the same product; everything else — bars,
/// lists, sheets — is system material. The accent is the person's own theme
/// from their profile and is kept for things you press, the current tab and
/// progress. Heat (see `Heat`) is a separate, fixed ramp: it is a status,
/// and a status that changed hue with the accent would stop meaning anything.
enum Theme {
    /// A colour per appearance. UIKit resolves the provider on whatever thread
    /// is rendering, and SwiftUI renders animations off the main thread, so the
    /// provider must not be main-actor isolated (this target's default): it was,
    /// and switching body-map muscles mid-crossfade trapped the app.
    nonisolated static func adaptive(light: UInt32, dark: UInt32) -> Color {
        let lightColor = UIColor(hex: light), darkColor = UIColor(hex: dark)
        return Color(uiColor: UIColor { @Sendable traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
    }

    static let background = adaptive(light: 0xF5F3EF, dark: 0x0C0B0A)
    static let card = adaptive(light: 0xFFFFFF, dark: 0x1A1918)
    static let cardRaised = adaptive(light: 0xF0EDE8, dark: 0x24221F)
    static let hairline = adaptive(light: 0xE3DED6, dark: 0x2E2B28)

    static let success = adaptive(light: 0x15803D, dark: 0x4ADE80)
    static let award = adaptive(light: 0xA16207, dark: 0xFACC15)
    static let danger = adaptive(light: 0xB91C1C, dark: 0xF87171)
}

/// The corner radii. Three, so nested shapes read as one family: a card, a
/// control or tile inside it, and a chip or small mark inside that.
nonisolated enum Radius {
    static let card: CGFloat = 22
    static let control: CGFloat = 14
    static let chip: CGFloat = 8
}

/// The spacing steps. Space inside a group is always smaller than the space
/// between groups.
nonisolated enum Space {
    /// A label and the figure it belongs to.
    static let xs: CGFloat = 4
    /// Lines of one thought.
    static let s: CGFloat = 8
    /// Items in a row.
    static let m: CGFloat = 12
    /// Card padding, and between cards.
    static let l: CGFloat = 16
    /// Between groups inside a card.
    static let xl: CGFloat = 24
    /// Around something standing alone.
    static let xxl: CGFloat = 32
}

/// The five accent themes the web offers (src/types/theme.ts), synced through
/// `users.accent_theme` so a choice follows the person across devices.
enum AccentTheme: String, CaseIterable, Identifiable {
    case forge, arctic, verdant, amethyst, steel
    var id: String { rawValue }

    var name: String { rawValue.capitalized }

    var blurb: String {
        switch self {
        case .forge: "Molten amber. The original."
        case .arctic: "Cold cyan, high contrast."
        case .verdant: "Deep emerald green."
        case .amethyst: "Rich violet."
        case .steel: "Muted blue-grey."
        }
    }

    /// The accent in dark appearance: accent-500 on the web, or -400 for the
    /// two accents whose -500 falls under 4.5:1 on the dark card.
    var darkHex: UInt32 {
        switch self {
        case .forge: 0xED7B16
        case .arctic: 0x06B6D4
        case .verdant: 0x10B981
        case .amethyst: 0xA78BFA
        case .steel: 0x94A3B8
        }
    }

    /// The accent in light appearance: accent-700 (-600 for Steel). The -500
    /// shades read as text at 2.4–2.8:1 on white; these clear 4.5:1 on both the
    /// white card and the paper background.
    var lightHex: UInt32 {
        switch self {
        case .forge: 0xB8470D
        case .arctic: 0x0E7490
        case .verdant: 0x047857
        case .amethyst: 0x6D28D9
        case .steel: 0x475569
        }
    }

    /// Increase Contrast: one step further from the surface in each appearance.
    private var lightHighContrastHex: UInt32 {
        switch self {
        case .forge: 0x933814
        case .arctic: 0x155E75
        case .verdant: 0x065F46
        case .amethyst: 0x5B21B6
        case .steel: 0x334155
        }
    }

    private var darkHighContrastHex: UInt32 {
        switch self {
        case .forge: 0xF5B76A
        case .arctic: 0x67E8F9
        case .verdant: 0x6EE7B7
        case .amethyst: 0xC4B5FD
        case .steel: 0xCBD5E1
        }
    }

    /// The accent as text, symbols, tint and fills. Every variant clears
    /// 4.5:1 against the surfaces it sits on (see Theme), and against its own
    /// `onAccent` label when it fills a button.
    var color: Color {
        let light = UIColor(hex: lightHex), dark = UIColor(hex: darkHex)
        let lightHigh = UIColor(hex: lightHighContrastHex), darkHigh = UIColor(hex: darkHighContrastHex)
        return Color(uiColor: UIColor { @Sendable traits in
            let high = traits.accessibilityContrast == .high
            if traits.userInterfaceStyle == .dark { return high ? darkHigh : dark }
            return high ? lightHigh : light
        })
    }

    /// Label colour on a filled accent button: white on the deep light-mode
    /// shades (5.3:1 or better), near-black on the bright dark-mode ones
    /// (7.0:1 or better) — the look of a stamp on hot steel.
    var onAccent: Color {
        Theme.adaptive(light: 0xFFFFFF, dark: 0x0C0B0A)
    }
}

/// Figures — a weight, reps, a streak, a rank — use SF's compressed width at
/// heavy weight: the native counterpart of the web's Oswald, but with Dynamic
/// Type for free. Names and labels stay in the default width.
extension Font {
    static func figure(_ style: Font.TextStyle = .largeTitle, weight: Font.Weight = .heavy) -> Font {
        .system(style, design: .default, weight: weight).width(.compressed)
    }

    /// A fixed point size, for a hero number; pair it with `@ScaledMetric` so it still follows Dynamic Type.
    static func figure(size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight).width(.compressed)
    }
}

extension UIColor {
    nonisolated convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

// `Heat`, the hot-metal ramp, lives in Shared/Heat.swift: the widgets use it too.

// MARK: - Shared view pieces

struct Card<Content: View>: View {
    var padding: CGFloat = Space.l
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Theme.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }
}

/// What a card holds, in its top line.
struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A figure over its label, used in stat rows.
struct Figure: View {
    let value: String
    let label: String
    /// The label colour itself, not `.primary`: inside a list header `.primary` resolves to grey.
    var tint: Color = Color(.label)

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.figure(.title))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A list of values to spin through, like the iOS timer: what a long press on
/// a number opens.
struct WheelSpec {
    let label: String
    let values: [Double]
    let current: Double
    let display: (Double) -> String
    let pick: (Double) -> Void

    /// Evenly spaced values from `range.lowerBound` in steps of `step`.
    init(label: String, range: ClosedRange<Double>, step: Double, current: Double,
         display: @escaping (Double) -> String, pick: @escaping (Double) -> Void) {
        let count = Int(((range.upperBound - range.lowerBound) / step).rounded(.down))
        self.label = label
        self.values = (0...count).map { range.lowerBound + Double($0) * step }
        self.current = current
        self.display = display
        self.pick = pick
    }
}

struct ValueWheel: View {
    let spec: WheelSpec

    var body: some View {
        VStack(spacing: 4) {
            Text(spec.label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 10)
            Picker(spec.label, selection: Binding(
                get: { nearest },
                set: { spec.pick(spec.values[$0]) }
            )) {
                ForEach(spec.values.indices, id: \.self) { i in
                    Text(spec.display(spec.values[i]))
                        .font(.figure(.title2))
                        .monospacedDigit()
                        .tag(i)
                }
            }
            .pickerStyle(.wheel)
            .frame(width: 200, height: 180)
        }
        .presentationCompactAdaptation(.popover)
    }

    /// The value already set may sit between steps (a typed 137): start on the closest.
    private var nearest: Int {
        guard let first = spec.values.first, spec.values.count > 1 else { return 0 }
        let step = spec.values[1] - first
        return min(max(Int(((spec.current - first) / step).rounded()), 0), spec.values.count - 1)
    }
}

struct ChangeLabel: View {
    /// A fraction: 0.12 is +12%.
    let change: Double?
    var body: some View {
        if let change {
            let flat = abs(change) < 0.025
            Label(Format.percent(change), systemImage: flat ? "arrow.right" : change > 0 ? "arrow.up.right" : "arrow.down.right")
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(flat ? Color.secondary : change > 0 ? Theme.success : Theme.danger)
                .monospacedDigit()
        }
    }
}

struct LoadFailed: View {
    let error: Error
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label(isOffline ? "You're offline" : "Couldn't load this", systemImage: isOffline ? "wifi.slash" : "exclamationmark.triangle")
        } description: {
            Text(error.localizedDescription)
        } actions: {
            Button("Try again") { Task { await retry() } }
                .secondaryAction()
        }
    }

    private var isOffline: Bool { (error as? APIError) == .offline }
}
