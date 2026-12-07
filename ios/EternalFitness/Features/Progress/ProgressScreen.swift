import Charts
import SwiftUI

struct ProgressScreen: View {
    enum Section: String, CaseIterable, Identifiable {
        case overview = "Overview", strength = "Strength", muscles = "Muscles", records = "Records"
        var id: String { rawValue }
    }

    @State private var section: Section = .overview

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("View", selection: $section) {
                        ForEach(Section.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    switch section {
                    case .overview: OverviewSection()
                    case .strength: StrengthSection()
                    case .muscles: MusclesSection()
                    case .records: RecordsSection()
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Progress")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { AchievementsView() } label: { Image(systemName: "rosette") }
                        .accessibilityLabel("Achievements")
                }
            }
            .navigationDestination(for: ExerciseRoute.self) { ExerciseDetailView(exerciseKey: $0.key) }
        }
    }
}

/// The time window for the section on screen, as a toolbar menu: a second
/// row of segments under the section picker read as one control with nine
/// options, and the window is set far less often than the section is.
private struct PeriodMenu<Period: Hashable & Identifiable>: ToolbarContent {
    @Binding var period: Period
    let all: [Period]
    let label: KeyPath<Period, String>

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Picker("Period", selection: $period) {
                    ForEach(all) { Text($0[keyPath: label]).tag($0) }
                }
            } label: {
                Label(period[keyPath: label], systemImage: "calendar")
                    .labelStyle(.titleAndIcon)
                    .monospacedDigit()
            }
            .accessibilityLabel("Period")
            .accessibilityValue(period[keyPath: label])
        }
    }
}

// MARK: Overview

private struct OverviewSection: View {
    @Environment(AppModel.self) private var model
    @State private var period: ProgressPeriod = .month
    @State private var report: ProgressReport?
    @State private var error: Error?

    var body: some View {
        VStack(spacing: 16) {
            if let report {
                Headline(report: report, period: period, metric: model.useMetric)
                if report.frequency.contains(where: { $0.workouts > 0 }) {
                    ForgeLog(report: report, metric: model.useMetric)
                }
                if !report.topExercises.isEmpty {
                    TopLifts(exercises: Array(report.topExercises.prefix(6)), metric: model.useMetric, accent: model.accent.color)
                }
            } else if let error {
                LoadFailed(error: error, retry: load)
            } else {
                ProgressView().padding(40)
            }
        }
        .task(id: period) { await load() }
        .toolbar { PeriodMenu(period: $period, all: ProgressPeriod.allCases.map { $0 }, label: \.label) }
    }

    private func load() async {
        let query = ["period": period.rawValue]
        if report == nil || report?.period.label != period.rawValue { report = model.api.cached("api/progress", query: query) }
        do { report = try await model.api.get("api/progress", query: query); error = nil }
        catch { if !Task.isCancelled, report == nil { self.error = error } }
    }
}

private extension ProgressPeriod {
    /// "in the last 30 days", "this year", for the headline.
    var span: String {
        switch self {
        case .week: "in the last 7 days"
        case .month: "in the last 30 days"
        case .quarter: "in the last 90 days"
        case .year: "in the last year"
        case .all: "in all"
        }
    }
    var previous: String {
        switch self {
        case .week: "the 7 before"
        case .month: "the 30 before"
        case .quarter: "the 90 before"
        case .year: "the year before"
        case .all: ""
        }
    }
}

/// The period said as a sentence, then its ledger. The comparison is in words
/// because "+109%" in green next to every figure read as a scoreboard and
/// said nothing about which number mattered.
private struct Headline: View {
    let report: ProgressReport
    let period: ProgressPeriod
    let metric: Bool

