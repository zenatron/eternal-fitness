import SwiftUI

// The pieces every screen is built from. A screen that needs a button, a
// header or a calendar uses these, so the same thing looks the same everywhere.

// MARK: Buttons

/// The one thing to do on a screen: full width, filled with the accent. At
/// most one per screen.
private struct PrimaryAction: ViewModifier {
    @Environment(AppModel.self) private var model
    func body(content: Content) -> some View {
        content
            .buttonStyle(.glassProminent)
            .buttonSizing(.flexible)
            .controlSize(.large)
            .foregroundStyle(model.accent.onAccent)
    }
}

extension View {
    func primaryAction() -> some View { modifier(PrimaryAction()) }

    /// Anything else that needs a visible button. Quieter actions are plain
    /// accent text.
    func secondaryAction() -> some View { buttonStyle(.bordered).buttonBorderShape(.capsule) }
}

// MARK: Headers and rows

/// A list section's title, as big as what it introduces: "This month", a
/// lift's name. Inside a card, use `SectionLabel`; settings and forms keep the
/// system's own.
struct ListHeader: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.headline).foregroundStyle(Color(.label)).textCase(nil)
    }
}

extension View {
    func listHeader() -> some View { modifier(ListHeader()) }
}

/// Marks a row that opens something, where the list doesn't draw its own.
struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}

// MARK: Heat calendar

/// One day's training for the calendar.
struct HeatDay: Identifiable, Hashable {
    let date: Date
    var count = 0
    var volume = 0.0
    var id: Date { date }

    /// How hot it glows against the hottest day shown; nil when nothing was
    /// logged. A session that moved no weight still shows as warm.
    func heat(peak: Double) -> Double? {
        guard count > 0 else { return nil }
        return volume > 0 && peak > 0 ? 0.3 + 0.7 * volume / peak : 0.45
    }
}

extension Heat {
    /// Figures on the ramp: white on the red end, black on the yellow end,
    /// changing over where the two read equally well (about 4.5:1).
    static func ink(_ heat: Double) -> Color { heat >= 0.53 ? .black : .white }
}

/// Days in weeks, each trained one a tile lit on the forge ramp. History and
/// Progress both draw it, so a heavy day looks the same in either.
struct HeatCalendar: View {
    /// Consecutive days, oldest first.
    let days: [HeatDay]
    let metric: Bool
    /// Set to let days be picked.
    var selected: Binding<Date?>? = nil

    private var calendar: Calendar { .current }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    var body: some View {
        let peak = days.map(\.volume).max() ?? 0
        let blanks = days.first.map { (calendar.component(.weekday, from: $0.date) - calendar.firstWeekday + 7) % 7 } ?? 0
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 7)
        LazyVGrid(columns: columns, spacing: Space.xs) {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                Text(s).font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            ForEach(0..<blanks, id: \.self) { i in Color.clear.id("blank\(i)").accessibilityHidden(true) }
            ForEach(days) { day in
                let picked = selected?.wrappedValue.map { calendar.isDate($0, inSameDayAs: day.date) } ?? false
                let tile = Tile(day: day, heat: day.heat(peak: peak), metric: metric, selected: picked)
                if let selected {
                    Button {
                        withAnimation(.snappy) { selected.wrappedValue = picked ? nil : day.date }
                    } label: { tile }
                    .buttonStyle(.plain)
                    .disabled(tile.isFuture)
                    .accessibilityAddTraits(picked ? .isSelected : [])
                } else {
                    tile
                }
            }
        }
        // Seven columns share the phone's width: past this the dates collide.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private struct Tile: View {
        let day: HeatDay
        let heat: Double?
        let metric: Bool
        let selected: Bool

        var isToday: Bool { Calendar.current.isDateInToday(day.date) }
        var isFuture: Bool { day.date > .now && !isToday }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
            shape
                .fill(heat.map { Heat.color($0) } ?? .clear)
                .overlay { if isToday && heat == nil { shape.strokeBorder(.tint, lineWidth: 1.5) } }
                .overlay { if selected { shape.strokeBorder(Color(.label), lineWidth: 2.5).padding(-3) } }
                .overlay {
                    VStack(spacing: 2) {
                        Text(day.date.formatted(.dateTime.day()))
                            .font(.callout.weight(heat == nil ? .regular : .semibold))
                            .monospacedDigit()
                        if day.count > 1 {
                            // More than one session: pips under the date.
                            HStack(spacing: 3) {
                                ForEach(0..<min(day.count, 3), id: \.self) { _ in Circle().frame(width: 4, height: 4) }
                            }
                        }
                    }
                    .foregroundStyle(ink)
                }
                .aspectRatio(1, contentMode: .fit)
                .contentShape(.rect)
                .accessibilityElement()
                .accessibilityLabel(label)
        }

        private var ink: AnyShapeStyle {
            if let heat { return AnyShapeStyle(Heat.ink(heat)) }
            if isFuture { return AnyShapeStyle(.tertiary) }
            return isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)
        }

        private var label: String {
            let d = day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)) + (isToday ? ", today" : "")
            guard day.count > 0 else { return "\(d), nothing logged" }
            return "\(d), " + Format.count(day.count, "workout") + (day.volume > 0 ? ", " + Format.volume(day.volume, metric: metric) : "")
        }
    }
}

// MARK: Lists

/// A list on the app's page with its rows on the app's card. The system's own
/// rows are a cool grey in a sheet, which made every sheet look borrowed.
struct CardList<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        List { Group { content }.listRowBackground(Theme.card) }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
    }
}

/// The same for things to fill in.
struct CardForm<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        Form { Group { content }.listRowBackground(Theme.card) }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
    }
}
