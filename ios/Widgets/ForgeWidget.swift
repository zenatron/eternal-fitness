import SwiftUI
import WidgetKit

/// The forge on the Home Screen and Lock Screen: days lit, a flame the colour
/// of its heat, and either what to train or when it goes out.
struct ForgeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Forge", provider: ForgeProvider()) { entry in
            ForgeWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "eternalfitness://today"))
        }
        .configurationDisplayName("Forge")
        .description("How many days your forge has stayed lit, and what's best to train next.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

struct ForgeEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct ForgeProvider: TimelineProvider {
    func placeholder(in context: Context) -> ForgeEntry {
        ForgeEntry(date: .now, snapshot: WidgetSnapshot(streak: 12, heat: 0.7, heatAt: .now,
                                                        coolsAt: .now.addingTimeInterval(3 * 86400),
                                                        suggestion: "Push", readiness: 0.92))
    }

    func getSnapshot(in context: Context, completion: @escaping (ForgeEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : ForgeEntry(date: .now, snapshot: .load()))
    }

    /// The heat only falls between workouts, so the future is known: an entry
    /// every three hours shows it cooling, and one at `coolsAt` puts it out.
    /// The app reloads the timeline after each workout.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ForgeEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load()
        var dates = (0..<16).map { Date.now.addingTimeInterval(Double($0) * 3 * 3600) }
        if let cools = snapshot?.coolsAt, cools > .now {
            dates = dates.filter { $0 < cools } + [cools]
        }
        completion(Timeline(entries: dates.map { ForgeEntry(date: $0, snapshot: snapshot) }, policy: .atEnd))
    }
}

struct ForgeWidgetView: View {
    let entry: ForgeEntry
    @Environment(\.widgetFamily) private var family

    private var lit: Bool { entry.snapshot?.isLit(at: entry.date) ?? false }
    private var days: Int { entry.snapshot?.streak(at: entry.date) ?? 0 }
    private var heat: Double { entry.snapshot?.heat(at: entry.date) ?? 0 }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        default: small
        }
    }

    private var flame: some View {
        Image(systemName: lit ? "flame.fill" : "flame")
            .foregroundStyle(lit ? Heat.color(max(heat, 0.35)) : .secondary)
            .widgetAccentable()
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            flame.font(.title2)
            Spacer(minLength: 4)
            Text("\(days)")
                .font(.system(size: 44, weight: .bold).width(.compressed))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(days)))
            Text(lit ? "days lit" : "forge out").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(detail).font(.caption2.weight(.medium)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                flame
                Text(lit ? "\(days) days lit" : "Forge out").font(.headline)
            }
            Text(detail).font(.caption).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                flame.font(.caption)
                Text("\(days)").font(.system(.title3, weight: .bold).width(.compressed)).monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lit ? "Forge lit \(days) days" : "Forge out")
    }

    /// When it is close to going out, that; otherwise what to train.
    private var detail: String {
        guard let snapshot = entry.snapshot else { return "Open Eternal to light it" }
        if let cools = snapshot.coolsAt, lit {
            let hours = cools.timeIntervalSince(entry.date) / 3600
            if hours < 36 { return "Cools in \(max(1, Int(hours.rounded()))) h" }
        }
        if let name = snapshot.suggestion, let ready = snapshot.readiness {
            return "\(name) · \(Int((ready * 100).rounded()))% ready"
        }
        return lit ? "Lit" : "One workout lights it"
    }
}
