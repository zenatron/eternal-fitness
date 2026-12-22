import SwiftUI

/// The crew, ranked on this week's XP. Each row carries a bar of that XP
/// against the leader's, so a close race looks close; your row is washed in
/// the accent colour, and the line on top says what it takes to move up.
/// All-time standing rides on each person's metal, so there is nothing to
/// switch between.
struct CrewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var board: Leaderboard?
    @State private var error: Error?
    /// Your row has scrolled up out of sight.
    @State private var pastMe = false
    /// The bars grow from nothing once, on first load.
    @State private var spread = false
    /// Debug builds' sample screen hands in its own crew instead of loading one.
    var sample: Leaderboard? = nil

    /// Servers from before the weekly fields rank on all-time XP instead.
    private var weekly: Bool { board?.leaderboard.contains { $0.recent != nil } ?? false }

    private var standings: [Standing] {
        Standing.rank(board?.leaderboard ?? [], weekly: weekly)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    if let board, !board.leaderboard.isEmpty {
                        content
                    } else if let error {
                        LoadFailed(error: error, retry: load)
                    } else if board != nil {
                        ContentUnavailableView("No one here yet", systemImage: "person.3",
                                               description: Text("Finish a workout and you'll appear here."))
                    } else {
                        ProgressView().padding(.top, 80)
                    }
                }
                #if DEBUG
                .defaultScrollAnchor(PreviewHarness.scrollAnchor)
                #endif
                // Once you've scrolled past your row it waits at the bottom; tap to go back to it.
                .safeAreaInset(edge: .bottom) {
                    if pastMe, let me = standings.first(where: { $0.entry.isCurrentUser && $0.rank != nil }) {
                        Button { withAnimation(.snappy) { proxy.scrollTo(me.id, anchor: .center) } } label: {
                            Row(standing: me, weekly: weekly, highlight: false)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Radius.card, style: .continuous))
                        .padding(.horizontal)
                        .padding(.bottom, Space.s)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityHint("Scrolls back to your place")
                    }
                }
            }
            .background(Theme.background)
            .navigationTitle("Crew")
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private var content: some View {
        let rows = standings
        let on = rows.filter { $0.rank != nil }
        let off = rows.filter { $0.rank == nil }
        let top = Double(max(on.first?.score ?? 0, 1))
        return VStack(alignment: .leading, spacing: 0) {
            Standing.headline(rows, weekly: weekly)
                .padding(.top, Space.xs)
                .padding(.bottom, Space.xl)

            if !on.isEmpty {
                Board {
                    ForEach(Array(on.enumerated()), id: \.element.id) { i, s in
                        let next = i + 1 < on.count ? on[i + 1] : nil
                        Row(standing: s, weekly: weekly,
                            share: spread ? Double(s.score) / top : 0,
                            // No hairline against your washed row.
                            divider: next != nil && !s.entry.isCurrentUser && !(next?.entry.isCurrentUser ?? false),
                            behind: i > 0 ? (Standing.firstName(on[i - 1].entry), on[i - 1].score - s.score) : nil,
                            cheer: { kind in Task { await cheer(s.entry, kind) } })
                            .id(s.id)
                            .onGeometryChange(for: Bool.self) { geo in
                                geo.frame(in: .scrollView).maxY < 60
                            } action: { past in
                                if s.entry.isCurrentUser { withAnimation(.snappy) { pastMe = past } }
                            }
                    }
                }
            }

            if !off.isEmpty {
                Text("Not yet this week")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, on.isEmpty ? 0 : 28)
                    .padding(.bottom, Space.s)
                    .padding(.leading, Space.l)
                Board {
                    ForEach(Array(off.enumerated()), id: \.element.id) { i, s in
                        let next = i + 1 < off.count ? off[i + 1] : nil
                        Row(standing: s, weekly: weekly,
                            divider: next != nil && !s.entry.isCurrentUser && !(next?.entry.isCurrentUser ?? false))
                    }
                }
            }

            Text(weekly ? "XP earned in the last seven days." : "XP from every finished workout.")
                .font(.footnote).foregroundStyle(.secondary)
                .padding(.top, Space.l)
                .padding(.leading, Space.l)
        }
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.xxl)
    }

    /// Shows at once; put back, with a word about it, if the server refuses.
    private func cheer(_ entry: Leaderboard.Entry, _ kind: Reaction.Kind?) async {
        guard let me = model.profile, let workout = entry.latest,
              let i = board?.leaderboard.firstIndex(where: { $0.id == entry.id }) else { return }
        let before = workout.reactions
        var after = before.filter { $0.userId != me.id }
        if let kind { after.append(Reaction(userId: me.id, name: me.name ?? "You", kind: kind)) }
        withAnimation(.snappy) { board?.leaderboard[i].latest?.reactions = after }
        Haptics.tick()
        guard sample == nil else { return }
        let path = "api/session/\(workout.sessionId)/reaction"
        do {
            if let kind { try await model.api.sendIgnoringResult("PUT", path, body: ["kind": kind.rawValue]) }
            else { try await model.api.sendIgnoringResult("DELETE", path) }
        } catch {
            if let i = board?.leaderboard.firstIndex(where: { $0.id == entry.id }), board?.leaderboard[i].latest?.sessionId == workout.sessionId {
                withAnimation(.snappy) { board?.leaderboard[i].latest?.reactions = before }
            }
            model.notices.problem("Your cheer for \(Standing.firstName(entry)) wasn't \(kind == nil ? "taken back" : "sent").", error)
        }
    }

    private func load() async {
        if let sample { board = sample } else { await fetch() }
        guard board != nil, !spread else { return }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.15).delay(0.1)) { spread = true }
    }

    private func fetch() async {
        board = model.api.cached("api/leaderboard") ?? board
        do { board = try await model.api.get("api/leaderboard"); error = nil }
        catch { if board == nil { self.error = error } }
    }
}

