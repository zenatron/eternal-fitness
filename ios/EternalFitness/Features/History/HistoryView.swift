import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var sessions: [SessionSummary] = []
    @State private var cursor: String?
    @State private var loading = false
    @State private var error: Error?
    @State private var reachedEnd = false
    @State private var logging = false
    @Namespace private var zoom

    private var months: [(key: String, items: [SessionSummary])] {
        let groups = Dictionary(grouping: sessions) { s in
            s.completedAt.map { $0.formatted(.dateTime.year().month(.wide)) } ?? "Undated"
        }
        return groups.map { ($0.key, $0.value) }
            .sorted { ($0.items.first?.completedAt ?? .distantPast) > ($1.items.first?.completedAt ?? .distantPast) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(months, id: \.key) { month in
                    let heaviest = month.items.map(\.totalVolume).max() ?? 0
                    Section {
                        ForEach(Array(month.items.enumerated()), id: \.element.id) { i, s in
                            NavigationLink(value: s) {
                                SessionRow(session: s, metric: model.useMetric,
                                           relative: heaviest > 0 ? s.totalVolume / heaviest : 0,
                                           repeatsDay: i > 0 && sameDay(month.items[i - 1], s))
                            }
                            .matchedTransitionSource(id: s.id, in: zoom)
                            .listRowBackground(Theme.card)
                        }
                    } header: {
                        MonthHeader(title: month.key, items: month.items, metric: model.useMetric)
                    }
                }
                if !reachedEnd && !sessions.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                        .task { await loadMore() }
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
                    Button { logging = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Log a past workout")
                }
            }
            .navigationDestination(for: SessionSummary.self) {
                SessionDetailView(sessionId: $0.id).navigationTransition(.zoom(sourceID: $0.id, in: zoom))
            }
            .refreshable { await reload() }
            .task(id: model.historyRevision) { await reload() }
            .sheet(isPresented: $logging) { LogWorkoutView() }
        }
    }

    private func reload() async {
        cursor = nil
        reachedEnd = false
        if sessions.isEmpty, let cached: SessionPage = model.api.cached("api/session-json", query: ["limit": "30"]) { sessions = cached.sessions }
        await fetch(replacing: true)
    }

    private func loadMore() async {
        guard !loading, !reachedEnd, cursor != nil else { return }
        await fetch(replacing: false)
    }

    private func fetch(replacing: Bool) async {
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

    private func sameDay(_ a: SessionSummary, _ b: SessionSummary) -> Bool {
        guard let x = a.completedAt, let y = b.completedAt else { return false }
        return Calendar.current.isDate(x, inSameDayAs: y)
    }
}

/// The month as a number you can feel: how many sessions and how much you moved.
private struct MonthHeader: View {
    let title: String
    let items: [SessionSummary]
    let metric: Bool

    var body: some View {
        let volume = items.reduce(0) { $0 + $1.totalVolume }
        let name = Text(title).font(.title3.weight(.bold)).foregroundStyle(Color(.label))
        // The label colour itself: inside a list header `.secondary` washes out to near-invisible.
        let detail = Text(Format.count(items.count, "workout") + (volume > 0 ? " · " + Format.volume(volume, metric: metric) : ""))
            .font(.subheadline).foregroundStyle(Color(.secondaryLabel)).monospacedDigit()
        // Always stacked: side by side only some months fit, and a header that
        // changes shape from one month to the next reads as a mistake.
        VStack(alignment: .leading, spacing: 2) { name; detail }
        .textCase(nil)
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }
}

struct SessionRow: View {
    let session: SessionSummary
    let metric: Bool
    /// This session's volume against the month's heaviest, 0…1.
    var relative: Double = 0
    /// A second workout on the same day: the date still shows, quieter, so every row can be read alone.
    var repeatsDay = false

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(session.completedAt?.formatted(.dateTime.day()) ?? "–").font(.figure(.title2)).monospacedDigit()
                Text(session.completedAt?.formatted(.dateTime.weekday(.abbreviated)) ?? "").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            }
            .frame(width: 40)
            .foregroundStyle(repeatsDay ? .secondary : .primary)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title).font(.body.weight(.semibold))
                Text([session.duration.map { Format.duration(seconds: $0) }, Format.count(session.totalSets, "set"),
                      session.totalVolume > 0 ? Format.volume(session.totalVolume, metric: metric) : nil,
                      session.healthMetrics?.distance.flatMap { $0 > 0 ? CardioFormat.distance($0, metric: metric, swim: session.healthMetrics?.activity == "swimming") : nil },
                      session.activeCalories.map { "\(Int($0.rounded())) kcal" }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                if relative > 0 {
                    GeometryReader { geo in
                        Capsule().fill(.tint.opacity(0.18))
                            .overlay(alignment: .leading) {
                                Capsule().fill(.tint).frame(width: max(6, geo.size.width * min(relative, 1)))
                            }
                    }
                    .frame(height: 4)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
