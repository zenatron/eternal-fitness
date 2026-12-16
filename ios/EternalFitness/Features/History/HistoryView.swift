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
                    if monthIncomplete && !sessions.isEmpty {
                        HStack { Spacer(); ProgressView(); Spacer() }
                            .listRowBackground(Color.clear)
                    }
                } header: {
                    listHeader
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
                            Button("Log a past workout") { logging = true }.buttonStyle(.bordered)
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

    private var listHeader: some View {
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
        .font(.headline)
        .foregroundStyle(Color(.label))
        .textCase(nil)
    }

    @ViewBuilder
    private var emptyRow: some View {
        if let day {
            VStack(alignment: .leading, spacing: 10) {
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
            .padding(.vertical, 6)
            .listRowBackground(Theme.card)
        } else {
            Text(isCurrentMonth ? "No workouts yet this month." : "No workouts this month.")
                .foregroundStyle(.secondary)
                .padding(.vertical, 6)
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
            self.error = error
            reachedEnd = true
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

    private struct DayLoad { var count = 0; var volume = 0.0 }

    private var byDay: [Date: DayLoad] {
        var out: [Date: DayLoad] = [:]
        for s in sessions {
            guard let at = s.completedAt else { continue }
            let d = calendar.startOfDay(for: at)
            out[d, default: DayLoad()].count += 1
            out[d, default: DayLoad()].volume += s.totalVolume
        }
        return out
    }

    /// Leading blanks then every day of the month.
    private var cells: [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let weekday = calendar.component(.weekday, from: month)
        let blanks = (weekday - calendar.firstWeekday + 7) % 7
        let days = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
        return Array(repeating: nil, count: blanks) + days
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    var body: some View {
        let load = byDay
        let heaviest = load.values.map(\.volume).max() ?? 0
        let volume = sessions.reduce(0) { $0 + $1.totalVolume }

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(month.formatted(.dateTime.month(.wide).year()))
                        .font(.title2.weight(.bold))
                        .contentTransition(.numericText())
                    Text(sessions.isEmpty ? "No workouts" : Format.count(sessions.count, "workout")
                         + " · " + Format.count(load.count, "day")
                         + (volume > 0 ? " · " + Format.volume(volume, metric: metric) : ""))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    pager("chevron.left", label: "Previous month", enabled: canGoBack) { page(-1) }
                    pager("chevron.right", label: "Next month", enabled: canGoForward) { page(1) }
                }
            }

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                        Text(s)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                    ForEach(Array(cells.enumerated()), id: \.offset) { _, date in
                        if let date {
                            let l = load[date]
                            DayTile(date: date, count: l?.count ?? 0,
                                    heat: l.map { heaviest > 0 && $0.volume > 0 ? 0.3 + 0.7 * $0.volume / heaviest : 0.45 },
                                    volume: l?.volume ?? 0, metric: metric,
                                    selected: selected.map { calendar.isDate($0, inSameDayAs: date) } ?? false) {
                                withAnimation(.snappy) {
                                    selected = (selected.map { calendar.isDate($0, inSameDayAs: date) } ?? false) ? nil : date
                                }
                            }
                        } else {
                            Color.clear.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
                        }
                    }
                }
            }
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

private struct DayTile: View {
    let date: Date
    let count: Int
    /// nil when nothing was logged.
    let heat: Double?
    let volume: Double
    let metric: Bool
    let selected: Bool
    let tap: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    private var isToday: Bool { Calendar.current.isDateInToday(date) }
    private var isFuture: Bool { date > .now && !isToday }

    var body: some View {
        Button(action: tap) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(heat.map { Heat.color($0) } ?? Color.clear)
                if isToday && heat == nil {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(.tint, lineWidth: 1.5)
                }
                if selected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color(.label), lineWidth: 2.5)
                        .padding(-3)
                }
                VStack(spacing: 2) {
                    Text(date.formatted(.dateTime.day()))
                        .font(.callout.weight(heat == nil ? .regular : .semibold))
                        .monospacedDigit()
                        .foregroundStyle(numberStyle)
                    if count > 1 {
                        // Two sessions on one day: a pair of pips under the date.
                        HStack(spacing: 3) {
                            ForEach(0..<min(count, 3), id: \.self) { _ in Circle().frame(width: 4, height: 4) }
                        }
                        .foregroundStyle(numberStyle)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Dark figures on the yellow end of the ramp, white on the red end.
    private var numberStyle: AnyShapeStyle {
        if let heat {
            return heat >= 0.68 ? AnyShapeStyle(Color.black.opacity(0.85)) : AnyShapeStyle(Color.white)
        }
        if isFuture { return AnyShapeStyle(.tertiary) }
        return isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)
    }

    private var accessibility: String {
        let d = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        guard count > 0 else { return isToday ? "\(d), today, nothing logged" : "\(d), nothing logged" }
        return "\(d), " + Format.count(count, "workout") + (volume > 0 ? ", " + Format.volume(volume, metric: metric) : "")
    }
}

// MARK: - Row

struct SessionRow: View {
    let session: SessionSummary
    let metric: Bool

    var body: some View {
        HStack(spacing: 14) {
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
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