    var body: some View {
        let s = report.summary
        Card {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(Format.count(Int(s.workouts.value), "workout")) \(period.span)")
                        .font(.title2.weight(.bold))
                    if let line = comparison(s.workouts) {
                        Text(line).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) { cells }
                    Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 12) {
                        GridRow { cell(Format.number(s.hours.value), "hours", s.hours); cell(Format.volumeFigure(s.volume.value), Format.unit(metric), s.volume) }
                        GridRow { cell("\(Int(s.sets.value))", "sets", s.sets); if s.distance.value > 0 { distance(s.distance) } }
                        if let c = s.calories, c.measured > 0 { GridRow { calories(c) } }
                    }
                }
                if let c = s.calories, c.measured > 0, c.measured < Int(s.workouts.value) {
                    Text("Calories cover the \(Format.count(c.measured, "workout")) linked to a Watch workout.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var cells: some View {
        let s = report.summary
        cell(Format.number(s.hours.value), "hours", s.hours)
        cell("\(Int(s.sets.value))", "sets", s.sets)
        cell(Format.volumeFigure(s.volume.value), Format.unit(metric), s.volume)
        if s.distance.value > 0 { distance(s.distance) }
        if let c = s.calories, c.measured > 0 { calories(c) }
    }

    /// Metres from the server, in the person's unit; runs and rides from the
    /// Watch land here once added.
    private func distance(_ m: ProgressReport.Metric) -> some View {
        let value = metric ? m.value / 1000 : m.value / 1609.344
        return cell(Format.number(value, maxFraction: value < 100 ? 1 : 0), metric ? "km" : "mi", m)
    }

    private func calories(_ c: ProgressReport.Calories) -> some View {
        cell(Format.compact(c.value), "kcal", .init(value: c.value, change: c.change, isNew: c.isNew))
    }

    private func cell(_ value: String, _ label: String, _ m: ProgressReport.Metric) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.figure(.title2)).monospacedDigit().lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary)
            if period != .all, !m.isNew, m.change != 0 {
                Text(Format.percent(m.change / 100))
                    .font(.caption2.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(m.change > 0 ? Theme.success : .secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func comparison(_ m: ProgressReport.Metric) -> String? {
        guard period != .all else { return nil }
        if m.isNew { return "None in \(period.previous)." }
        // value = previous × (1 + change), so the previous count is recoverable.
        let previous = Int((m.value / (1 + m.change / 100)).rounded())
        let diff = Int(m.value) - previous
        if diff == 0 { return "Same as \(period.previous)." }
        return "\(abs(diff)) \(diff > 0 ? "more" : "fewer") than \(period.previous)."
    }
}

/// Volume over the period, coloured like the forge: a heavy day glows, an
/// empty one is cold iron. Days are a calendar, so a missed week shows as a
/// gap in the week it happened; weeks and months are ingots by height.
private struct ForgeLog: View {
    let report: ProgressReport
    let metric: Bool

    private var peak: Double { max(1, report.frequency.map(\.volume).max() ?? 1) }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(report.period.groupBy == "day" ? "Each day" : report.period.groupBy == "week" ? "Each week" : "Each month")
                if report.period.groupBy == "day" { calendar } else { ingots }
                HStack(spacing: 8) {
                    if let best = report.frequency.max(by: { $0.volume < $1.volume }), best.volume > 0 {
                        Text("Heaviest \(label(best)): \(Format.volume(best.volume, metric: metric))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    legend
                }
            }
        }
    }

    private func heat(_ b: ProgressReport.Bucket) -> Double { b.volume > 0 ? 0.3 + 0.7 * b.volume / peak : 0 }

    private var calendar: some View {
        let cal = Calendar.current
        let days = report.frequency.compactMap { b in Format.day(b.date).map { (b, $0) } }
        let lead = days.first.map { (cal.component(.weekday, from: $0.1) - cal.firstWeekday + 7) % 7 } ?? 0
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        let ordered = Array(symbols[(cal.firstWeekday - 1)...] + symbols[..<(cal.firstWeekday - 1)])
        let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 7)
        return LazyVGrid(columns: columns, spacing: 5) {
            ForEach(Array(ordered.enumerated()), id: \.offset) { _, d in
                Text(d).font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
            }
            ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 34) }
            ForEach(days, id: \.0.id) { bucket, date in
                let trained = bucket.workouts > 0
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(trained ? AnyShapeStyle(Heat.color(heat(bucket))) : AnyShapeStyle(Color(.tertiarySystemFill)))
                    .frame(height: 34)
                    .overlay {
                        Text("\(cal.component(.day, from: date))")
                            .font(.caption2.weight(trained ? .bold : .regular)).monospacedDigit()
                            .foregroundStyle(trained ? (heat(bucket) > 0.75 ? Color.black.opacity(0.75) : .white) : Color.secondary)
                    }
                    .overlay {
                        if cal.isDateInToday(date) {
                            RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color(.label).opacity(0.5), lineWidth: 1.5)
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).month().day()))
                    .accessibilityValue(trained ? "\(Format.count(bucket.workouts, "workout")), \(Format.volume(bucket.volume, metric: metric))" : "Rest")
            }
        }
    }

    private var ingots: some View {
        Chart(report.frequency) { b in
            BarMark(x: .value("Date", Format.day(b.date) ?? .now, unit: report.period.groupBy == "week" ? .weekOfYear : .month),
                    y: .value("Volume", b.volume))
                .foregroundStyle(Heat.color(heat(b)))
                .cornerRadius(4)
        }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(Format.compact(d)) } } } }
        .frame(height: 160)
        .accessibilityLabel("Volume per \(report.period.groupBy)")
    }

    private var legend: some View {
        HStack(spacing: 3) {
            Text("Light").font(.caption2).foregroundStyle(.tertiary)
            ForEach([0.3, 0.55, 0.8, 1.0], id: \.self) { h in
                RoundedRectangle(cornerRadius: 2).fill(Heat.color(h)).frame(width: 10, height: 10)
            }
            Text("Heavy").font(.caption2).foregroundStyle(.tertiary)
        }
        .accessibilityHidden(true)
    }

    private func label(_ b: ProgressReport.Bucket) -> String {
        guard let d = Format.day(b.date) else { return b.date }
        switch report.period.groupBy {
        case "day": return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        case "week": return "week of " + d.formatted(.dateTime.month(.abbreviated).day())
        default: return d.formatted(.dateTime.month(.wide).year())
        }
    }
}

