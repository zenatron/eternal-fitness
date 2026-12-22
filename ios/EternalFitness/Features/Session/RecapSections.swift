import Charts
import SwiftUI

/// The lower half of the "saved" screen: every set as a strip, this workout
/// against the last time you did it, each lift with its trend (the Strength
/// tab's rows, scoped to today), and what to load next time.
struct RecapSections: View {
    @Environment(AppModel.self) private var model
    let recap: SessionRecap
    /// Names of lifts that set a record today, from the server's answer.
    let records: Set<String>
    let sessionId: String?
    @State private var insights: StrengthInsights?
    @State private var previous: SessionSummary?

    private var metric: Bool { model.useMetric }
    private var accent: Color { model.accent.color }

    var body: some View {
        VStack(spacing: Space.l) {
            if recap.marks.count > 1 { strip }
            if !recap.lifts.isEmpty { versusLastTime }
            let next = recap.lifts.compactMap { lift in lift.nextTime.map { (lift, $0) } }
            if !next.isEmpty { nextTime(next) }
        }
        .task { await load() }
    }

    // MARK: Every set

    private var strip: some View {
        let heaviest = recap.marks.map(\.volume).max() ?? 1
        let order = recap.lifts.map(\.key)
        // The best set of each lift that set a record lights gold, like the hallmark on the billet.
        let recordSets: Set<Int> = Set(recap.lifts.filter { records.contains($0.name) }.compactMap { lift in
            recap.marks.indices.filter { recap.marks[$0].liftKey == lift.key }.max { recap.marks[$0].volume < recap.marks[$1].volume }
        })
        let groups = order.map { key in (key: key, count: recap.marks.filter { $0.liftKey == key }.count) }
        return Card {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Every set, in order").font(.headline)
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(recap.marks.enumerated()), id: \.offset) { i, mark in
                        let shade = (order.firstIndex(of: mark.liftKey) ?? 0).isMultiple(of: 2)
                        let record = recordSets.contains(i)
                        UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                            .fill(record ? AnyShapeStyle(LinearGradient(colors: [Theme.award, Theme.award.mix(with: .white, by: 0.35)],
                                                                         startPoint: .bottom, endPoint: .top))
                                         : AnyShapeStyle(accent.opacity(shade ? 1 : 0.55)))
                            .frame(height: max(6, 64 * mark.volume / heaviest))
                            .modifier(Hallmark(active: record, axis: .vertical))
                            .zIndex(record ? 1 : 0)
                    }
                }
                .frame(height: 64, alignment: .bottom)
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        ForEach(groups, id: \.key) { g in
                            Text(recap.lifts.first { $0.key == g.key }?.name ?? "")
                                .font(.caption2).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.tail)
                                .frame(width: geo.size.width * CGFloat(g.count) / CGFloat(max(1, recap.marks.count)), alignment: .leading)
                        }
                    }
                }
                .frame(height: 14)
                Text(recordSets.isEmpty ? "Bar height is the set's volume." : "Bar height is the set's volume. Gold sets set a record.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(recap.marks.count) sets across \(recap.lifts.count) lifts" + (recordSets.isEmpty ? "" : ", \(recordSets.count) set a record"))
    }

    // MARK: Vs. last time

    /// The workout against the last time you did it, then each lift against
    /// its own last session. One card, so "last time" means one thing to read.
    private var versusLastTime: some View {
        let up = recap.lifts.filter { ($0.change ?? 0) > 0.005 }.count
        let compared = recap.lifts.filter { $0.change != nil }.count
        return Card(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vs. last time").font(.headline)
                    if let previous, let day = previous.completedAt {
                        Text("Your last \(recap.templateName), \(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, Space.l).padding(.top, Space.l)

                if let previous, let totals = model.lastSessionTotals {
                    totalsRow(previous, totals: totals, up: up, compared: compared)
                        .padding(.horizontal, Space.l).padding(.top, Space.m)
                }

                HStack(alignment: .firstTextBaseline) {
                    Text("Each lift").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("best set · trend · change").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, Space.l).padding(.top, Space.l).padding(.bottom, 2)
                .accessibilityHidden(true)
                ForEach(Array(recap.lifts.enumerated()), id: \.element.id) { i, lift in
                    if i > 0 { Divider().padding(.leading, Space.l) }
                    liftRow(lift)
                }
            }
        }
    }

    private func totalsRow(_ previous: SessionSummary, totals: (seconds: Double, sets: Int, volume: Double), up: Int, compared: Int) -> some View {
        let volume = totals.volume - previous.totalVolume
        let minutes = previous.duration.map { Int(((totals.seconds - $0) / 60).rounded()) }
        return HStack {
            if totals.volume > 0 || previous.totalVolume > 0 {
                Figure(value: (volume >= 0 ? "+" : "−") + Format.volumeFigure(abs(volume)),
                       label: Format.unit(metric) + (volume >= 0 ? " more lifted" : " less lifted"),
                       tint: volume > 0 ? Theme.success : Color(.label))
            }
            if let minutes {
                Figure(value: minutes == 0 ? "Same" : "\(abs(minutes)) min",
                       label: minutes < 0 ? "faster" : minutes > 0 ? "longer" : "time")
            }
            if compared > 0 {
                Figure(value: "\(up) of \(compared)", label: up == 1 ? "lift improved" : "lifts improved")
            }
        }
    }

    private func liftRow(_ lift: SessionRecap.Lift) -> some View {
        let best = records.contains(lift.name)
        let series = points(for: lift)
        return HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 3) {
                Text(lift.name).font(.body.weight(.semibold)).lineLimit(1)
                HStack(spacing: Space.s) {
                    if let top = lift.top {
                        Text(Format.set(weight: top.weight, reps: top.reps, metric: metric)).monospacedDigit()
                    }
                    if best {
                        Label("New best", systemImage: "arrow.up")
                            .foregroundStyle(Theme.award)
                            .fontWeight(.semibold)
                            .labelStyle(TightLabelStyle())
                            .modifier(Hallmark(active: true, axis: .horizontal))
                    }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if series.count > 1 {
                Chart(Array(series.enumerated()), id: \.offset) { i, v in
                    LineMark(x: .value("i", i), y: .value("e1RM", v))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(accent)
                }
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(width: 72, height: 28)
                .accessibilityHidden(true)
            }
            ChangeLabel(change: lift.change).frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .accessibilityElement(children: .combine)
    }

    /// The lift's e1RM over the quarter, today last. Falls back to last time
    /// and today when the trend isn't in yet (fewer than three sessions).
    private func points(for lift: SessionRecap.Lift) -> [Double] {
        var series = insights?.exercises.first { $0.key == lift.key }?.points.map(\.e1rm) ?? []
        let today = lift.e1rm
        if series.isEmpty, let then = lift.previousE1rm { series = [then] }
        // The server's trend may predate this save; make sure today is the last point.
        if let today, series.last.map({ abs($0 - today) > 0.05 }) ?? true { series.append(today) }
        return Array(series.suffix(10))
    }

    // MARK: Next time

    /// A target per lift for the next session. Each row says what to load and
    /// why in a sentence; the line under the target says whether that's more
    /// weight (in the accent) or the same weight.
    private func nextTime(_ items: [(SessionRecap.Lift, SessionRecap.NextTime)]) -> some View {
        Card(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next time").font(.headline)
                    Text("What to aim for in your next \(recap.templateName), from how today went.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, Space.l).padding(.top, Space.l).padding(.bottom, Space.s)
                ForEach(Array(items.enumerated()), id: \.element.0.id) { i, item in
                    let (lift, next) = item
                    let delta = next.weight - (lift.workingWeight ?? next.weight)
                    if i > 0 { Divider().padding(.leading, Space.l) }
                    HStack(alignment: .top, spacing: Space.m) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(lift.name).font(.body.weight(.semibold)).lineLimit(1)
                            Text(next.reason).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(next.reps) × \(Format.number(next.weight, maxFraction: 2))")
                                .font(.figure(.title3, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(delta > 0 ? AnyShapeStyle(accent) : AnyShapeStyle(Color(.label)))
                            if delta > 0 {
                                Text("\(Format.number(delta, maxFraction: 2)) \(Format.unit(metric)) heavier")
                                    .font(.caption.weight(.semibold)).foregroundStyle(accent)
                            } else {
                                Text("same weight").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .fixedSize()
                    }
                    .padding(.horizontal, Space.l)
                    .padding(.vertical, Space.m)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(lift.name): \(Format.number(next.weight, maxFraction: 2)) \(Format.unit(metric)) for \(next.reps) reps"
                                        + (delta > 0 ? ", \(Format.number(delta, maxFraction: 2)) more than today. " : ", same weight. ") + next.reason)
                }
                Text("A suggestion only. Your saved workout keeps its numbers.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, Space.l).padding(.top, Space.xs).padding(.bottom, Space.l)
            }
        }
    }

    // MARK: Loading

    private func load() async {
        let query = ["period": "quarter"]
        insights = model.api.cached("api/insights", query: query) ?? insights
        let pageQuery = ["limit": "30"]
        pickPrevious(model.api.cached("api/session-json", query: pageQuery))
        async let fresh: StrengthInsights? = try? model.api.get("api/insights", query: query)
        async let page: SessionPage? = try? model.api.get("api/session-json", query: pageQuery)
        let (i, p) = await (fresh, page)
        if let i { insights = i }
        pickPrevious(p)
    }

    /// The last time this same workout was done, other than today's.
    private func pickPrevious(_ page: SessionPage?) {
        guard let page, recap.templateId != WorkoutController.adhocTemplateId else { return }
        if let match = page.sessions.first(where: { $0.workoutTemplateId == recap.templateId && $0.id != sessionId
            && ($0.completedAt ?? .distantFuture) < Date.now.addingTimeInterval(-600) }) {
            previous = match
        }
    }
}

/// An icon and title with caption-sized spacing.
private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}

/// What makes a record look like one: a warm glow, and a light that runs
/// across it now and then, like light catching a fresh hallmark. Still under
/// Reduce Motion (the glow stays).
struct Hallmark: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let active: Bool
    var axis: Axis = .horizontal
    @State private var sweep = false

    func body(content: Content) -> some View {
        if active {
            content
                .overlay {
                    if !reduceMotion {
                        GeometryReader { geo in
                            let length = axis == .horizontal ? geo.size.width : geo.size.height
                            let band = max(16, length * 0.5)
                            LinearGradient(colors: [.clear, .white.opacity(0.85), .clear],
                                           startPoint: axis == .horizontal ? .leading : .bottom,
                                           endPoint: axis == .horizontal ? .trailing : .top)
                                .frame(width: axis == .horizontal ? band : geo.size.width,
                                       height: axis == .horizontal ? geo.size.height : band)
                                // Runs well past the far edge, so each pass is followed by a rest.
                                .offset(x: axis == .horizontal ? (sweep ? length * 2.5 : -band) : 0,
                                        y: axis == .vertical ? (sweep ? -band - length * 1.5 : length) : 0)
                                // The repeat is scoped to the light band, so it can't catch layout changes elsewhere.
                                .animation(.linear(duration: 2.6).delay(0.6).repeatForever(autoreverses: false), value: sweep)
                        }
                        .mask(content)
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .shadow(color: Theme.award.opacity(0.75), radius: 6)
                .shadow(color: Theme.award.opacity(0.35), radius: 14)
                .onAppear {
                    guard !reduceMotion else { return }
                    sweep = true
                }
        } else {
            content
        }
    }
}
