import SwiftUI

/// A lift the library lacks. Asks only what the app uses: the muscles it
/// works (for recovery), what it's done with (for the plate maths), whether
/// it is timed, and whether the weight is per side.
struct NewExerciseView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var name: String
    let onCreated: (LibraryExercise) -> Void

    @State private var primary: String?
    @State private var secondary: String?
    @State private var equipment: String?
    @State private var cardio = false
    @State private var perSide = false
    @State private var saving = false
    @State private var problem: String?

    init(name: String, onCreated: @escaping (LibraryExercise) -> Void) {
        _name = State(initialValue: name)
        self.onCreated = onCreated
    }

    private var muscles: [String] { Array(Set(model.library.flatMap(\.muscles))).sorted() }
    private var equipmentOptions: [String] { Array(Set(model.library.flatMap(\.equipment))).sorted() }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                }
                Section {
                    Picker("Main muscle", selection: $primary) {
                        Text("Choose").tag(String?.none)
                        ForEach(muscles, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Picker("Also works", selection: $secondary) {
                        Text("Nothing else").tag(String?.none)
                        ForEach(muscles.filter { $0 != primary }, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                } footer: {
                    Text("Recovery counts these muscles as worked when you log it.")
                }
                Section {
                    Picker("Equipment", selection: $equipment) {
                        Text("None").tag(String?.none)
                        ForEach(equipmentOptions, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Toggle("Timed or distance, not reps", isOn: $cardio)
                    Toggle("Weight is per side", isOn: $perSide).disabled(cardio)
                } footer: {
                    Text("Per side: one dumbbell's weight, or one leg at a time. The volume counts it twice.")
                }
                if let problem {
                    Section { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.danger) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("New exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { Task { await save() } }
                        .disabled(saving || name.trimmingCharacters(in: .whitespaces).count < 2 || primary == nil)
                }
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            let created = try await model.addExercise(.init(
                name: name.trimmingCharacters(in: .whitespaces),
                muscles: [primary, secondary].compactMap { $0 },
                equipment: equipment.map { [$0] } ?? [],
                exerciseType: cardio ? "cardio" : "strength",
                perSide: perSide && !cardio
            ))
            dismiss()
            onCreated(created)
        } catch {
            problem = error.localizedDescription
        }
    }
}
