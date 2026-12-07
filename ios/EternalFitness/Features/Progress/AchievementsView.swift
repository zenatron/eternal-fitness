import SwiftUI

/// Achievements as struck tokens: each category is a track of up to five,
/// one per stage of making something (ore, ingot, billet, forging,
/// masterwork), struck as you earn them. The page answers what to go for
/// next, so it opens with the three you're closest to, then one row per
/// track instead of one per achievement.
struct AchievementsView: View {
    @Environment(AppModel.self) private var model
    @State private var payload: AchievementsPayload?
    @State private var error: Error?
    @ScaledMetric(relativeTo: .title3) private var tallyCoin: CGFloat = 40
    /// A track to open straight away (previews).
    var openTrack: String? = nil
    @State private var path: Track?

    var body: some View {
        ScrollView {
            if let payload {
                let tracks = Track.all(from: payload)
                VStack(alignment: .leading, spacing: 0) {
                    tally(payload, tracks: tracks)
                    let closest = Self.closest(tracks)
                    if !closest.isEmpty {
                        heading("Closest to earning")
                        Card(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(closest.enumerated()), id: \.element.achievement.id) { i, item in
                                    if i > 0 { Divider().padding(.leading, 72) }
                                    NavigationLink { TrackDetail(track: item.track, metric: model.useMetric) } label: {
                                        ClosestRow(track: item.track, achievement: item.achievement, metric: model.useMetric)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    heading("All categories")
                    Card(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                                if i > 0 { Divider().padding(.leading, 16) }
                                NavigationLink { TrackDetail(track: track, metric: model.useMetric) } label: {
                                    TrackRow(track: track, metric: model.useMetric)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 22, style: .continuous))
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
            } else if let error {
                LoadFailed(error: error, retry: load)
            } else {
                ProgressView().padding(.top, 80)
            }
        }
        #if DEBUG
        .defaultScrollAnchor(PreviewHarness.scrollAnchor)
        #endif
        .background(Theme.background)
        .navigationTitle("Achievements")
        .navigationDestination(item: $path) { TrackDetail(track: $0, metric: model.useMetric) }
        .task {
            await load()
            if let openTrack, let payload { path = Track.all(from: payload).first { $0.id == openTrack } }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .padding(.top, 24).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    /// What's been earned, counted by tier, and what it has paid.
    private func tally(_ payload: AchievementsPayload, tracks: [Track]) -> some View {
        let struck = tracks.flatMap(\.marks).filter(\.isUnlocked)
        let earned = struck.reduce(0) { $0 + $1.points }
        let best = Tier.allCases.last { t in struck.contains { $0.tier == t.rawValue } } ?? .ore
        return VStack(alignment: .leading, spacing: 14) {
            (Text("\(payload.unlockedCount) of \(payload.totalCount)").foregroundStyle(Color(.label)).fontWeight(.semibold)
                + Text(" earned · ").foregroundStyle(.secondary)
                + Text("\(earned.formatted()) XP").foregroundStyle(Color(.label)).fontWeight(.semibold)
                + Text(" from them").foregroundStyle(.secondary))
                .font(.subheadline)
            // Eight tiers in two rows of four: a single row would shrink the
            // names past reading.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top), count: 4), spacing: 16) {
                ForEach(Tier.allCases, id: \.self) { tier in
                    let count = struck.filter { $0.tier == tier.rawValue }.count
                    VStack(spacing: 6) {
                        ForgeToken(tier: tier, state: count > 0 ? .struck : .blank, size: min(tallyCoin, 52))
                        Text("\(count)")
                            .font(.figure(.title3, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(count > 0 ? AnyShapeStyle(LinearGradient(colors: [tier.color.mix(with: .white, by: 0.5), tier.color],
                                                                                       startPoint: .top, endPoint: .bottom))
                                                       : AnyShapeStyle(Color(.tertiaryLabel)))
                        Text(tier.name).font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, 2)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(tier.name): \(count)")
                }
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        // The forge's light on the tray, coloured by your best tier.
        .background {
            // Elliptical, reaching clear before its own edges, so it has no box.
            EllipticalGradient(colors: [best.color.opacity(0.3), Heat.color(0.6).opacity(0.08), .clear],
                               center: UnitPoint(x: 0.5, y: 0.62), startRadiusFraction: 0, endRadiusFraction: 0.5)
                .padding(.horizontal, -40).padding(.vertical, -30)
                .allowsHitTesting(false)
        }
    }

    /// The locked marks with the most progress, one per track.
    static func closest(_ tracks: [Track]) -> [(track: Track, achievement: AchievementsPayload.Achievement)] {
        tracks.compactMap { t in t.next.map { (t, $0) } }
            .filter { ($0.1.progressPercentage ?? 0) > 0 }
            .sorted { ($0.1.progressPercentage ?? 0) > ($1.1.progressPercentage ?? 0) }
            .prefix(3)
            .map { $0 }
    }

    private func load() async {
        payload = model.api.cached("api/user/achievements") ?? payload
        do { payload = try await model.api.get("api/user/achievements"); error = nil }
        catch { if payload == nil { self.error = error } }
    }
}

// MARK: - Model

/// One category's marks, in tier order.
struct Track: Identifiable, Hashable {
    let id: String
    let name: String
    let marks: [AchievementsPayload.Achievement]

    var struck: Int { marks.filter(\.isUnlocked).count }
    var next: AchievementsPayload.Achievement? { marks.first { !$0.isUnlocked } }

    private static let names: [String: String] = [
        "workouts_completed": "Workouts", "volume_lifted": "Volume", "consistency_streak": "Streak",
        "personal_records": "Records", "unique_exercises": "Exercises", "workout_hours": "Hours trained",
        "early_bird": "Early bird", "night_owl": "Night owl", "template_mastery": "Same workout",
        "monthly_warrior": "Big month", "total_distance": "Distance", "cardio_sessions": "Cardio",
        "cardio_duration": "Cardio time", "dedication": "Active weeks",
    ]
    private static let order = ["workouts_completed", "volume_lifted", "consistency_streak", "personal_records", "unique_exercises",
                                "workout_hours", "dedication", "early_bird", "night_owl", "template_mastery", "monthly_warrior",
                                "total_distance", "cardio_sessions", "cardio_duration"]

    static func all(from payload: AchievementsPayload) -> [Track] {
        let keys = order.filter { payload.achievements[$0] != nil }
            + payload.achievements.keys.filter { !order.contains($0) }.sorted()
        return keys.map { key in
            let marks = (payload.achievements[key] ?? []).sorted {
                (Tier(rawValue: $0.tier).flatMap { Tier.allCases.firstIndex(of: $0) } ?? 9)
                    < (Tier(rawValue: $1.tier).flatMap { Tier.allCases.firstIndex(of: $0) } ?? 9)
            }
            return Track(id: key, name: names[key] ?? key.replacingOccurrences(of: "_", with: " ").capitalized, marks: marks)
        }
    }
}

extension AchievementsPayload.Achievement {
    var tierValue: Tier { Tier(rawValue: tier) ?? .ore }
    func text(metric: Bool) -> String { metric ? description : (imperialDescription ?? description) }
    /// 0...1, for a ring.
    var fraction: Double { min(1, max(0, (progressPercentage ?? 0) / 100)) }
}

// MARK: - Rows

private struct ClosestRow: View {
    let track: Track
    let achievement: AchievementsPayload.Achievement
    let metric: Bool
    @ScaledMetric(relativeTo: .body) private var coin: CGFloat = 44

    var body: some View {
        let tier = achievement.tierValue
        HStack(spacing: 14) {
            ForgeToken(tier: tier, state: .next(achievement.fraction), size: min(coin, 60))
            VStack(alignment: .leading, spacing: 2) {
                Text(achievement.name).font(.body.weight(.semibold))
                Text(achievement.text(metric: metric))
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(Format.percent(achievement.fraction, signed: false))
                .font(.figure(.title2, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(LinearGradient(colors: [tier.color.mix(with: .white, by: 0.55), tier.color],
                                                startPoint: .top, endPoint: .bottom))
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(achievement.name), \(tier.name), \(track.name)")
        .accessibilityValue("\(Format.percent(achievement.fraction, signed: false)). \(achievement.text(metric: metric))")
    }
}

private struct TrackRow: View {
    let track: Track
    let metric: Bool
    @ScaledMetric(relativeTo: .body) private var coin: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(track.name).font(.headline)
                Spacer()
                Text("\(track.struck) of \(track.marks.count)")
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            // Up to eight tokens: smaller and closer past six, so the row and its
            // percentage still fit.
            let crowded = track.marks.count > 6
            HStack(spacing: crowded ? 5 : 8) {
                ForEach(track.marks) { mark in
                    ForgeToken(tier: mark.tierValue, state: state(mark), size: min(crowded ? coin * 0.84 : coin, crowded ? 32 : 40))
                }
                Spacer(minLength: 8)
                if let next = track.next {
                    Text(Format.percent(next.fraction, signed: false))
                        .font(.figure(.title3, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(next.fraction > 0 ? AnyShapeStyle(next.tierValue.ink) : AnyShapeStyle(.tertiary))
                }
            }
            if let next = track.next {
                (Text("Next: ").foregroundStyle(.secondary) + Text(next.name).foregroundStyle(Color(.label))
                    + Text(" · " + next.text(metric: metric)).foregroundStyle(.secondary))
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("All earned", systemImage: "checkmark.seal.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(track.marks.last?.tierValue.ink ?? Color(.label))
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(track.name)
        .accessibilityValue("\(track.struck) of \(track.marks.count) earned. "
                            + (track.next.map { "Next: \($0.name), \(Format.percent($0.fraction, signed: false))" } ?? "All earned."))
    }

    private func state(_ mark: AchievementsPayload.Achievement) -> ForgeToken.State {
        if mark.isUnlocked { return .struck }
        return mark.id == track.next?.id ? .next(mark.fraction) : .blank
    }
}

/// One track's marks in full: what each takes, what it pays, how far along.
private struct TrackDetail: View {
    let track: Track
    let metric: Bool
    @ScaledMetric(relativeTo: .headline) private var detailCoin: CGFloat = 56

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                hero
                ForEach(track.marks) { mark in
                    let tier = mark.tierValue
                    let isNext = mark.id == track.next?.id
                    Card {
                        HStack(alignment: .top, spacing: 16) {
                            ForgeToken(tier: tier, state: mark.isUnlocked ? .struck : isNext ? .next(mark.fraction) : .blank, size: min(detailCoin, 72))
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(mark.name).font(.headline)
                                    Spacer()
                                    Text("+\(mark.points) XP").font(.footnote.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                                Text(mark.text(metric: metric)).font(.subheadline).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Group {
                                    if mark.isUnlocked {
                                        Label { Text("Earned").foregroundStyle(.secondary) } icon: {
                                            Image(systemName: "checkmark.seal.fill").foregroundStyle(tier.color)
                                        }
                                    } else if isNext {
                                        ProgressView(value: mark.fraction).tint(tier.color)
                                        Text("\(Format.percent(mark.fraction, signed: false)) done").foregroundStyle(.secondary)
                                    } else {
                                        Label("Locked until the one above", systemImage: "lock.fill").foregroundStyle(.tertiary)
                                    }
                                }
                                .font(.footnote.weight(.medium))
                                .padding(.top, 4)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle(track.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The mark you're working on (or the last one, when all are struck),
    /// big, flipping in like a coin landing face up.
    @ViewBuilder
    private var hero: some View {
        let focus = track.next ?? track.marks.last
        if let focus, let i = track.marks.firstIndex(of: focus) {
            HeroCoin(tier: focus.tierValue, state: focus.isUnlocked ? .struck : .next(focus.fraction))
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
                .background {
                    EllipticalGradient(colors: [focus.tierValue.color.opacity(0.4), focus.tierValue.color.opacity(0.08), .clear],
                                       center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                        .padding(.horizontal, -20)
                        .allowsHitTesting(false)
                }
            VStack(spacing: 2) {
                Text(focus.isUnlocked ? "All \(track.marks.count) earned · top level" : "Working on").font(.footnote).foregroundStyle(.secondary)
                Text(focus.name).font(.title2.weight(.bold))
                    .foregroundStyle(LinearGradient(colors: [focus.tierValue.color.mix(with: .white, by: 0.6), focus.tierValue.color],
                                                    startPoint: .top, endPoint: .bottom))
            }
            .padding(.bottom, 12)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct HeroCoin: View {
    let tier: Tier
    let state: ForgeToken.State
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false

    var body: some View {
        ForgeToken(tier: tier, state: state, size: 128)
            .rotation3DEffect(.degrees(landed ? 0 : 540), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .scaleEffect(landed ? 1 : 0.6)
            .onAppear {
                if reduceMotion { landed = true; return }
                withAnimation(.spring(duration: 1.1, bounce: 0.25).delay(0.1)) { landed = true }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: landed) { _, on in on }
    }
}
