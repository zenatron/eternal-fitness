import SwiftUI

/// Where you train and what's there. The gym in use decides which lifts the
/// picker shows and the builder picks from. Pin a gym to where you're
/// standing and the app switches to it whenever you're back.
struct GymsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Gym?

    var body: some View {
        NavigationStack {
            List {
                if model.gyms.gyms.isEmpty {
                    Section {
                        Text("Tell Eternal what your gym has and it stops suggesting lifts you can't do there. Set up more than one if you train in different places.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                    }
                }
                if !model.gyms.gyms.isEmpty {
                    Section {
                        ForEach(model.gyms.gyms) { gym in
                            let current = gym.id == model.gyms.current?.id
                            HStack(spacing: Space.xs) {
                                Button {
                                    model.gyms.select(gym)
                                } label: {
                                    HStack(spacing: Space.m) {
                                        Image(systemName: current ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(current ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: Space.s) {
                                                Text(gym.name).font(.body.weight(.semibold)).foregroundStyle(Color(.label))
                                                if gym.isPinned {
                                                    Image(systemName: "mappin.circle.fill").font(.caption).foregroundStyle(.secondary)
                                                        .accessibilityLabel("Pinned to a location")
                                                }
                                            }
                                            Text(gym.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(current ? .isSelected : [])
                                Button { editing = gym } label: {
                                    Image(systemName: "info.circle").font(.title3).frame(width: 44, height: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Edit \(gym.name)")
                            }
                            .listRowBackground(Theme.card)
                            .swipeActions {
                                Button("Delete", role: .destructive) { model.gyms.delete(gym) }
                            }
                        }
                    } header: {
                        Text("In use")
                    } footer: {
                        if model.gyms.pickedByLocation, let g = model.gyms.current {
                            Text("Picked \(g.name) because you're there.")
                        }
                    }
                }
                Section("Add a gym") {
                    ForEach(Gym.presets, id: \.name) { preset in
                        Button {
                            editing = Gym(name: preset.name, equipment: preset.equipment)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name).foregroundStyle(Color(.label))
                                Text(preset.summary).font(.caption).foregroundStyle(Color(.secondaryLabel)).lineLimit(1)
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Gyms")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $editing) { gym in
                GymEditor(gym: gym, isNew: !model.gyms.gyms.contains { $0.id == gym.id })
            }
            .sensoryFeedback(.selection, trigger: model.gyms.current?.id)
        }
    }
}

private struct GymEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var gym: Gym
    let isNew: Bool
    @State private var locating = false
    @State private var locationProblem: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Name", text: $gym.name).font(.title3.weight(.semibold))
                }
                .listRowBackground(Theme.card)

                Section {
                    ForEach(EquipmentKind.allCases) { kind in
                        Toggle(isOn: Binding(
                            get: { gym.equipment.contains(kind) },
                            set: { on in if on { gym.equipment.insert(kind) } else { gym.equipment.remove(kind) } }
                        )) {
                            let text = VStack(alignment: .leading, spacing: 2) {
                                Text(kind.label)
                                Text(kind.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            if EquipmentKind.hasArt {
                                Label { text } icon: { EquipmentIcon(kind: kind).foregroundStyle(.tint) }
                            } else {
                                text
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                } header: {
                    HStack {
                        Text("What's there")
                        Spacer()
                        Button(gym.isFull ? "None" : "All") {
                            gym.equipment = gym.isFull ? [] : Set(EquipmentKind.allCases)
                        }
                        .font(.subheadline)
                        .textCase(nil)
                    }
                } footer: {
                    Text("\(fitting) of \(model.library.filter { !$0.isCardio }.count) lifts in the library can be done here. Bodyweight lifts always count.")
                }

                Section {
                    if gym.isPinned {
                        Label("Pinned where you were standing", systemImage: "mappin.circle.fill")
                            .listRowBackground(Theme.card)
                        Button("Pin to where I am now") { Task { await pin() } }
                            .listRowBackground(Theme.card)
                        Button("Remove pin", role: .destructive) { gym.latitude = nil; gym.longitude = nil }
                            .listRowBackground(Theme.card)
                    } else {
                        Button {
                            Task { await pin() }
                        } label: {
                            HStack {
                                Label("Pin to where I am now", systemImage: "location")
                                if locating { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(locating)
                        .listRowBackground(Theme.card)
                    }
                } header: {
                    Text("Location")
                } footer: {
                    Text(locationProblem ?? "Optional. When you open Eternal within about 250 m of here, it switches to this gym. Your location stays on this phone.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(isNew ? "New gym" : gym.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") {
                        model.gyms.save(gym)
                        if isNew { model.gyms.select(gym) }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(gym.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private var fitting: Int {
        let gear: Set<EquipmentKind>? = gym.isFull ? nil : gym.equipment
        return model.library.filter { !$0.isCardio && ExerciseTraits.fits($0, gear) }.count
    }

    private func pin() async {
        locating = true
        defer { locating = false }
        locationProblem = nil
        if let here = await GymLocator.shared.locate(askingPermission: true) {
            gym.latitude = here.coordinate.latitude
            gym.longitude = here.coordinate.longitude
        } else {
            locationProblem = GymLocator.shared.isDenied
                ? "Location is off for Eternal. Turn it on in Settings › Eternal › Location to pin a gym."
                : "Couldn't find where you are. Try again in a moment."
        }
    }
}

/// An equipment glyph: the SF Symbol where one exists, else drawn here in
/// the same line weight (only dip bars so far).
struct EquipmentIcon: View {
    let kind: EquipmentKind

    var body: some View {
        if let symbol = kind.symbol {
            Image(systemName: symbol)
        } else {
            DipBars().accessibilityHidden(true)
        }
    }
}

/// Parallel bars seen from the front corner, matching `pullup.bar`: round
/// bars, square feet, the near bar cutting the far one.
private struct DipBars: View {
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 22

    var body: some View {
        Canvas { ctx, box in
            let u = box.width, w = u * 0.085
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: y * u) }
            func bar(_ y: CGFloat, from x0: CGFloat, to x1: CGFloat, legs: [CGFloat], foot: CGFloat) -> (Path, Path) {
                var line = Path()
                line.move(to: pt(x0, y)); line.addLine(to: pt(x1, y))
                for x in legs { line.move(to: pt(x, y)); line.addLine(to: pt(x, foot)) }
                var feet = Path()
                for x in legs { feet.addRoundedRect(in: CGRect(x: (x - 0.075) * u, y: (foot - 0.06) * u, width: 0.15 * u, height: 0.07 * u), cornerSize: CGSize(width: w * 0.3, height: w * 0.3)) }
                return (line, feet)
            }
            let far = bar(0.2, from: 0.32, to: 0.98, legs: [0.44, 0.86], foot: 0.82)
            let near = bar(0.4, from: 0.02, to: 0.68, legs: [0.14, 0.56], foot: 1.0)
            let style = StrokeStyle(lineWidth: w, lineCap: .round)
            ctx.stroke(far.0, with: .foreground, style: style)
            ctx.fill(far.1, with: .foreground)
            ctx.blendMode = .clear
            ctx.stroke(near.0, with: .foreground, style: StrokeStyle(lineWidth: w * 2.6, lineCap: .round))
            ctx.blendMode = .normal
            ctx.stroke(near.0, with: .foreground, style: style)
            ctx.fill(near.1, with: .foreground)
        }
        .frame(width: size, height: size)
    }
}
