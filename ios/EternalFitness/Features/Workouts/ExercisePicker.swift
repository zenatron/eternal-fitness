import SwiftUI

/// The library, made browsable. Opens on the body: tap the muscles you want
/// and they heat up, the way they will after the workout, and the list
/// narrows to lifts that work them. Below the body, the list is grouped by
/// muscle instead of one long alphabet, and only shows what the gym you're
/// in can do unless you ask for everything.
struct ExercisePicker: View {
    enum Kind: Hashable { case all, strength, cardio }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onPick: (LibraryExercise) -> Void

    @State private var query = ""
    @State private var kind: Kind
    @State private var muscles: [BodyRegion] = []
    @State private var favoritesOnly = false
    @State private var easyOnly = false
    /// Hide lifts the current gym can't do. On whenever a gym is set up.
    @State private var gymOnly = true
    @State private var creating = false
    @State private var bodyShown = true
    @FocusState private var searching: Bool

    init(startWith kind: Kind = .all, onPick: @escaping (LibraryExercise) -> Void) {
        self.onPick = onPick
        _kind = State(initialValue: kind)
    }

    private var gear: Set<EquipmentKind>? { gymOnly ? model.gyms.available : nil }
    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    private var results: [LibraryExercise] {
        let terms = query.lowercased().split(separator: " ").map(String.init)
        return model.library.filter { ex in
            if kind == .cardio && !ex.isCardio || kind == .strength && ex.isCardio { return false }
            if favoritesOnly && !model.gyms.isFavorite(ex.key) { return false }
            if easyOnly && ExerciseTraits.level(ex) != .beginner { return false }
            if !ExerciseTraits.fits(ex, gear) { return false }
            if !muscles.isEmpty && !muscles.contains(where: { ExerciseTraits.emphasis(ex, on: $0) >= 0.45 }) { return false }
            guard !terms.isEmpty else { return true }
            let haystack = ([ex.name] + ex.muscles + ex.equipment).joined(separator: " ").lowercased()
            return terms.allSatisfy { haystack.contains($0) }
        }
    }

    /// With muscles picked, the lifts that hit them hardest come first.
    private var ranked: [LibraryExercise] {
        let q = query.lowercased()
        return results.sorted { a, b in
            if !q.isEmpty {
                let ap = a.name.lowercased().hasPrefix(q), bp = b.name.lowercased().hasPrefix(q)
                if ap != bp { return ap }
            }
            if !muscles.isEmpty {
                let ea = muscles.map { ExerciseTraits.emphasis(a, on: $0) }.max() ?? 0
                let eb = muscles.map { ExerciseTraits.emphasis(b, on: $0) }.max() ?? 0
                if abs(ea - eb) > 0.05 { return ea > eb }
                let ca = ExerciseTraits.isCompound(a), cb = ExerciseTraits.isCompound(b)
                if ca != cb { return ca }
            }
            return a.name < b.name
        }
    }

    private var browsing: Bool { trimmed.isEmpty && muscles.isEmpty && !favoritesOnly }

    private var yours: [LibraryExercise] {
        let keys = Set(model.templates.flatMap { $0.exercises.map(\.exerciseKey) })
        return results.filter { keys.contains($0.key) }.sorted { $0.name < $1.name }
    }

    private var favorites: [LibraryExercise] {
        results.filter { model.gyms.isFavorite($0.key) }.sorted { $0.name < $1.name }
    }

    /// Everything else, under the muscle it mostly works.
    private var grouped: [(region: BodyRegion?, items: [LibraryExercise])] {
        let groups = Dictionary(grouping: results) { ex in ex.isCardio ? nil : ExerciseTraits.primary(ex) }
        let order: [BodyRegion?] = ExerciseTraits.regionOrder.map(Optional.some) + [nil]
        return order.compactMap { r in groups[r].map { (r, $0.sorted { $0.name < $1.name }) } }
    }

    private var canCreate: Bool {
        trimmed.count >= 2 && !model.library.contains { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    filters
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))

                if browsing {
                    if !favorites.isEmpty { Section("Favorites") { ForEach(favorites) { row($0) } } }
                    if !yours.isEmpty { Section("In your workouts") { ForEach(yours) { row($0) } } }
                    ForEach(grouped, id: \.region) { group in
                        Section {
                            ForEach(group.items) { row($0) }
                        } header: {
                            Text(group.region?.label ?? "Cardio")
                        }
                    }
                } else {
                    Section {
                        ForEach(ranked) { row($0) }
                    } header: {
                        if !results.isEmpty { Text(Format.count(results.count, "exercise")) }
                    }
                }

