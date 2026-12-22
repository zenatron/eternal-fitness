import SwiftUI

struct TodayView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppModel.self) private var model
    let openWorkout: () -> Void

    @State private var dashboard: Dashboard?
    @State private var error: Error?
    @State private var selectedRegion: BodyRegion?
    @State private var showProfile = false
    @State private var starting: String?
    @State private var startError: String?
    @State private var health = HealthSync.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.l) {
                    // What to train comes first; the rest explains it.
                    if model.workout.active == nil {
                        if let due { dueCard(due.session, due.template) } else { suggestionCard }
                    }
                    heatCard.cardScroll()
                    if let dashboard {
                        streakCard(dashboard).cardScroll()
                        levelCard(dashboard).cardScroll()
                        if let upcoming = dashboard.upcomingWorkouts, !upcoming.isEmpty { scheduledCard(upcoming).cardScroll() }
                        recentCard(dashboard).cardScroll()
                        if !health.externalWorkouts.isEmpty { healthCard.cardScroll() }
                    } else if let error {
                        LoadFailed(error: error, retry: load)
                    } else {
                        ProgressView().padding(Space.xxl)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, Space.xl)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showProfile = true } label: {
                        if let picture = model.profile?.avatarUrl ?? model.profile?.image {
                            Avatar(url: picture, name: model.profile?.name ?? "", size: 30)
                        } else {
                            Image(systemName: "person.crop.circle")
                        }
                    }
                    .accessibilityLabel("Profile and settings")
                }
            }
            .refreshable { await load(); await model.loadRecovery(); await model.loadTemplates(); await health.refresh() }
            .task(id: model.historyRevision) {
                await load()
                // A Watch workout stopped since the last look links now; reload
                // so its calories show without waiting for the next visit.
                if await HealthLinker(api: model.api).reconcileRecent(allowImport: model.workout.active == nil) > 0 { await load() }
                await health.refresh()
            }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .navigationDestination(for: SessionSummary.self) { SessionDetailView(sessionId: $0.id) }
            .navigationDestination(for: String.self) { SessionDetailView(sessionId: $0) }
            .navigationDestination(for: WorkoutTemplate.self) { TemplateDetailView(templateId: $0.id, openWorkout: openWorkout) }
            .alert("Couldn't start", isPresented: Binding(get: { startError != nil }, set: { if !$0 { startError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(startError ?? "") }
        }
    }

    private func load() async {
        if dashboard == nil { dashboard = model.api.cached("api/dashboard") }
        do {
            let fresh: Dashboard = try await model.api.get("api/dashboard")
            dashboard = fresh
            error = nil
            model.publishWidgetSnapshot(fresh)
        } catch {
            if dashboard == nil { self.error = error }
        }
    }

    // MARK: Heat

    private var heatCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(heatHeadline)
                        .font(.title3.weight(.semibold))
                    Text(heatDetail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                BodyHeatMap(recovery: model.recovery, selected: selectedRegion) { region in
                    withAnimation(.snappy) { selectedRegion = selectedRegion == region ? nil : region }
                }
                .frame(maxHeight: 300)
                if let region = selectedRegion, let r = model.recovery[region] {
                    regionDetail(r)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    HeatLegend()
                }
            }
        }
    }

    private var hotRegions: [RegionRecovery] {
        model.recovery.values.filter { $0.freshness < 0.45 }.sorted { $0.freshness < $1.freshness }
    }

    private var warmRegions: [RegionRecovery] {
        model.recovery.values.filter { $0.freshness < 0.9 && $0.hoursSinceTrained != nil }.sorted { $0.freshness < $1.freshness }
    }

    private var heatHeadline: String {
        if model.recovery.isEmpty { return "Recovery" }
        let hot = hotRegions
        if hot.isEmpty {
            // Still glowing on the map, just not enough to steer around: say so, don't claim it's cold.
            let warm = warmRegions
            if !warm.isEmpty { return "\(listJoin(warm.prefix(2).map(\.region.label))) still warm" }
            return "Everything's cooled off"
        }
        return "\(listJoin(hot.prefix(2).map(\.region.label))) still hot"
    }

    private var heatDetail: String {
        if model.recovery.isEmpty { return "Log a workout and the muscles it worked will show here as they recover." }
        if hotRegions.isEmpty {
            return warmRegions.isEmpty
                ? "Nothing trained recently is still recovering. Any session is fair game."
                : "Nearly recovered. Any session is fair game, including those muscles."
        }
        let cold = model.recovery.values.filter { $0.freshness >= 0.9 && $0.hoursSinceTrained != nil }
            .sorted { $0.freshness > $1.freshness }.prefix(2).map(\.region.label)
        return cold.isEmpty ? "Give them another day, or train around them." : "\(listJoin(cold)) are ready to go."
    }

    private func regionDetail(_ r: RegionRecovery) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.region.label).font(.headline)
                Text(r.hoursSinceTrained.map { "Trained \(Self.hoursText($0)) ago" } ?? "Not trained in the last two weeks")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Int((r.freshness * 100).rounded()))%")
                    .font(.figure(.title2)).monospacedDigit()
                Text(r.status.label).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func hoursText(_ h: Double) -> String {
        h < 1 ? "under an hour" : h < 48 ? "\(Int(h.rounded())) h" : "\(Int((h / 24).rounded())) days"
    }

    /// "Chest and triceps": sentence case, so only the first muscle keeps its capital.
    private func listJoin(_ items: [String]) -> String {
        items.enumerated().map { $0.offset == 0 ? $0.element : $0.element.lowercased() }.formatted(.list(type: .and))
    }

    // MARK: Suggestion

    @ViewBuilder
    private var suggestionCard: some View {
        if let best = model.suggestions.first {
            Card {
                VStack(alignment: .leading, spacing: Space.m) {
                    SectionLabel("Best fit today")
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(best.template.name).font(.title3.weight(.semibold))
                            Text("\(Format.count(best.template.exerciseCount, "exercise")) · \(Format.count(best.template.setCount, "set")) · about \(Int(best.template.estimatedDuration)) min")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(Int((best.score * 100).rounded()))%")
                                .font(.figure(.title2)).monospacedDigit()
                            Text("ready").font(.caption).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(Int((best.score * 100).rounded())) percent recovered")
                    }
                    if !best.tired.isEmpty {
                        Label("\(listJoin(best.tired.map(\.label))) still recovering", systemImage: "thermometer.high")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await start(best.template) }
                    } label: {
                        Text(starting == best.template.id ? "Starting…" : "Start \(best.template.name)")
                            .frame(maxWidth: .infinity)
                    }
                    .primaryAction()
                    .disabled(starting != nil)
                    somethingElse(all: false)
                }
            }
        } else {
            // No workouts saved yet: don't make building one the price of training today.
            Card {
                VStack(alignment: .leading, spacing: Space.m) {
                    SectionLabel("Nothing planned")
                    Text("Just start lifting").font(.title3.weight(.semibold))
                    Text("Add exercises as you go. Keep it as a workout afterwards if it was a good one.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button {
                        Task { await startEmpty() }
                    } label: {
                        Text(starting == WorkoutController.adhocTemplateId ? "Starting…" : "Start empty workout")
                            .frame(maxWidth: .infinity)
                    }
                    .primaryAction()
                    .disabled(starting != nil)
                }
            }
        }
    }

    /// `all` lists the best fit too, when something else is leading.
    private func somethingElse(all: Bool) -> some View {
        // The runners-up and an empty start, one tap away but out of the way:
        // a row of percentages to compare read like a spreadsheet.
        Menu {
            ForEach(model.suggestions.dropFirst(all ? 0 : 1).prefix(4), id: \.template.id) { s in
                Button {
                    Task { await start(s.template) }
                } label: {
                    Text(s.template.name)
                    Text("\(Int((s.score * 100).rounded()))% ready")
                }
            }
            if model.suggestions.count > (all ? 0 : 1) { Divider() }
            Button { Task { await startEmpty() } } label: {
                Label("Empty workout", systemImage: "plus")
            }
        } label: {
            Text("Something else").font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(starting != nil)
        .accessibilityHint("Start another workout or an empty one")
    }

    private func startEmpty() async {
        starting = WorkoutController.adhocTemplateId
        defer { starting = nil }
        do {
            try await model.workout.startEmpty()
            openWorkout()
        } catch {
            startError = error.localizedDescription
        }
    }

    private func start(_ template: WorkoutTemplate) async {
        starting = template.id
        defer { starting = nil }
        do {
            try await model.workout.start(template)
            openWorkout()
        } catch {
            startError = error.localizedDescription
        }
    }

    // MARK: Streak, level, lists

    private func streakCard(_ d: Dashboard) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(alignment: .firstTextBaseline) {
                    StreakFigure(streak: d.streak, heat: d.forgeHeat ?? (d.streak > 0 ? 0.5 : 0), coolsAt: d.forgeCoolsAt)
                    if let month = d.progress.workoutsThisMonth {
                        Figure(value: "\(month)", label: "this month")
                    } else {
                        Figure(value: "\(d.progress.workoutsCompleted)", label: "workouts")
                    }
                    Figure(value: "\(d.progress.personalRecords)", label: "records")
                }
                ActivityStrip(days: d.activityData, accent: model.accent.color)
            }
        }
    }

    private func levelCard(_ d: Dashboard) -> some View {
        let tier = MetalTier.of(d.level)
        return NavigationLink {
            RanksView(points: d.totalPoints)
        } label: {
            Card {
                HStack(spacing: Space.l) {
                    MetalBadge(level: d.level, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Level \(d.level)").font(.figure(.title2)).foregroundStyle(.primary)
                        Text(tier.name)
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: Space.s) {
                        EmberBar(value: Levels.progress(points: d.totalPoints), color: tier.accent)
                        Text("\(Levels.xp(forLevel: d.level + 1) - d.totalPoints) XP to level \(d.level + 1)")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .frame(maxWidth: 150)
                    RowChevron()
                }
                .accessibilityElement(children: .combine)
                .accessibilityHint("Shows every rank")
            }
        }
        .buttonStyle(.plain)
    }

    /// Today's scheduled workout, if there's one still to do.
    private var due: (session: PlannedWorkout, template: WorkoutTemplate)? {
        for s in dashboard?.upcomingWorkouts ?? [] {
            if let at = s.scheduledAt, Calendar.current.isDateInToday(at), let t = template(of: s) { return (s, t) }
        }
        return nil
    }

    private func template(of session: PlannedWorkout) -> WorkoutTemplate? {
        guard let id = session.workoutTemplateId ?? session.workoutTemplate?.id else { return nil }
        return model.templates.first { $0.id == id }
    }

    private func dueCard(_ session: PlannedWorkout, _ template: WorkoutTemplate) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Space.m) {
                SectionLabel(session.scheduledAt.map { "Planned for \($0.formatted(date: .omitted, time: .shortened)) today" } ?? "Planned for today")
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(template.name).font(.title3.weight(.semibold))
                    Text("\(Format.count(template.exerciseCount, "exercise")) · \(Format.count(template.setCount, "set")) · about \(Int(template.estimatedDuration)) min")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let notes = session.notes, !notes.isEmpty {
                        Text(notes).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Button(starting == template.id ? "Starting…" : "Start \(template.name)") { Task { await start(template) } }
                    .primaryAction()
                    .disabled(starting != nil)
                somethingElse(all: true)
            }
        }
    }

    private func scheduledCard(_ sessions: [PlannedWorkout]) -> some View {
        Card(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("Scheduled")
                    .padding([.horizontal, .top], Space.l)
                    .padding(.bottom, Space.s)
                ForEach(Array(sessions.enumerated()), id: \.element.id) { index, s in
                    if index > 0 { Divider().padding(.leading, Space.l) }
                    // Its workout, to look over or start early.
                    if let t = template(of: s) {
                        NavigationLink(value: t) { scheduledRow(s, opens: true) }.buttonStyle(.plain)
                    } else {
                        scheduledRow(s, opens: false)
                    }
                }
            }
            .padding(.bottom, Space.xs)
        }
    }

    private func scheduledRow(_ s: PlannedWorkout, opens: Bool) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                if let at = s.scheduledAt {
                    Text(at.formatted(.dateTime.weekday(.wide).month().day().hour().minute()))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if opens { RowChevron() }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// Workouts other apps logged, read from Health. Read-only and kept apart
    /// from Eternal's own: no chevron, no volume, the source named on each.
    private var healthCard: some View {
        Card(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Space.s) {
                    SectionLabel("Also in Apple Health")
                    Image(systemName: "heart.fill").font(.caption).foregroundStyle(.pink).accessibilityHidden(true)
                }
                .padding([.horizontal, .top], Space.l)
                .padding(.bottom, Space.s)
                ForEach(Array(health.externalWorkouts.prefix(5).enumerated()), id: \.element.id) { index, w in
                    if index > 0 { Divider().padding(.leading, 52) }
                    HStack(spacing: Space.m) {
                        Image(systemName: w.activity.symbol)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.title).font(.body).foregroundStyle(.secondary)
                            Text("\(Format.relative(w.end)) · \(w.source)").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text([Format.duration(seconds: w.duration),
                              w.distanceMeters.map { Format.distance(meters: $0, metric: model.useMetric) }]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .padding(.horizontal, Space.l)
                    .padding(.vertical, Space.m)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.bottom, Space.xs)
        }
    }

    private func recentCard(_ d: Dashboard) -> some View {
        Card(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("Recent workouts")
                    .padding([.horizontal, .top], Space.l)
                    .padding(.bottom, Space.s)
                if d.recentActivity.isEmpty {
                    Text("Nothing logged yet. Your first finished workout lands here.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .padding(Space.l)
                }
                ForEach(Array(d.recentActivity.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().padding(.leading, Space.l) }
                    NavigationLink(value: item.id) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                                // At accessibility sizes the volume joins the date line,
                                // so the name keeps the full width instead of wrapping word by word.
                                if typeSize.isAccessibilitySize {
                                    Text([Format.relative(item.completedAt), volumeText(item), caloriesText(item)].compactMap { $0 }.joined(separator: " · "))
                                        .font(.footnote).foregroundStyle(.secondary)
                                } else {
                                    Text(Format.relative(item.completedAt)).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if !typeSize.isAccessibilitySize {
                                VStack(alignment: .trailing, spacing: 2) {
                                    if let v = volumeText(item) {
                                        Text(v).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                    if let kcal = caloriesText(item) {
                                        Label(kcal, systemImage: "heart.fill")
                                            .labelStyle(CalorieLabel())
                                            .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                            RowChevron()
                        }
                        .padding(.horizontal, Space.l)
                        .padding(.vertical, Space.m)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, Space.xs)
        }
    }
}

/// The last 30 days as a row of marks; trained days are filled.
private extension TodayView {
    /// Formatted here like every other volume in the app ("4,050 lbs", "12.5k lbs"),
    /// falling back to the server's label for older servers.
    func volumeText(_ item: Dashboard.Activity) -> String? {
        if let v = item.volume, v > 0 { return Format.volume(v, metric: model.useMetric) }
        return item.volumeLabel
    }

    func caloriesText(_ item: Dashboard.Activity) -> String? {
        item.activeCalories.map { "\(Int($0.rounded())) kcal" }
    }
}

/// A small pink heart before the figure: the number came from Apple Health.
private struct CalorieLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small).foregroundStyle(.pink).accessibilityHidden(true)
            configuration.title
        }
    }
}

struct ActivityStrip: View {
    let days: [Dashboard.ActivityDay]
    let accent: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(days, id: \.date) { day in
                let today = day.date == days.last?.date
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(day.completed ? AnyShapeStyle(accent) : AnyShapeStyle(.quaternary))
                    .overlay {
                        // Today is outlined, so an empty last slot reads as "not yet", not "missed".
                        if today && !day.completed {
                            RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(accent, lineWidth: 1.5)
                        }
                    }
                    .frame(height: today ? 28 : 22)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Last \(days.count) days")
        .accessibilityValue("\(days.filter(\.completed).count) days trained")
    }
}

/// Days the forge has stayed lit, with a flame the colour of its heat: dull
/// red as it cools, yellow-white just after a session. Rest days don't put it
/// out; about four days without training does, and the line beneath says when.
private struct StreakFigure: View {
    let streak: Int
    let heat: Double
    let coolsAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lit: Bool { streak > 0 && coolsAt != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text("\(streak)")
                    .font(.figure(.title)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(streak)))
                Image(systemName: lit ? "flame.fill" : "flame")
                    .font(.title3)
                    .foregroundStyle(lit ? AnyShapeStyle(Heat.color(max(heat, 0.35))) : AnyShapeStyle(.tertiary))
                    .symbolEffect(.breathe, isActive: lit && !reduceMotion)
            }
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lit ? "Forge lit \(streak) days. \(caption)." : "Forge out")
    }

    /// "days lit" while the next session is days away; once the forge is
    /// within a day and a half of going out, when it will.
    private var caption: String {
        guard lit, let coolsAt else { return streak == 0 ? "forge out" : "days lit" }
        let hours = coolsAt.timeIntervalSinceNow / 3600
        if hours <= 0 { return "forge out" }
        if hours < 36 {
            return hours < 1 ? "cools within the hour" : "cools in \(Int(hours.rounded())) h"
        }
        return "days lit"
    }
}

/// Level progress as a bar of hot metal: the filled part glows in the accent and
/// fills from empty when the card first appears.
struct EmberBar: View {
    let value: Double
    let color: Color
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(color)
                    .frame(width: max(8, geo.size.width * min(max(shown, 0), 1)))
                    .shadow(color: color.opacity(0.55), radius: 6)
            }
        }
        .frame(height: 8)
        .onAppear {
            if reduceMotion { shown = value } else { withAnimation(.easeOut(duration: 0.9).delay(0.15)) { shown = value } }
        }
        .onChange(of: value) { _, v in withAnimation(.easeOut(duration: 0.6)) { shown = v } }
        .accessibilityElement()
        .accessibilityLabel("Level progress")
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

extension View {
    /// Cards settle in as they scroll onto screen: a small lift and fade, nothing that moves content around.
    func cardScroll() -> some View { modifier(CardScroll()) }
}

private struct CardScroll: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.scrollTransition(.interactive, axis: .vertical) { c, phase in
            c.opacity(phase.isIdentity || reduceMotion ? 1 : 0.55)
                .scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.96, anchor: phase.value < 0 ? .bottom : .top)
        }
    }
}
