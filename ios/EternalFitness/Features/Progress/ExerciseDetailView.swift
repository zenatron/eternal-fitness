import Charts
import SwiftUI

/// One lift over time: its estimated 1RM, heaviest set and volume, its records
/// and every session it appeared in.
struct ExerciseDetailView: View {
    @Environment(AppModel.self) private var model
    let exerciseKey: String

    enum Series: String, CaseIterable, Identifiable {
        case e1rm = "Est. 1RM", heaviest = "Heaviest", volume = "Volume"
        var id: String { rawValue }
    }

    @State private var history: ExerciseHistory?
    @State private var error: Error?
    @State private var series: Series = .e1rm
    @State private var selected: Date?
    /// The in-content title has scrolled under the bar; show the bar's own.
    @State private var titleHidden = false

    private var title: String { history?.name ?? "" }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                // Exercise names run long ("Cable Rope Hammer Curls"), and a
                // system large title never wraps; it truncates. This one wraps.
                if history != nil {
                Text(title)
                    .font(.largeTitle.bold())
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                }
                if let h = history { content(h) }
                else if let error { LoadFailed(error: error, retry: load) }
                else { ProgressView().padding(Space.xxl) }
            }
            .padding(.horizontal)
            .padding(.bottom, Space.xl)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 44 } action: { _, hidden in
            withAnimation(.easeOut(duration: 0.15)) { titleHidden = hidden }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(title).font(.headline).lineLimit(1).opacity(titleHidden ? 1 : 0)
                    .accessibilityHidden(!titleHidden)
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func content(_ h: ExerciseHistory) -> some View {
        let metric = model.useMetric
        if !h.muscles.isEmpty {
            Text((h.muscles + h.equipment).joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let r = h.personalRecords {
            Card {
                HStack {
                    // Every figure is in the same unit, so it is said once per label the same way.
                    let u = Format.unit(metric)
                    if let e = r.maxOneRepMax { Figure(value: Format.number(e.value, maxFraction: 0), label: "best e1RM, \(u)") }
                    if let w = r.maxWeight { Figure(value: Format.number(w.value), label: "heaviest, \(u)" + (w.reps.map { $0 == 1 ? ", 1 rep" : ", \($0) reps" } ?? "")) }
                    if let v = r.maxVolume { Figure(value: Format.volumeFigure(v.value), label: "best volume, \(u)") }
                }
            }
        }
        if h.history.count >= 2 && h.exerciseType != "cardio" {
            Card {
                VStack(alignment: .leading, spacing: Space.m) {
                    Picker("Series", selection: $series) {
                        ForEach(Series.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    let points = h.history.sorted { $0.performedAt < $1.performedAt }
                    Chart {
                        ForEach(points) { p in
                            if let y = value(p) {
                                LineMark(x: .value("Date", p.performedAt), y: .value(series.rawValue, y))
                                    .interpolationMethod(.monotone)
                                    .foregroundStyle(model.accent.color)
                                PointMark(x: .value("Date", p.performedAt), y: .value(series.rawValue, y))
                                    .foregroundStyle(model.accent.color)
                                    .symbolSize(24)
                            }
                        }
                        if let selected, let p = nearest(points, to: selected), let y = value(p) {
                            RuleMark(x: .value("Date", p.performedAt))
                                .foregroundStyle(.secondary.opacity(0.4))
                                .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                                    VStack(spacing: 0) {
                                        Text(Format.number(y, maxFraction: 0)).font(.figure(.headline)).monospacedDigit()
                                        Text(p.performedAt.formatted(.dateTime.month().day())).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    .padding(Space.s)
                                    .background(Theme.cardRaised, in: .rect(cornerRadius: Radius.chip))
                                }
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXSelection(value: $selected)
                    .frame(height: 200)
                }
            }
        }
        Card(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("Sessions").padding([.horizontal, .top], Space.l).padding(.bottom, Space.s)
                if h.history.isEmpty {
                    Text("You haven't logged this one yet.").foregroundStyle(.secondary).padding(Space.l)
                }
                ForEach(Array(h.history.sorted { $0.performedAt > $1.performedAt }.enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Divider().padding(.leading, Space.l) }
                    NavigationLink(value: p.sessionId) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Format.relative(p.performedAt)).font(.body.weight(.medium)).foregroundStyle(.primary)
                                Text("\(Format.count(p.sets, "set")) · \(Format.count(p.totalReps, "rep"))").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let best = p.bestSet {
                                Text(Format.set(weight: best.weight, reps: best.reps, metric: metric)).monospacedDigit()
                            } else if let d = p.duration, d > 0 {
                                Text(Format.duration(seconds: d))
                            }
                        }
                        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, Space.xs)
        }
        .navigationDestination(for: String.self) { SessionDetailView(sessionId: $0) }
    }

    private func value(_ p: ExerciseHistory.Point) -> Double? {
        switch series {
        case .e1rm: p.oneRepMax
        case .heaviest: p.heaviest > 0 ? p.heaviest : nil
        case .volume: p.volume > 0 ? p.volume : nil
        }
    }

    private func nearest(_ points: [ExerciseHistory.Point], to date: Date) -> ExerciseHistory.Point? {
        points.min { abs($0.performedAt.timeIntervalSince(date)) < abs($1.performedAt.timeIntervalSince(date)) }
    }

    private func load() async {
        let path = "api/exercise/\(exerciseKey)/history"
        history = model.api.cached(path) ?? history
        do { history = try await model.api.get(path); error = nil }
        catch { if history == nil { self.error = error } }
    }
}
