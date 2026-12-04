import SwiftUI

struct CrewView: View {
    @Environment(AppModel.self) private var model
    @State private var board: Leaderboard?
    @State private var error: Error?

    var body: some View {
        NavigationStack {
            List {
                if let board {
                    let podium = board.leaderboard.count >= 3 ? Array(board.leaderboard.prefix(3)) : []
                    if !podium.isEmpty {
                        Section {
                            Podium(entries: podium)
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 0, trailing: 0))
                        }
                    }
                    if let me = board.leaderboard.first(where: \.isCurrentUser) {
                        Section {
                            HStack(alignment: .firstTextBaseline) {
                                Figure(value: "#\(me.rank)", label: "your rank")
                                Figure(value: "\(me.level)", label: "level · " + Levels.title(for: me.level))
                                Figure(value: Format.compact(Double(me.points)), label: "XP")
                            }
                            .listRowBackground(Color.clear)
                            if let ahead = board.leaderboard.first(where: { $0.rank == me.rank - 1 }) {
                                Text(gapLine(me: me, ahead: ahead))
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .listRowBackground(Color.clear)
                            }
                        }
                    }
                    Section {
                        ForEach(board.leaderboard.dropFirst(podium.count)) { entry in
                            CrewRow(entry: entry)
                                .listRowBackground(Rectangle().fill(entry.isCurrentUser ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(Theme.card)))
                        }
                    } footer: {
                        Text("XP comes from finished workouts, the sets in them, records and achievements.")
                    }
                } else if let error {
                    LoadFailed(error: error, retry: load)
                } else {
                    ProgressView()
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Crew")
            .refreshable { await load() }
            .task { await load() }
        }
    }

    /// The workout estimate uses your own average XP per workout (records and
    /// achievements make it far from a flat number), and only once there are enough to average.
    private func gapLine(me: Leaderboard.Entry, ahead: Leaderboard.Entry) -> String {
        let gap = ahead.points - me.points
        let line = "\(gap.formatted()) XP behind \(firstName(ahead.name))."
        guard me.totalWorkouts >= 3, me.points > 0 else { return line }
        let perWorkout = Double(me.points) / Double(me.totalWorkouts)
        let n = Int(ceil(Double(gap) / perWorkout))
        return line + " At your usual pace, about \(n) \(n == 1 ? "workout" : "workouts")."
    }

    private func firstName(_ name: String?) -> String {
        name?.split(separator: " ").first.map(String.init) ?? "the next spot"
    }

    private func load() async {
        board = model.api.cached("api/leaderboard") ?? board
        do { board = try await model.api.get("api/leaderboard"); error = nil }
        catch { if board == nil { self.error = error } }
    }
}

private struct CrewRow: View {
    let entry: Leaderboard.Entry

    var body: some View {
        HStack(spacing: 14) {
            Text("\(entry.rank)")
                .font(.figure(.title2))
                .monospacedDigit()
                .foregroundStyle(medal ?? .secondary)
                .frame(width: 34)
            Initials(name: entry.name ?? "?")
            VStack(alignment: .leading, spacing: 2) {
                Text((entry.name ?? "Someone") + (entry.isCurrentUser ? " (you)" : ""))
                    .font(.body.weight(.semibold))
                Text(MetalTier.of(entry.level).name)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            MetalBadge(level: entry.level, size: 38)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Format.compact(Double(entry.points)))
                    .font(.figure(.headline))
                    .monospacedDigit()
                Text("XP").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var medal: Color? { Medal.color(entry.rank) }
}

struct Initials: View {
    let name: String
    var size: CGFloat = 36

    var body: some View {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        Text(letters.isEmpty ? "?" : letters.uppercased())
            .font(.system(size: size * 0.4, weight: .bold))
            .frame(width: size, height: size)
            .background(Theme.cardRaised, in: .circle)
            .accessibilityHidden(true)
    }
}

/// Gold, silver, bronze keep their own colours (MEDAL_COLORS on the web).
enum Medal {
    static func color(_ rank: Int) -> Color? {
        switch rank {
        case 1: Color(red: 0.85, green: 0.65, blue: 0.10)
        case 2: Color(red: 0.60, green: 0.62, blue: 0.66)
        case 3: Color(red: 0.80, green: 0.50, blue: 0.20)
        default: nil
        }
    }
}

/// The top three on blocks, second–first–third, heights by rank like a real podium.
/// The blocks are cast in their medal metal; whoever you are gets the accent ring.
private struct Podium: View {
    let entries: [Leaderboard.Entry]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var raised = false

    var body: some View {
        let order = [1, 0, 2].compactMap { entries.indices.contains($0) ? entries[$0] : nil }
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(order) { e in column(e) }
        }
        .padding(.horizontal, 16)
        .onAppear {
            if reduceMotion { raised = true } else { withAnimation(.spring(duration: 0.6, bounce: 0.25).delay(0.1)) { raised = true } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Top three")
    }

    private func column(_ e: Leaderboard.Entry) -> some View {
        let metal = Medal.color(e.rank) ?? .secondary
        let height: CGFloat = [1: 110, 2: 82, 3: 64][e.rank] ?? 60
        return VStack(spacing: 8) {
            Initials(name: e.name ?? "?", size: e.rank == 1 ? 58 : 48)
                .overlay { Circle().strokeBorder(e.isCurrentUser ? AnyShapeStyle(.tint) : AnyShapeStyle(metal.opacity(0.8)), lineWidth: 2.5) }
            VStack(spacing: 0) {
                Text(e.isCurrentUser ? "You" : (e.name?.split(separator: " ").first.map(String.init) ?? "Someone"))
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(Format.compact(Double(e.points)) + " XP")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            ZStack(alignment: .top) {
                UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12, style: .continuous)
                    .fill(metal.opacity(0.22))
                    .overlay(alignment: .top) {
                        UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12, style: .continuous)
                            .fill(metal).frame(height: 4)
                    }
                // Metal on its own tint is about 2:1; pulled toward the label colour it
                // still reads as gold, silver, bronze and clears 3:1 in both appearances.
                Text("\(e.rank)")
                    .font(.figure(.largeTitle)).foregroundStyle(metal.mix(with: Color(.label), by: 0.4))
                    .padding(.top, 10)
            }
            .frame(height: raised ? height : 8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rank \(e.rank), \(e.isCurrentUser ? "you" : e.name ?? "someone"), \(e.points) XP")
    }
}
