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
                Card {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                        GridRow {
                            metric("\(Int(report.summary.workouts.value))", "workouts", report.summary.workouts)
                            metric(Format.volumeFigure(report.summary.volume.value), Format.unit(model.useMetric), report.summary.volume)
                        }
                        GridRow {
                            metric(Format.number(report.summary.hours.value), "hours", report.summary.hours)
                            metric("\(Int(report.summary.sets.value))", "sets", report.summary.sets)
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Volume")
                        Chart(report.frequency) { bucket in
                            BarMark(x: .value("Date", Format.day(bucket.date) ?? .now, unit: chartUnit(report.period.groupBy)),
                                    y: .value("Volume", bucket.volume))
                                .foregroundStyle(model.accent.color.gradient)
                                .cornerRadius(3)
                        }
                        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(Format.compact(d)) } } } }
                        .frame(height: 180)
                        .accessibilityLabel("Volume per \(report.period.groupBy)")
                    }
                }
                if !report.topExercises.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel("Most volume")
                            ForEach(report.topExercises.prefix(6)) { ex in
                                NavigationLink(value: ExerciseRoute(key: ex.name)) {
                                    HStack {
                                        Text(ex.name).foregroundStyle(.primary)
                                        Spacer()
                                        Text("\(Format.count(ex.sets, "set")) · \(Format.volume(ex.volume, metric: model.useMetric))")
                                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                                .buttonStyle(.plain)
                            }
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
        .toolbar { PeriodMenu(period: $period, all: ProgressPeriod.allCases.map { $0 }, label: \.label) }
    }

    private func chartUnit(_ group: String) -> Calendar.Component {
        switch group { case "week": .weekOfYear; case "month": .month; default: .day }
    }

    private func metric(_ value: String, _ label: String, _ m: ProgressReport.Metric) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Figure(value: value, label: label)
            if period != .all {
                if m.isNew { Text("New").font(.caption.weight(.semibold)).foregroundStyle(Theme.success) }
                else { ChangeLabel(change: m.change / 100) }
            }
        }
    }

    private func load() async {
        let query = ["period": period.rawValue]
        if report == nil || report?.period.label != period.rawValue { report = model.api.cached("api/progress", query: query) }
        do { report = try await model.api.get("api/progress", query: query); error = nil }
        catch { if !Task.isCancelled, report == nil { self.error = error } }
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
                if !stalled.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Stalled", systemImage: "pause.circle").font(.headline)
                            Text("No new best in three weeks: " + stalled.map(\.name).formatted(.list(type: .and)) + ". A rep range change or a deload week often moves it.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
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
                    if let pw = trend.perWeek, abs(pw) >= 0.1 {
                        Text("\(pw > 0 ? "+" : "")\(Format.number(pw))/wk").monospacedDigit()
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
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
    @State private var type = "oneRepMax"
    @State private var error: Error?

    private let types = [("oneRepMax", "Est. 1RM"), ("weight", "Heaviest"), ("volume", "Volume")]

    var body: some View {
        VStack(spacing: 16) {
            Picker("Record", selection: $type) {
                ForEach(types, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)

            if let list {
                let records = list.records.filter { $0.type == type }.sorted { $0.value > $1.value }
                if records.isEmpty {
                    ContentUnavailableView("No records yet", systemImage: "trophy", description: Text("Finish a workout and your bests appear here."))
                }
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(records.enumerated()), id: \.element.id) { i, r in
                            if i > 0 { Divider().padding(.leading, 16) }
                            NavigationLink(value: ExerciseRoute(key: r.exerciseName)) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.exerciseName).font(.body.weight(.medium)).foregroundStyle(.primary)
                                        Text(Format.relative(r.achievedAt)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(type == "volume" ? Format.volume(r.value, metric: model.useMetric) : Format.weight(r.value.rounded(), metric: model.useMetric))
                                        .font(.figure(.title3)).monospacedDigit()
                                }
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .contentShape(.rect)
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
        .task { await load() }
    }

    private func load() async {
        list = model.api.cached("api/personal-records") ?? list
        do { list = try await model.api.get("api/personal-records"); error = nil }
        catch { if !Task.isCancelled, list == nil { self.error = error } }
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
