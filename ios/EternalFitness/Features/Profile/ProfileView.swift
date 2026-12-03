import SwiftUI

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var healthOn = HealthExporter.shared.isEnabled
    @State private var confirmSignOut = false
    @State private var exportURL: URL?
    @State private var exporting = false

    var body: some View {
        NavigationStack {
            List {
                if let p = model.profile {
                    Section {
                        HStack(spacing: 14) {
                            Initials(name: p.name ?? p.email, size: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name ?? "You").font(.title3.weight(.semibold))
                                Text(p.email).font(.subheadline).foregroundStyle(.secondary)
                                let level = Levels.level(for: p.points)
                                Text("Level \(level) · \(Levels.title(for: level))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button("Edit profile") { editing = true }
                    }
                    Section("Body") {
                        LabeledContent("Weight", value: p.weight.map { Format.weight($0, metric: p.useMetric) } ?? "—")
                        LabeledContent("Goal", value: p.weightGoal.map { Format.weight($0, metric: p.useMetric) } ?? "—")
                        LabeledContent("Height", value: p.height.map { height($0, metric: p.useMetric) } ?? "—")
                    }
                }

                Section("Units") {
                    Picker("Units", selection: Binding(get: { model.useMetric }, set: { v in Task { await model.setUseMetric(v) } })) {
                        Text("Pounds (lbs)").tag(false)
                        Text("Kilograms (kg)").tag(true)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section {
                    ForEach(AccentTheme.allCases) { theme in
                        Button {
                            Task { await model.setAccent(theme) }
                        } label: {
                            HStack(spacing: 12) {
                                Circle().fill(theme.color).frame(width: 24, height: 24)
                                VStack(alignment: .leading) {
                                    Text(theme.name).foregroundStyle(.primary)
                                    Text(theme.blurb).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if model.accent == theme { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(.tint) }
                            }
                            .contentShape(.rect)
                        }
                        // Plain, or the button tint paints every theme name in the current accent.
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(model.accent == theme ? .isSelected : [])
                    }
                } header: {
                    Text("Accent")
                } footer: {
                    Text("Follows you to the web app too.")
                }

                if HealthExporter.shared.isAvailable {
                    Section {
                        Toggle("Save workouts to Health", isOn: Binding(get: { healthOn }, set: { on in
                            Task {
                                if on { healthOn = await HealthExporter.shared.enable() }
                                else { HealthExporter.shared.disable(); healthOn = false }
                            }
                        }))
                    } footer: {
                        Text("Each finished workout is added to Health as strength training, so it counts toward your Move and Exercise rings.")
                    }
                }

                Section("Your data") {
                    Button {
                        Task { await export() }
                    } label: {
                        Label(exporting ? "Preparing…" : "Export everything", systemImage: "square.and.arrow.up")
                    }
                    .disabled(exporting)
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("Share export file", systemImage: "doc") }
                    }
                }

                Section {
                    LabeledContent("Server", value: model.session.serverURL?.host() ?? "—")
                    Button("Sign out", role: .destructive) { confirmSignOut = true }
                } footer: {
                    Text("Eternal for iOS \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $editing) { EditProfileView() }
            .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { dismiss(); model.signOut() }
            } message: {
                Text(model.workout.active != nil ? "Your workout in progress stays on the server; sign back in to finish it." : "Your data stays on your server.")
            }
            .task { await model.loadProfile() }
        }
    }

    private func height(_ value: Double, metric: Bool) -> String {
        if metric { return "\(Int(value)) cm" }
        let inches = Int(value.rounded())
        return "\(inches / 12)′ \(inches % 12)″"
    }

    private func export() async {
        exporting = true
        defer { exporting = false }
        guard let data: JSONValue = try? await model.api.get("api/user/export"),
              let bytes = try? JSONCoding.encoder.encode(data) else { return }
        let url = FileManager.default.temporaryDirectory.appending(path: "eternal-fitness-export.json")
        try? bytes.write(to: url)
        exportURL = url
    }
}

struct EditProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var age: Int?
    @State private var gender = ""
    @State private var height: Double?
    @State private var weight: Double?
    @State private var goal: Double?
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        let metric = model.useMetric
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).textContentType(.name)
                    TextField("Age", value: $age, format: .number).keyboardType(.numberPad)
                    Picker("Gender", selection: $gender) {
                        Text("Not set").tag("")
                        Text("Female").tag("female")
                        Text("Male").tag("male")
                        Text("Other").tag("other")
                    }
                }
                Section {
                    LabeledContent("Height (\(metric ? "cm" : "in"))") {
                        TextField("—", value: $height, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Weight (\(Format.unit(metric)))") {
                        TextField("—", value: $weight, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Goal weight (\(Format.unit(metric)))") {
                        TextField("—", value: $goal, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    if let error { Text(error).foregroundStyle(Theme.danger) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }
            }
        }
        .onAppear {
            guard let p = model.profile else { return }
            name = p.name ?? ""
            age = p.age
            gender = p.gender ?? ""
            height = p.height
            weight = p.weight
            goal = p.weightGoal
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        struct Payload: Encodable {
            let name: String; let age: Int?; let gender: String?; let height: Double?; let weight: Double?
            let useMetric: Bool; let weightGoal: Double?
            func encode(to encoder: Encoder) throws {
                // Explicit nulls clear a field; the server treats a missing key as "unchanged".
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(name, forKey: .name); try c.encode(age, forKey: .age); try c.encode(gender, forKey: .gender)
                try c.encode(height, forKey: .height); try c.encode(weight, forKey: .weight)
                try c.encode(useMetric, forKey: .useMetric); try c.encode(weightGoal, forKey: .weightGoal)
            }
            enum CodingKeys: String, CodingKey { case name, age, gender, height, weight, useMetric, weightGoal }
        }
        do {
            try await model.api.sendIgnoringResult("PUT", "api/profile", body: Payload(
                name: name.trimmingCharacters(in: .whitespaces), age: age, gender: gender.isEmpty ? nil : gender,
                height: height, weight: weight, useMetric: model.useMetric, weightGoal: goal))
            await model.loadProfile()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