/// Where the work went: each lift's share of the heaviest one, as a bar.
private struct TopLifts: View {
    let exercises: [ProgressReport.TopExercise]
    let metric: Bool
    let accent: Color

    var body: some View {
        let top = max(1, exercises.first?.volume ?? 1)
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Most volume")
                ForEach(exercises) { ex in
                    NavigationLink(value: ExerciseRoute(key: ex.name)) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(ex.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                                Spacer()
                                Text(Format.volume(ex.volume, metric: metric)).font(.subheadline).monospacedDigit()
                            }
                            GeometryReader { geo in
                                Capsule().fill(accent.opacity(0.15))
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(accent).frame(width: max(4, geo.size.width * ex.volume / top))
                                    }
                            }
                            .frame(height: 5)
                            Text("\(Format.count(ex.sets, "set")) over \(Format.count(ex.sessions, "session"))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: Strength

private struct StrengthSection: View {
    @Environment(AppModel.self) private var model
    @State private var period: InsightsPeriod = .quarter
    @State private var insights: StrengthInsights?
    @State private var error: Error?

    var body: some View {
        VStack(spacing: 16) {
            if let insights {
                let trends = insights.exercises.sorted { ($0.change ?? -1) > ($1.change ?? -1) }
                let stalled = trends.filter { $0.stalled == true }
                let fresh = trends.filter(\.bestThisWeek).sorted { ($0.daysSinceBest ?? 0) < ($1.daysSinceBest ?? 0) }
                if !fresh.isEmpty || !stalled.isEmpty {
                    LiftNews(fresh: fresh, stalled: stalled, accent: model.accent.color)
                }
                if trends.isEmpty {
                    ContentUnavailableView("Not enough data yet", systemImage: "chart.line.uptrend.xyaxis",
                                           description: Text("A lift shows a trend after three sessions."))
                }
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(trends.enumerated()), id: \.element.id) { i, trend in
                            if i > 0 { Divider().padding(.leading, 16) }
                            NavigationLink(value: ExerciseRoute(key: trend.key)) {
                                TrendRow(trend: trend, metric: model.useMetric, accent: model.accent.color)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else if let error {
                LoadFailed(error: error, retry: load)
            } else {
                ProgressView().padding(40)
            }
        }
        .task(id: period) { await load() }
        .toolbar { PeriodMenu(period: $period, all: InsightsPeriod.allCases.map { $0 }, label: \.label) }
    }

    private func load() async {
        let query = ["period": period.rawValue]
        insights = model.api.cached("api/insights", query: query) ?? insights
        do { insights = try await model.api.get("api/insights", query: query); error = nil }
        catch { if !Task.isCancelled, insights == nil { self.error = error } }
    }
}

private struct TrendRow: View {
    let trend: StrengthInsights.ExerciseTrend
    let metric: Bool
    let accent: Color

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(trend.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                HStack(spacing: 8) {
                    Text("e1RM \(Format.number(trend.current, maxFraction: 0)) \(Format.unit(metric))").monospacedDigit()
                    if trend.stalled == true, let day = trend.lastBestDay {
                        Label("No best since \(Format.relative(Format.day(day)))", systemImage: "pause")
                    } else if trend.bestThisWeek {
                        Label("New best", systemImage: "arrow.up").foregroundStyle(accent)
                    } else if let pw = trend.perWeek, abs(pw) >= 0.1 {
                        Text("\(pw > 0 ? "+" : "")\(Format.number(pw))/wk").monospacedDigit()
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
                .labelStyle(TightLabel())
                .lineLimit(1)
            }
            Spacer()
            Chart(Array(trend.points.enumerated()), id: \.offset) { i, p in
                LineMark(x: .value("i", i), y: .value("e1RM", p.e1rm))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(accent)
            }
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(width: 72, height: 28)
            .accessibilityHidden(true)
            ChangeLabel(change: trend.change).frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(.rect)
    }
}

/// An icon and title with caption-sized spacing; the system label's gap is
/// sized for body text and pushed "New best" onto two lines.
private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}

/// What changed lately, good news first. Each lift is named in the heading so
/// the card can't be read as a verdict on all training.
private struct LiftNews: View {
    let fresh: [StrengthInsights.ExerciseTrend]
    let stalled: [StrengthInsights.ExerciseTrend]
    let accent: Color

    var body: some View {
        Card(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if !fresh.isEmpty {
                    item(icon: "arrow.up.circle.fill", tint: accent,
                         title: fresh.count == 1 ? "New best: \(fresh[0].name)" : "New bests on \(fresh.count) lifts",
                         detail: fresh.count == 1 ? when(fresh[0]) : names(fresh),
                         route: fresh.count == 1 ? fresh[0].key : nil)
                }
                if !fresh.isEmpty && !stalled.isEmpty { Divider().padding(.leading, 52) }
                if !stalled.isEmpty {
                    item(icon: "pause.circle", tint: .secondary,
                         title: stalled.count == 1 ? "\(stalled[0].name) has stalled" : "\(stalled.count) lifts have stalled",
                         detail: stalledDetail,
                         route: stalled.count == 1 ? stalled[0].key : nil)
                }
            }
        }
    }

    private var stalledDetail: String {
        let tip = "A rep range change or a deload week often moves it."
        if stalled.count == 1, let t = stalled.first {
            if let day = t.lastBestDay, t.sessionsSinceBest > 0 {
                return "No new best since \(Format.relative(Format.day(day))), over \(Format.count(t.sessionsSinceBest, "session")). " + tip
            }
            return "No new best in three weeks. " + tip
        }
        return names(stalled) + ": no new best in three weeks. " + tip
    }

    private func when(_ t: StrengthInsights.ExerciseTrend) -> String {
        guard let day = t.lastBestDay else { return "" }
        return Format.relative(Format.day(day)) + ", e1RM \(Format.number(t.current, maxFraction: 0))"
    }

    private func names(_ ts: [StrengthInsights.ExerciseTrend]) -> String {
        ts.map(\.name).formatted(.list(type: .and))
    }

    @ViewBuilder
    private func item(icon: String, tint: some ShapeStyle, title: String, detail: String, route: String?) -> some View {
        let row = HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if route != nil { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
        }
        .padding(16)
        .contentShape(.rect)
        if let route {
            NavigationLink(value: ExerciseRoute(key: route)) { row }.buttonStyle(.plain)
        } else {
            row
        }
    }
}

// MARK: Muscles

private struct MusclesSection: View {
    @Environment(AppModel.self) private var model
    @State private var insights: StrengthInsights?
    @State private var error: Error?

    var body: some View {
        VStack(spacing: 16) {
            if let insights {
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Hard sets, last 7 days").font(.headline)
                        Text("Counts a workout the moment it's logged. The shaded band is the commonly cited 10–20 sets a week for growth.")
                            .font(.footnote).foregroundStyle(.secondary)
                        SetsPerWeekBars(regions: insights.regions.sorted { $0.setsThisWeek > $1.setsThisWeek },
                                        color: model.accent.color)
                    }
                }
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(insights.regions.enumerated()), id: \.element.id) { i, r in
                            if i > 0 { Divider().padding(.leading, 16) }
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.label).font(.body.weight(.semibold))
                                    Text(r.exercises.prefix(3).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                ChangeLabel(change: r.change)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            } else if let error {
                LoadFailed(error: error, retry: load)
            } else {
                ProgressView().padding(40)
            }
        }
        .task { await load() }
    }

    private func load() async {
        insights = model.api.cached("api/insights", query: ["period": "90d"]) ?? insights
        do { insights = try await model.api.get("api/insights", query: ["period": "90d"]); error = nil }
        catch { if !Task.isCancelled, insights == nil { self.error = error } }
    }
}

// MARK: Records

private struct RecordsSection: View {
    @Environment(AppModel.self) private var model
    @State private var list: RecordList?
    @State private var error: Error?

    /// Every record one lift holds, for one row.
    struct Lift: Identifiable {
        let name: String
        var records: [String: RecordList.Record] = [:]
        var id: String { name }
        var latest: RecordList.Record? { records.values.max { ($0.achievedAt ?? .distantPast) < ($1.achievedAt ?? .distantPast) } }
    }

    private static let fresh: TimeInterval = 14 * 86400

    var body: some View {
        VStack(spacing: 16) {
            if let list {
                let lifts = group(list.records)
                if lifts.isEmpty {
                    ContentUnavailableView("No records yet", systemImage: "trophy", description: Text("Finish a workout and your bests appear here."))
                } else {
                    let cutoff = Date.now.addingTimeInterval(-Self.fresh)
                    let recent = lifts.filter { ($0.latest?.achievedAt ?? .distantPast) > cutoff }
                    let older = lifts.filter { ($0.latest?.achievedAt ?? .distantPast) <= cutoff }
                    if !recent.isEmpty { block("Set in the last two weeks", recent) }
                    if !older.isEmpty { block(recent.isEmpty ? "Your bests" : "Earlier", older) }
                }
            } else if let error {
                LoadFailed(error: error, retry: load)
            } else {
                ProgressView().padding(40)
            }
        }
        .task { await load() }
    }

    private func block(_ title: String, _ lifts: [Lift]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title).padding(.horizontal, 4)
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(lifts.enumerated()), id: \.element.id) { i, lift in
                        if i > 0 { Divider().padding(.leading, 38) }
                        NavigationLink(value: ExerciseRoute(key: lift.name)) {
                            RecordRow(lift: lift, metric: model.useMetric)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func group(_ records: [RecordList.Record]) -> [Lift] {
        var byName: [String: Lift] = [:]
        for r in records { byName[r.exerciseName, default: Lift(name: r.exerciseName)].records[r.type] = r }
        return byName.values.sorted { ($0.latest?.achievedAt ?? .distantPast) > ($1.latest?.achievedAt ?? .distantPast) }
    }

    private func load() async {
        list = model.api.cached("api/personal-records") ?? list
        do { list = try await model.api.get("api/personal-records"); error = nil }
        catch { if !Task.isCancelled, list == nil { self.error = error } }
    }
}

/// One lift's bests. The dot is the newest record's heat: white-hot the day
/// it was set, cooling to grey over a few weeks, the same metal as the forge.
private struct RecordRow: View {
    let lift: RecordsSection.Lift
    let metric: Bool

    var body: some View {
        let latest = lift.latest
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(Heat.color(heat(latest?.achievedAt)))
                .frame(width: 10, height: 10)
                .padding(.top, 7)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(lift.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                if let latest {
                    Text("\(Format.relative(latest.achievedAt)) · \(Format.prType(latest.type))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !details.isEmpty {
                    Text(details).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer(minLength: 8)
            if let (value, label) = headline {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(value).font(.figure(.title2)).monospacedDigit()
                    Text(label).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func heat(_ date: Date?) -> Double {
        guard let date else { return 0 }
        let days = max(0, Date.now.timeIntervalSince(date) / 86400)
        return pow(0.5, days / 7)
    }

    /// The figure on the right: e1RM for lifts, the longest or farthest for cardio.
    private var headline: (String, String)? {
        let u = Format.unit(metric)
        if let r = lift.records["oneRepMax"] { return (Format.number(r.value.rounded(), maxFraction: 0), "e1RM, \(u)") }
        if let r = lift.records["weight"] { return (Format.number(r.value), "heaviest, \(u)") }
        if let r = lift.records["distance"] { return (Format.distance(meters: r.value, metric: metric), "farthest") }
        if let r = lift.records["duration"] { return (Format.duration(seconds: r.value), "longest") }
        if let r = lift.records["volume"] { return (Format.volumeFigure(r.value), "volume, \(u)") }
        return nil
    }

    /// The other bests, in a line.
    private var details: String {
        var parts: [String] = []
        if lift.records["oneRepMax"] != nil, let w = lift.records["weight"] {
            parts.append("Heaviest " + (w.reps.map { "\($0) × " } ?? "") + Format.number(w.value))
        }
        if let v = lift.records["volume"], headline?.1.hasPrefix("volume") != true {
            parts.append("Best day \(Format.volume(v.value, metric: metric))")
        }
        if lift.records["distance"] != nil, let d = lift.records["duration"] {
            parts.append("Longest \(Format.duration(seconds: d.value))")
        }
        return parts.joined(separator: " · ")
    }
}

/// Hard sets per muscle as plain rows: the name in its own column, the bar,
/// the figure. Swift Charts laid the names over the bars at this width, and a
/// row per muscle reads like a training log anyway. The 10–20 band runs
/// through every row so each bar can be judged against it.
private struct SetsPerWeekBars: View {
    let regions: [StrengthInsights.RegionTrend]
    let color: Color

    var body: some View {
        let scale = max(22, (regions.map(\.setsThisWeek).max() ?? 0) * 1.1)
        VStack(spacing: 0) {
            ForEach(regions) { r in
                HStack(spacing: 10) {
                    Text(r.label)
                        .font(.subheadline)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: 92, alignment: .leading)
                    GeometryReader { geo in
                        let w = geo.size.width
                        ZStack(alignment: .leading) {
                            Rectangle().fill(color.opacity(0.13))
                                .frame(width: w * 10 / scale)
                                .offset(x: w * 10 / scale)
                            Capsule().fill(color)
                                .frame(width: max(3, w * min(r.setsThisWeek, scale) / scale), height: 10)
                        }
                        .frame(maxHeight: .infinity, alignment: .leading)
                    }
                    Text(Format.number(r.setsThisWeek))
                        .font(.caption).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 30, alignment: .trailing)
                }
                .frame(height: 28)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(r.label), \(Format.number(r.setsThisWeek)) hard sets in the last seven days")
            }
            // The band's edges, under the last row.
            HStack(spacing: 10) {
                Color.clear.frame(width: 92, height: 1)
                GeometryReader { geo in
                    let w = geo.size.width
                    ForEach([10.0, 20.0], id: \.self) { mark in
                        Text(Format.number(mark))
                            .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                            .fixedSize()
                            .position(x: w * mark / scale, y: 8)
                    }
                }
                Color.clear.frame(width: 30, height: 1)
            }
            .frame(height: 16)
            .accessibilityHidden(true)
        }
    }
}