// MARK: - Standings

/// One person's place on the board.
private struct Standing: Identifiable {
    let entry: Leaderboard.Entry
    /// nil for someone who hasn't trained this week: they sit below the board.
    let rank: Int?
    let score: Int
    var id: String { entry.id }

    static func rank(_ entries: [Leaderboard.Entry], weekly: Bool) -> [Standing] {
        guard weekly else {
            return entries.sorted { $0.rank < $1.rank }.map { Standing(entry: $0, rank: $0.rank, score: $0.points) }
        }
        let sorted = entries.sorted { a, b in
            let (x, y) = (a.weekXp ?? 0, b.weekXp ?? 0)
            if x != y { return x > y }
            let (m, n) = (a.weekWorkouts ?? 0, b.weekWorkouts ?? 0)
            return m != n ? m > n : a.points > b.points
        }
        var out: [Standing] = []
        for e in sorted {
            let active = (e.weekWorkouts ?? 0) > 0 || (e.weekXp ?? 0) > 0
            // Equal XP shares a place.
            let rank: Int? = !active ? nil
                : out.last.flatMap { $0.score == (e.weekXp ?? 0) ? $0.rank : nil } ?? out.filter { $0.rank != nil }.count + 1
            out.append(Standing(entry: e, rank: rank, score: e.weekXp ?? 0))
        }
        return out
    }

