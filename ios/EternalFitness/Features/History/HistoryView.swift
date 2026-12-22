import SwiftUI

/// History is a month at a time: a calendar on top where each trained day is
/// a tile lit on the heat ramp by how much was moved, the month's workouts
/// under it. Tap a day to see just that day, or log one you forgot.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var sessions: [SessionSummary] = []
    @State private var cursor: String?
    @State private var loading = false
    @State private var error: Error?
    @State private var reachedEnd = false
    @State private var logging = false
    @State private var loggingDay: Date?
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var day: Date?
    @Namespace private var zoom

    private var calendar: Calendar { .current }

    private var monthSessions: [SessionSummary] {
        sessions.filter { s in s.completedAt.map { calendar.isDate($0, equalTo: month, toGranularity: .month) } ?? false }
    }

    private var shown: [SessionSummary] {
        guard let day else { return monthSessions }
        return monthSessions.filter { s in s.completedAt.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
    }

    /// The loaded pages don't reach back to the start of this month yet.
    private var monthIncomplete: Bool {
        guard !reachedEnd else { return false }
        guard let oldest = sessions.last?.completedAt else { return true }
        return oldest >= month
    }

    private var isCurrentMonth: Bool { calendar.isDate(month, equalTo: .now, toGranularity: .month) }

    /// Nothing older to page back to.
    private var isFirstMonth: Bool {
        guard reachedEnd, let first = sessions.compactMap(\.completedAt).min() else { return reachedEnd && sessions.isEmpty }
        return !(first < month)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    MonthCalendar(month: month, sessions: monthSessions, selected: $day, metric: model.useMetric,
                                  canGoBack: !isFirstMonth, canGoForward: !isCurrentMonth, page: page)
                        .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                        .listRowBackground(Theme.card)
                }

                Section {
                    if shown.isEmpty && !monthIncomplete {
                        emptyRow
                    }
                    ForEach(shown) { s in
                        NavigationLink(value: s) {
                            SessionRow(session: s, metric: model.useMetric)
                        }
                        .matchedTransitionSource(id: s.id, in: zoom)
                        .listRowBackground(Theme.card)
                    }
                    if monthIncomplete, !sessions.isEmpty, let error, !loading {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text("Couldn't load the rest of this month. \(error.localizedDescription)").foregroundStyle(.secondary)
                            Button("Try again") { Task { await retry() } }.font(.body.weight(.semibold))
                        }
                        .padding(.vertical, Space.xs)
                        .listRowBackground(Theme.card)
                    } else if monthIncomplete && !sessions.isEmpty {
                        HStack { Spacer(); ProgressView(); Spacer() }
                            .listRowBackground(Color.clear)
                    }
                } header: {
                    sessionsHeader
                }
            }
            .overlay {
                if sessions.isEmpty {
                    if let error { LoadFailed(error: error) { await reload() } }
                    else if reachedEnd {
                        ContentUnavailableView {
                            Label("No workouts yet", systemImage: "calendar")
                        } description: {
                            Text("Finished workouts show up here. Forgot to track one? Log it after the fact.")
                        } actions: {
                            Button("Log a past workout") { logging = true }.secondaryAction()
                        }
                    } else { ProgressView() }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("History")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { loggingDay = nil; logging = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Log a past workout")
                }
            }
            .navigationDestination(for: SessionSummary.self) {
                SessionDetailView(sessionId: $0.id).navigationTransition(.zoom(sourceID: $0.id, in: zoom))
            }
            .refreshable { await reload() }
            .task(id: model.historyRevision) { await reload() }
            // Paging back past what's loaded pulls older pages until the month is whole.
            .task(id: month) { await fill() }
            .sheet(isPresented: $logging) { LogWorkoutView(day: loggingDay) }
            .sensoryFeedback(.selection, trigger: day)
        }
    }

    // MARK: Pieces

    private var sessionsHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            if let day {
                Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                Spacer()
                Button("Whole month") { withAnimation(.snappy) { self.day = nil } }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
            } else {
                Text(isCurrentMonth ? "This month" : month.formatted(.dateTime.month(.wide)))
            }
        }
        .listHeader()
    }

    @ViewBuilder
    private var emptyRow: some View {
        if let day {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(calendar.isDateInToday(day) ? "Nothing logged yet today." : "Nothing logged on this day.")
                    .foregroundStyle(.secondary)
                if day <= .now {
                    Button {
                        loggingDay = day
                        logging = true
                    } label: {
                        Label("Log a workout for this day", systemImage: "plus.circle.fill")
                    }
                    .font(.body.weight(.semibold))
                }
            }
            .padding(.vertical, Space.s)
            .listRowBackground(Theme.card)
        } else {
            Text(isCurrentMonth ? "No workouts yet this month." : "No workouts this month.")
                .foregroundStyle(.secondary)
                .padding(.vertical, Space.s)
                .listRowBackground(Theme.card)
        }
    }

    private func page(_ by: Int) {
        guard let next = calendar.date(byAdding: .month, value: by, to: month) else { return }
        withAnimation(.snappy) {
            month = next
            day = nil
        }
    }

    // MARK: Loading

    private func reload() async {
        cursor = nil
        reachedEnd = false
        if sessions.isEmpty, let cached: SessionPage = model.api.cached("api/session-json", query: ["limit": "30"]) { sessions = cached.sessions }
        await fetch(replacing: true)
        await fill()
    }

    /// Carries on from the page that failed; from the top if that was the first.
    private func retry() async {
        guard cursor != nil else { return await reload() }
        error = nil
        await fill()
    }

    private func fill() async {
        var pages = 0
        while monthIncomplete && cursor != nil && pages < 12 && error == nil {
            await fetch(replacing: false)
            pages += 1
        }
    }

    private func fetch(replacing: Bool) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        var query = ["limit": "30"]
        if !replacing, let cursor { query["before"] = cursor }
        do {
            let page: SessionPage = try await model.api.get("api/session-json", query: query)
            sessions = replacing ? page.sessions : sessions + page.sessions
            cursor = page.nextCursor
            reachedEnd = page.nextCursor == nil
            error = nil
        } catch {
            // Not the end of the history, just as far as it got.
            self.error = error
        }
    }
}

