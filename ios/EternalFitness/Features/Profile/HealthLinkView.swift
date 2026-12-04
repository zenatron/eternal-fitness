import SwiftUI

/// Finds Watch workouts that recorded the same training as past sessions and
/// links them, so old sessions get their calories and heart rate and Health
/// stops holding two workouts for one.
struct HealthLinkView: View {
    @Environment(AppModel.self) private var model
    @State private var health = HealthSync.shared

    private struct Match: Identifiable {
        let session: SessionSummary
        let workout: ExternalWorkout
        var id: String { session.id }
    }

    private enum Phase { case scanning(String), ready, linking, done(HealthLinker.Outcome), failed(String) }

    @State private var phase: Phase = .scanning("Reading your sessions…")
    @State private var matches: [Match] = []
    @State private var excluded = Set<String>()
    @State private var alreadyLinked = 0

    private var chosen: [Match] { matches.filter { !excluded.contains($0.id) } }

    var body: some View {
        List {
            switch phase {
            case .scanning(let note):
                Section { HStack(spacing: 12) { ProgressView(); Text(note).foregroundStyle(.secondary) } }
            case .failed(let message):
                Section { Text(message).foregroundStyle(.secondary) }
            case .done(let outcome):
                Section {
                    Label("Linked \(Format.count(outcome.linked, "workout"))", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.success)
                } footer: {
                    Text(doneNote(outcome))
                }
            case .ready, .linking:
                summary
                if !matches.isEmpty { list }
            }
        }
        .navigationTitle("Link Watch workouts")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if case .ready = phase, !chosen.isEmpty { linkButton }
            if case .linking = phase { linkButton.disabled(true) }
        }
        .task { await scan() }
    }

    private var summary: some View {
        Section {
            if matches.isEmpty {
                Text("Nothing to link. Every session that overlaps a workout in Health is already linked.")
                    .foregroundStyle(.secondary)
            } else {
                Text("\(Format.count(matches.count, "session")) overlap a workout in Health.")
                    .font(.headline)
            }
        } footer: {
            Text((alreadyLinked > 0 ? "\(Format.count(alreadyLinked, "session")) already linked. " : "")
                 + "A match is a Health workout that covers most of a session, or most of which a session covers. Untick any that aren't the same training.")
        }
    }

    private var list: some View {
        Section {
            ForEach(matches) { m in
                Button {
                    if excluded.contains(m.id) { excluded.remove(m.id) } else { excluded.insert(m.id) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: excluded.contains(m.id) ? "circle" : "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(excluded.contains(m.id) ? AnyShapeStyle(.tertiary) : AnyShapeStyle(model.accent.color))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(m.session.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                            Text("\(Format.relative(m.session.completedAt)) · \(m.workout.title), \(m.workout.source)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 3) {
                            if let kcal = m.workout.activeCalories {
                                Text("\(Int(kcal.rounded())) kcal").font(.subheadline.weight(.semibold)).monospacedDigit()
                            }
                            if let hr = m.workout.avgHeartRate {
                                Text("\(Int(hr.rounded())) bpm avg").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(excluded.contains(m.id) ? [] : .isSelected)
            }
        }
    }

    private var linkButton: some View {
        Button {
            Task { await link() }
        } label: {
            Group {
                if case .linking = phase { ProgressView() } else { Text("Link \(Format.count(chosen.count, "workout"))") }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .padding()
    }

    private func doneNote(_ o: HealthLinker.Outcome) -> String {
        var parts: [String] = ["Those sessions now show the Watch's calories and heart rate."]
        if o.duplicatesRemoved > 0 {
            parts.append("Removed \(Format.count(o.duplicatesRemoved, "duplicate workout")) Eternal had saved to Health for the same training.")
        }
        if o.conflicts > 0 {
            parts.append("\(Format.count(o.conflicts, "workout")) were already linked to another session and were left alone.")
        }
        return parts.joined(separator: " ")
    }

    private func scan() async {
        // Every session, newest first, a page at a time.
        var sessions: [SessionSummary] = []
        var cursor: String?
        do {
            repeat {
                var query = ["limit": "200"]
                if let cursor { query["before"] = cursor }
                let page: SessionPage = try await model.api.get("api/session-json", query: query)
                sessions += page.sessions
                cursor = page.nextCursor
                phase = .scanning("Reading your sessions… \(sessions.count)")
            } while cursor != nil && sessions.count < 5000
        } catch {
            phase = .failed("Couldn't load your sessions. \(error.localizedDescription)")
            return
        }
        for s in sessions { if let w = s.healthWorkoutId { health.markLinked(sessionId: s.id, workoutId: w) } }
        alreadyLinked = sessions.filter { $0.healthWorkoutId != nil }.count
        let open = sessions.filter { $0.healthWorkoutId == nil && $0.completedAt != nil }
        guard let earliest = open.compactMap(\.completedAt).min() else { phase = .ready; return }

        phase = .scanning("Reading workouts from Health…")
        let workouts = await health.externalWorkouts(from: earliest.addingTimeInterval(-86400), to: .now)
            .filter { !health.isLinked(workout: $0.id) }
        let windows = open.map { SessionWindow(id: $0.id, completedAt: $0.completedAt!, duration: $0.duration) }
        let byId = Dictionary(open.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        matches = HealthMatcher.match(windows, workouts).compactMap { pair in
            byId[pair.session.id].map { Match(session: $0, workout: pair.workout) }
        }
        phase = .ready
    }

    private func link() async {
        phase = .linking
        do {
            let outcome = try await HealthLinker(api: model.api).link(chosen.map { ($0.session.id, $0.workout) })
            model.historyRevision += 1
            Haptics.exerciseDone()
            phase = .done(outcome)
        } catch {
            phase = .failed("Linking stopped: \(error.localizedDescription) Anything linked before it stopped stays linked; open this again to finish.")
        }
    }
}