    /// Where you stand, in one sentence and a line under it.
    static func headline(_ rows: [Standing], weekly: Bool) -> some View {
        let line = sentence(rows, weekly: weekly)
        return VStack(alignment: .leading, spacing: Space.s) {
            Text(line.title).font(.title.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            if let sub = line.detail {
                Text(sub).font(.body).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private static func sentence(_ rows: [Standing], weekly: Bool) -> (title: String, detail: String?) {
        guard let me = rows.first(where: { $0.entry.isCurrentUser }) else { return ("Finish a workout to join the crew.", nil) }
        let days = Set((me.entry.recent ?? []).map { Calendar.current.startOfDay(for: $0) }).count
        let trained: String? = weekly ? "You've trained \(days) of the last 7 days." : nil
        guard let myRank = me.rank else {
            let leader = rows.first { $0.rank == 1 }
            let title = leader.map { "\(firstName($0.entry)) leads this week." } ?? "Quiet week so far."
            return (title, "One workout puts you on the board.")
        }
        guard let ahead = rows.last(where: { ($0.rank ?? Int.max) < myRank }) else {
            if rows.count < 2 { return ("Just you so far.", trained) }
            return (weekly ? "You lead the crew this week." : "You lead the crew.", trained)
        }
        let gap = ahead.score - me.score
        let name = firstName(ahead.entry)
        if gap == 0 { return ("Level with \(name).", trained) }
        if let n = workouts(gap, pace: pace(rows)) {
            return ("\(n) \(n == 1 ? "workout" : "workouts") from passing \(name).", "\(gap.formatted()) XP between you, at your usual pace.")
        }
        return ("\(gap.formatted()) XP behind \(name).", trained)
    }

    /// Your own average XP per workout, once there are enough to average.
    static func pace(_ rows: [Standing]) -> Double? {
        guard let me = rows.first(where: { $0.entry.isCurrentUser })?.entry,
              me.totalWorkouts >= 3, me.points > 0 else { return nil }
        return Double(me.points) / Double(me.totalWorkouts)
    }

    /// Workouts it takes to gain `gap` XP and then one more, to pass rather than tie.
    static func workouts(_ gap: Int, pace: Double?) -> Int? {
        guard let pace, gap > 0 else { return nil }
        return Int(ceil(Double(gap + 1) / pace))
    }

    static func firstName(_ e: Leaderboard.Entry) -> String {
        e.name?.split(separator: " ").first.map(String.init) ?? "Someone"
    }
}

// MARK: - Board

/// A rounded group of rows on the card colour.
private struct Board<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.card)
            .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
    }
}

/// One person: place, face with their metal on it, name over a bar of their
/// XP against the leader's, and the XP itself.
private struct Row: View {
    let standing: Standing
    let weekly: Bool
    /// This person's XP as a share of the leader's; nil for people off the board.
    var share: Double? = nil
    /// Wash your own row in the accent colour.
    var highlight = true
    /// Draw a hairline under the row.
    var divider = false
    /// Who's directly above and by how much, for VoiceOver.
    var behind: (name: String, xp: Int)? = nil
    /// Cheers this person's latest workout, or takes the cheer back with nil.
    /// Without it the row only shows standings.
    var cheer: ((Reaction.Kind?) -> Void)? = nil

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var scaledFace: CGFloat = 40
    /// The face grows with text but stops early, leaving the width to names.
    private var face: CGFloat { min(scaledFace, 52) }
    @ScaledMetric(relativeTo: .title3) private var place: CGFloat = 24
    @ScaledMetric(relativeTo: .title3) private var scoreWidth: CGFloat = 78

    private var entry: Leaderboard.Entry { standing.entry }
    private var me: Bool { entry.isCurrentUser }
    private var ranked: Bool { standing.rank != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            standingRow
            if let cheer, let latest = entry.latest { cheers(latest, cheer).padding(.leading, place + Space.m) }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(me && highlight ? AnyShapeStyle(.tint.opacity(0.13)) : AnyShapeStyle(.clear))
        .overlay(alignment: .bottom) {
            if divider {
                Rectangle().fill(Theme.hairline).frame(height: 1 / 3)
                    .padding(.leading, 16 + place + 12 + face * 1.18 + 12)
            }
        }
    }

