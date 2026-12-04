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
            VStack(spacing: 16) {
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
                else { ProgressView().padding(40) }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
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
                    if let w = r.maxWeight { Figure(value: Format.number(w.value), label: "heaviest, \(u)\(w.reps.map { " × \($0)" } ?? "")") }
                    if let v = r.maxVolume { Figure(value: Format.volumeFigure(v.value), label: "best volume, \(u)") }
                }
            }
        }
        if h.history.count >= 2 && h.exerciseType != "cardio" {
            Card {
                VStack(alignment: .leading, spacing: 12) {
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
                                    .padding(6)
                                    .background(Theme.cardRaised, in: .rect(cornerRadius: 8))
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
                SectionLabel("Sessions").padding([.horizontal, .top], 16).padding(.bottom, 6)
                if h.history.isEmpty {
                    Text("You haven't logged this one yet.").foregroundStyle(.secondary).padding(16)
                }
                ForEach(Array(h.history.sorted { $0.performedAt > $1.performedAt }.enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Divider().padding(.leading, 16) }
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
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 4)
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

struct AchievementsView: View {
    @Environment(AppModel.self) private var model
    @State private var payload: AchievementsPayload?
    @State private var error: Error?

    private static let order = ["workouts_completed", "volume_lifted", "consistency_streak", "personal_records", "unique_exercises",
                                "workout_hours", "early_bird", "night_owl", "template_mastery", "monthly_warrior",
                                "total_distance", "cardio_sessions", "cardio_duration"]

    var body: some View {
        List {
            if let payload {
                Section {
                    HStack {
                        Figure(value: "\(payload.unlockedCount)", label: "unlocked")
                        Figure(value: "\(payload.totalCount)", label: "in all")
                    }
                    .listRowBackground(Color.clear)
                }
                ForEach(Self.order.filter { payload.achievements[$0] != nil } + payload.achievements.keys.filter { !Self.order.contains($0) }.sorted(), id: \.self) { key in
                    Section(key.replacingOccurrences(of: "_", with: " ").capitalized) {
                        ForEach(payload.achievements[key] ?? []) { a in
                            AchievementRow(achievement: a, metric: model.useMetric)
                                .listRowBackground(Theme.card)
                        }
                    }
                }
            } else if let error {
                LoadFailed(error: error, retry: load)
            } else {
                ProgressView()
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Achievements")
        .task { await load() }
    }

    private func load() async {
        payload = model.api.cached("api/user/achievements") ?? payload
        do { payload = try await model.api.get("api/user/achievements"); error = nil }
        catch { if payload == nil { self.error = error } }
    }
}

private struct AchievementRow: View {
    let achievement: AchievementsPayload.Achievement
    let metric: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(achievement.icon ?? "🏅")
                .font(.title2)
                .grayscale(achievement.isUnlocked ? 0 : 1)
                .opacity(achievement.isUnlocked ? 1 : 0.5)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(achievement.name).font(.body.weight(.semibold))
                    Text(achievement.tier.capitalized)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(tierColor.opacity(0.2), in: .capsule)
                        // Pale metals on their own tint fall near 2:1; pulled toward the
                        // label colour they still read as the medal and clear 4.5:1.
                        .foregroundStyle(tierColor.mix(with: Color(.label), by: 0.45))
                }
                Text(metric ? achievement.description : (achievement.imperialDescription ?? achievement.description))
                    .font(.caption).foregroundStyle(.secondary)
                if !achievement.isUnlocked, let pct = achievement.progressPercentage {
                    // A percentage, not "14 of 25": volume goals are stored in one unit
                    // and described in another, so a count could disagree with the text above.
                    HStack(spacing: 8) {
                        ProgressView(value: min(100, pct), total: 100)
                        Text(Format.percent(min(100, pct) / 100, signed: false))
                            .font(.caption2.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            if achievement.isUnlocked {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.award).accessibilityLabel("Unlocked")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// Medals keep their own colours, as on the web (TIER_COLORS).
    private var tierColor: Color {
        switch achievement.tier {
        case "bronze": Color(red: 0.80, green: 0.50, blue: 0.20)
        case "silver": Color(red: 0.60, green: 0.62, blue: 0.66)
        case "gold": Color(red: 0.85, green: 0.65, blue: 0.10)
        case "platinum": Color(red: 0.45, green: 0.70, blue: 0.80)
        default: .purple
        }
    }
}