// MARK: - Calendar

/// One month of days. A day you trained is a tile lit on the forge ramp: the
/// month's biggest day glows yellow-hot, a light one a dull red.
private struct MonthCalendar: View {
    let month: Date
    let sessions: [SessionSummary]
    @Binding var selected: Date?
    let metric: Bool
    let canGoBack: Bool
    let canGoForward: Bool
    let page: (Int) -> Void

    private var calendar: Calendar { .current }

    private var days: [HeatDay] {
        var logged: [Date: HeatDay] = [:]
        for s in sessions {
            guard let at = s.completedAt else { continue }
            let d = calendar.startOfDay(for: at)
            logged[d, default: HeatDay(date: d)].count += 1
            logged[d, default: HeatDay(date: d)].volume += s.totalVolume
        }
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }.map { logged[$0] ?? HeatDay(date: $0) }
    }

    var body: some View {
        let days = days
        let volume = sessions.reduce(0) { $0 + $1.totalVolume }

        VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(month.formatted(.dateTime.month(.wide).year()))
                        .font(.title2.weight(.bold))
                        .contentTransition(.numericText())
                    Text(sessions.isEmpty ? "No workouts" : Format.count(sessions.count, "workout")
                         + " · " + Format.count(days.filter { $0.count > 0 }.count, "day")
                         + (volume > 0 ? " · " + Format.volume(volume, metric: metric) : ""))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                HStack(spacing: Space.xs) {
                    pager("chevron.left", label: "Previous month", enabled: canGoBack) { page(-1) }
                    pager("chevron.right", label: "Next month", enabled: canGoForward) { page(1) }
                }
            }

            HeatCalendar(days: days, metric: metric, selected: $selected)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { g in
                    guard abs(g.translation.width) > 60, abs(g.translation.width) > abs(g.translation.height) * 1.5 else { return }
                    if g.translation.width < 0, canGoForward { page(1) }
                    if g.translation.width > 0, canGoBack { page(-1) }
                }
            )
        }
    }

    private func pager(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

// MARK: - Row

struct SessionRow: View {
    let session: SessionSummary
    let metric: Bool

    var body: some View {
        HStack(spacing: Space.l) {
            VStack(spacing: 0) {
                Text(session.completedAt?.formatted(.dateTime.day()) ?? "–").font(.figure(.title2)).monospacedDigit()
                Text(session.completedAt?.formatted(.dateTime.weekday(.abbreviated)) ?? "")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            }
            .frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(session.title).font(.body.weight(.semibold))
                    Spacer(minLength: 8)
                    if let at = session.completedAt {
                        Text(at.formatted(date: .omitted, time: .shortened))
                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Text([session.duration.map { Format.duration(seconds: $0) }, Format.count(session.totalSets, "set"),
                      session.totalVolume > 0 ? Format.volume(session.totalVolume, metric: metric) : nil,
                      session.healthMetrics?.distance.flatMap { $0 > 0 ? CardioFormat.distance($0, metric: metric, swim: session.healthMetrics?.activity == "swimming") : nil },
                      session.activeCalories.map { "\(Int($0.rounded())) kcal" }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
    }
}