    @ViewBuilder
    private var standingRow: some View {
        // At the largest text sizes the XP moves under the name, so names aren't cut short.
        let stacked = typeSize.isAccessibilitySize
        HStack(spacing: Space.m) {
            Text(standing.rank.map { $0.formatted() } ?? "")
                .font(.figure(.title3, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(me ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: place)

            Face(entry: entry, size: face, washed: me && highlight)

            VStack(alignment: .leading, spacing: Space.s) {
                Text(me ? "You" : (entry.name ?? "Someone"))
                    .font(.headline)
                    .lineLimit(stacked ? 3 : 1)
                if let share { ShareBar(share: share, mine: me) }
                if stacked && ranked { score(alignment: .leading) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !stacked && ranked {
                score(alignment: .trailing).frame(minWidth: scoreWidth, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    /// When they last trained and who cheered it; for anyone but you, the
    /// button to cheer too.
    @ViewBuilder
    private func cheers(_ latest: Leaderboard.Latest, _ cheer: @escaping (Reaction.Kind?) -> Void) -> some View {
        let mine = latest.reactions.first { $0.userId == model.profile?.id }?.kind
        if !me || !latest.reactions.isEmpty {
            HStack(spacing: Space.s) {
                Group {
                    if latest.reactions.isEmpty {
                        Text("Trained \(Format.relative(latest.at).lowercased())")
                    } else if me {
                        Text("\(Reaction.names(latest.reactions)) cheered your last workout")
                    } else {
                        Text("Cheered by \(names(latest.reactions))")
                    }
                }
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !me {
                    Menu {
                        ForEach(Reaction.Kind.allCases) { kind in
                            Button { cheer(kind) } label: { Label(kind.label, systemImage: kind.symbol) }
                        }
                        if mine != nil {
                            Divider()
                            Button("Take back", systemImage: "arrow.uturn.backward", role: .destructive) { cheer(nil) }
                        }
                    } label: {
                        Label(mine?.label ?? "Cheer", systemImage: mine?.symbol ?? "hands.clap")
                            .font(.subheadline.weight(.semibold))
                            .contentTransition(.symbolEffect(.replace))
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel(mine.map { "You cheered: \($0.label)" } ?? "Cheer \(entry.name ?? "their") workout")
                }
            }
            .padding(.top, me ? Space.s : 0)
        }
    }

    /// You first, as "you".
    private func names(_ reactions: [Reaction]) -> String {
        let id = model.profile?.id
        guard let mine = reactions.first(where: { $0.userId == id }) else { return Reaction.names(reactions) }
        return Reaction.names([Reaction(userId: mine.userId, name: "you", kind: mine.kind)] + reactions.filter { $0.userId != id })
    }

    private func score(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(standing.score.formatted())
                    .font(.figure(.title3, weight: .bold))
                    .monospacedDigit()
                Text("XP").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var detail: String {
        Format.count(weekly ? entry.weekWorkouts ?? 0 : entry.totalWorkouts, "workout")
    }

    private var label: String {
        var parts = [me ? "You" : (entry.name ?? "Someone")]
        if let rank = standing.rank {
            parts.append("\(rank.formatted(.number)) of the crew")
            parts.append("\(standing.score.formatted()) XP" + (weekly ? " this week" : ""))
            if let behind, behind.xp > 0 { parts.append("\(behind.xp.formatted()) behind \(behind.name)") }
            parts.append(detail)
        } else {
            parts.append("no workouts this week")
        }
        parts.append("\(MetalTier.of(entry.level).name), level \(entry.level)")
        return parts.joined(separator: ", ")
    }
}

/// Initials with the person's metal tier pinned to the corner. The metal sits
/// on a round mount in the row's own colour, so every tier, whatever its
/// shape, cuts the same clean notch out of the face.
private struct Face: View {
    let entry: Leaderboard.Entry
    let size: CGFloat
    /// The row is washed in the accent colour; the mount matches it.
    var washed = false

    var body: some View {
        let mount = size * 0.56
        Avatar(url: entry.avatarUrl, name: entry.name ?? "", size: size, scale: 0.34)
            .overlay(alignment: .bottomTrailing) {
                ZStack {
                    Circle().fill(Theme.card)
                    if washed { Circle().fill(.tint.opacity(0.13)) }
                    MetalBadge(level: entry.level, size: mount * 0.78, numbered: false, animated: false)
                }
                .frame(width: mount, height: mount)
                .offset(x: mount * 0.32, y: mount * 0.36)
                .accessibilityHidden(true)
            }
            .padding(.trailing, mount * 0.32)
    }
}

/// XP against the leader's, as a thin bar under the name.
private struct ShareBar: View {
    let share: Double
    let mine: Bool

    var body: some View {
        Capsule()
            .fill(.secondary.opacity(0.16))
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(mine ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary.opacity(0.55)))
                        .frame(width: share > 0 ? max(5, geo.size.width * min(share, 1)) : 0)
                }
            }
            .frame(height: 5)
            .accessibilityHidden(true)
    }
}

struct Initials: View {
    let name: String
    var size: CGFloat = 36
    /// Letter height as a share of the circle.
    var scale: CGFloat = 0.4

    var body: some View {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        Text(letters.isEmpty ? "?" : letters.uppercased())
            .font(.system(size: size * scale, weight: .bold))
            .frame(width: size, height: size)
            .background(Theme.cardRaised, in: .circle)
            .accessibilityHidden(true)
    }
}