                if canCreate {
                    Section {
                        Button { creating = true } label: {
                            Label("New exercise “\(trimmed)”", systemImage: "plus.circle")
                        }
                        .listRowBackground(Theme.card)
                    } footer: {
                        Text("Not in the library? Add it, and it's yours in every workout from now on.")
                    }
                }
            }
            .listSectionSpacing(14)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .overlay {
                if model.library.isEmpty { ProgressView() }
                else if results.isEmpty && !canCreate { empty }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Exercise, muscle or equipment")
            .searchFocused($searching)
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Add exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .sheet(isPresented: $creating) {
                NewExerciseView(name: trimmed) { created in
                    onPick(created)
                    dismiss()
                }
            }
            .sensoryFeedback(.selection, trigger: muscles)
            .task { if model.library.isEmpty { await model.loadLibrary() } }
        }
    }

    // MARK: Filters

    private var filters: some View {
        VStack(spacing: Space.m) {
            Picker("Kind", selection: $kind) {
                Text("Strength").tag(Kind.strength)
                Text("Cardio").tag(Kind.cardio)
                Text("All").tag(Kind.all)
            }
            .pickerStyle(.segmented)

            if kind != .cardio && bodyShown && trimmed.isEmpty {
                MuscleMap(selection: $muscles)
                    .frame(height: 210)
                    .padding(.vertical, Space.xs)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }

            Wrap(spacing: Space.s) {
                if kind != .cardio && trimmed.isEmpty {
                    FilterChip(title: bodyShown ? "Hide body" : "Body", symbol: "figure.stand", on: false) {
                        withAnimation(.snappy) { bodyShown.toggle() }
                    }
                }
                ForEach(muscles) { r in
                    FilterChip(title: r.label, symbol: "xmark", on: true, trailingSymbol: true) {
                        withAnimation(.snappy) { muscles.removeAll { $0 == r } }
                    }
                    .accessibilityLabel("Remove \(r.label)")
                }
                FilterChip(title: "Favorites", symbol: favoritesOnly ? "star.fill" : "star", on: favoritesOnly) {
                    withAnimation(.snappy) { favoritesOnly.toggle() }
                }
                if let gym = model.gyms.current, !gym.isFull {
                    FilterChip(title: gymOnly ? "At \(gym.name)" : "Any gym", symbol: "mappin.and.ellipse", on: gymOnly) {
                        withAnimation(.snappy) { gymOnly.toggle() }
                    }
                }
                FilterChip(title: "Easy to learn", symbol: "leaf", on: easyOnly) {
                    withAnimation(.snappy) { easyOnly.toggle() }
                }
            }
        }
        .padding(.horizontal, Space.l)
    }

    @ViewBuilder
    private var empty: some View {
        if !trimmed.isEmpty {
            ContentUnavailableView.search(text: trimmed)
        } else {
            ContentUnavailableView {
                Label("Nothing fits", systemImage: "line.3.horizontal.decrease")
            } description: {
                Text(gymOnly && model.gyms.available != nil
                     ? "None of these work with what \(model.gyms.current?.name ?? "this gym") has. Turn off the gym filter to see them all."
                     : "Loosen a filter to see more.")
            }
        }
    }

    // MARK: Rows

    private func row(_ ex: LibraryExercise) -> some View {
        let favorite = model.gyms.isFavorite(ex.key)
        return HStack(spacing: Space.m) {
            Button {
                onPick(ex)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ex.name).foregroundStyle(.primary)
                    HStack(spacing: Space.s) {
                        if ExerciseTraits.level(ex) == .beginner && !ex.isCardio {
                            Text("Easy to learn").foregroundStyle(Theme.success)
                            Text("·").foregroundStyle(.tertiary)
                        }
                        Text((ex.muscles.prefix(2) + ex.equipment.prefix(1)).joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.snappy) { model.gyms.toggleFavorite(ex.key) }
            } label: {
                Image(systemName: favorite ? "star.fill" : "star")
                    .font(.body)
                    .foregroundStyle(favorite ? AnyShapeStyle(Theme.award) : AnyShapeStyle(.tertiary))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: favorite)
            .accessibilityLabel(favorite ? "Remove from favorites" : "Add to favorites")
        }
        .padding(.vertical, -4)
        .listRowBackground(Theme.card)
        .swipeActions {
            if ex.isCustom {
                Button("Delete", role: .destructive) { Task { await model.deleteExercise(ex) } }
            }
        }
    }
}

/// A capsule filter: tinted when on.
struct FilterChip: View {
    let title: String
    let symbol: String
    let on: Bool
    var trailingSymbol = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                if !trailingSymbol { Image(systemName: symbol).font(.caption.weight(.semibold)) }
                Text(title).font(.subheadline.weight(.medium))
                if trailingSymbol { Image(systemName: symbol).font(.caption2.weight(.bold)) }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Space.m)
            .frame(minHeight: 36)
            .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.label)))
            .background(on ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(Theme.card), in: .capsule)
            .overlay { Capsule().strokeBorder(on ? AnyShapeStyle(.tint.opacity(0.5)) : AnyShapeStyle(Theme.hairline), lineWidth: 1) }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The recovery body, turned into a picker: chosen muscles glow as if just
/// worked, everything else is cold metal.
struct MuscleMap: View {
    @Binding var selection: [BodyRegion]

    var body: some View {
        BodyHeatMap(recovery: heat, selected: nil, chosen: Set(selection)) { region in
            withAnimation(.easeOut(duration: 0.18)) {
                if let i = selection.firstIndex(of: region) { selection.remove(at: i) } else { selection.append(region) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Muscles")
        .accessibilityHint("Select muscles to filter by")
    }

    private var heat: [BodyRegion: RegionRecovery] {
        Dictionary(uniqueKeysWithValues: BodyRegion.allCases.map { r in
            (r, RegionRecovery(region: r, freshness: selection.contains(r) ? 0.18 : 1, hoursSinceTrained: nil))
        })
    }
}
