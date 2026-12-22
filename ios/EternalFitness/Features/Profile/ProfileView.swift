import PhotosUI
import SwiftUI
import UserNotifications

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var health = HealthSync.shared
    @State private var watch = WatchWorkoutBridge.shared
    @State private var connecting = false
    @State private var savingBody = false
    @State private var confirmSignOut = false
    @State private var exportURL: URL?
    @State private var exporting = false
    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var testNote: String?
    @State private var testing = false
    /// The unit just picked, until it's confirmed.
    @State private var unitChange: Bool?
    @State private var changingUnits = false

    var body: some View {
        NavigationStack {
            CardList {
                if let p = model.profile {
                    Section {
                        HStack(spacing: Space.l) {
                            Avatar(url: p.avatarUrl ?? p.image, name: p.name ?? p.email, size: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name ?? "You").font(.title3.weight(.semibold))
                                Text(p.email).font(.subheadline).foregroundStyle(.secondary)
                                let level = Levels.level(for: p.points)
                                Text("Level \(level) · \(Levels.title(for: level))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        NavigationLink {
                            RanksView(points: p.points)
                        } label: {
                            let level = Levels.level(for: p.points)
                            HStack(spacing: Space.m) {
                                MetalBadge(level: level, size: 34)
                                Text("Ranks")
                                Spacer()
                                Text(MetalTier.of(level).name).foregroundStyle(.secondary)
                            }
                        }
                        Button("Edit profile") { editing = true }
                    }
                    Section {
                        LabeledContent("Weight", value: p.weight.map { Format.weight($0, metric: p.useMetric) } ?? "—")
                        if let offer = health.weightOffer(profile: p) {
                            HealthOfferRow(text: "Health has \(Format.weight(offer, metric: p.useMetric)) \(health.weight.map { when($0.date) } ?? "")",
                                           busy: savingBody,
                                           accept: { Task { if await saveBody(p, weight: offer) { health.markWeightSeen() } } },
                                           dismiss: { health.markWeightSeen() })
                        }
                        LabeledContent("Goal", value: p.weightGoal.map { Format.weight($0, metric: p.useMetric) } ?? "—")
                        LabeledContent("Height", value: p.height.map { height($0, metric: p.useMetric) } ?? "—")
                        if let offer = health.heightOffer(profile: p) {
                            HealthOfferRow(text: "Health has \(height(offer, metric: p.useMetric))",
                                           busy: savingBody,
                                           accept: { Task { if await saveBody(p, height: offer) { health.markHeightSeen() } } },
                                           dismiss: { health.markHeightSeen() })
                        }
                    } header: {
                        Text("Body")
                    }
                }

                Section {
                    Picker("Units", selection: Binding(get: { model.useMetric }, set: { if $0 != model.useMetric { unitChange = $0 } })) {
                        Text("Pounds (lbs)").tag(false)
                        Text("Kilograms (kg)").tag(true)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .disabled(changingUnits || model.workout.active != nil)
                } header: {
                    Text("Units")
                } footer: {
                    if changingUnits { Text("Converting your weights…") }
                    else if model.workout.active != nil { Text("Finish your workout to change units.") }
                }

                Section {
                    ForEach(AccentTheme.allCases) { theme in
                        Button {
                            Task { await model.setAccent(theme) }
                        } label: {
                            HStack(spacing: Space.m) {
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
                    Text("Saved to your account, so your other devices match.")
                }

                if health.isAvailable { healthSection }
                if model.session.token != nil { notificationsSection }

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
                    if model.session.token != nil {
                        NavigationLink("Devices") { DevicesView() }
                    }
                    if let server = model.session.serverURL {
                        NavigationLink("Invite someone") { InviteView(server: server) }
                    }
                    Button("Sign out", role: .destructive) { confirmSignOut = true }
                } footer: {
                    Text("Eternal for iOS \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                }
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .showsNotices()
            .sheet(isPresented: $editing) { EditProfileView() }
            .confirmationDialog(unitChange == true ? "Switch to kilograms?" : "Switch to pounds?",
                                isPresented: Binding(get: { unitChange != nil }, set: { if !$0 { unitChange = nil } }),
                                titleVisibility: .visible, presenting: unitChange) { metric in
                Button("Convert my weights") { changeUnits(metric, convert: true) }
                Button("Only change the label") { changeUnits(metric, convert: false) }
            } message: { metric in
                Text((metric ? "135 lbs becomes 61.2 kg" : "60 kg becomes 132.3 lbs")
                     + " across your workouts, history and records. If you've been logging in \(metric ? "kilograms" : "pounds") all along, change only the label.")
            }
            .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { dismiss(); model.signOut() }
            } message: {
                Text(model.workout.hasUnsentWorkouts
                     ? "\(Format.count(model.workout.pendingCompletions.count, "finished workout")) hasn't reached your server yet. Signing out deletes it from this phone."
                     : model.workout.active != nil ? "Your workout in progress stays on the server; sign back in to finish it." : "Your data stays on your server.")
            }
            .task {
                async let p: Void = model.loadProfile()
                async let a: Void = health.refreshAccess()
                async let h: Void = health.refresh()
                _ = await (p, a, h)
            }
        }
    }

    private var notificationsSection: some View {
        Section {
            switch notificationStatus {
            case .notDetermined?:
                Button("Turn on notifications") {
                    Task {
                        _ = await PushRegistration.requestAndRegister()
                        await refreshNotificationStatus()
                    }
                }
            case .denied?:
                Button("Allow in Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                }
            default:
                Button(testing ? "Sending…" : "Send a test notification") { Task { await sendTest() } }
                    .disabled(testing)
            }
        } header: {
            Text("Notifications")
        } footer: {
            Text(testNote ?? "Rest timers, and a warning a few hours before your forge goes out.")
        }
        .task { await refreshNotificationStatus() }
    }

    private func refreshNotificationStatus() async {
        notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func sendTest() async {
        testing = true
        defer { testing = false }
        do {
            try await model.api.sendIgnoringResult("POST", "api/push/test")
            testNote = "Sent. It should arrive in a few seconds."
        } catch {
            testNote = error.localizedDescription
        }
    }

    private var healthSection: some View {
        Section {
            Toggle(isOn: Binding(get: { health.isEnabled }, set: { on in
                if on {
                    connecting = true
                    Task { await health.connect(); connecting = false }
                } else {
                    health.disconnect()
                }
            })) {
                Text("Sync with Apple Health")
            }
            .disabled(connecting)
            if health.isEnabled && health.needsReview {
                Button("Allow reading calories and heart rate") { Task { await health.connect() } }
            }
            if health.isEnabled {
                Toggle("Add cardio from Health", isOn: $health.importsCardio)
                if watch.hasWatchApp {
                    Toggle("Start workouts on Apple Watch", isOn: $watch.isEnabled)
                }
                NavigationLink("Link Watch workouts") { HealthLinkView() }
            }
        } header: {
            Text("Apple Health")
        } footer: {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Saves each finished workout to Health, with its time and cardio distance. When the Watch recorded the same workout, Eternal links to it instead: the session gets its calories and heart rate, and Health keeps one workout, not two. Runs, rides and other cardio the Watch records on its own are added as sessions; walks only if you turn them on in Link Watch workouts.")
                if health.isEnabled && watch.hasWatchApp && watch.isEnabled {
                    Text("Starting a workout here starts one on your Watch too, so it records heart rate and calories and counts toward your rings. Finishing here saves it.")
                }
                if health.isEnabled {
                    if health.writeAccess == .denied {
                        Text("Saving workouts is turned off. Turn on Workouts for Eternal in Settings › Health › Data Access & Devices.")
                            .foregroundStyle(Color(.label))
                    } else if health.weight == nil && health.height == nil {
                        Text("No weight or height from Health yet. If you have some there, check that Eternal may read them in Settings › Health › Data Access & Devices.")
                    }
                } else {
                    Text("Turning this off stops syncing. To remove Eternal's access entirely, use Settings › Health.")
                }
            }
            .foregroundStyle(Color(.secondaryLabel))
        }
    }

    /// The profile PUT replaces every field, so send the rest back unchanged.
    private func saveBody(_ p: Profile, weight: Double? = nil, height: Double? = nil) async -> Bool {
        savingBody = true
        defer { savingBody = false }
        do {
            try await model.api.sendIgnoringResult("PUT", "api/profile", body: ProfilePayload(
                name: p.name ?? "", age: p.age, gender: p.gender, height: height ?? p.height, weight: weight ?? p.weight,
                useMetric: p.useMetric, weightGoal: p.weightGoal))
        } catch {
            model.notices.problem("Your profile wasn't updated.", error)
            return false
        }
        Haptics.tick()
        await model.loadProfile()
        return true
    }

    private func changeUnits(_ metric: Bool, convert: Bool) {
        changingUnits = true
        Task { await model.setUseMetric(metric, convert: convert); changingUnits = false }
    }

    private func when(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "from today" }
        if cal.isDateInYesterday(date) { return "from yesterday" }
        return "from \(Format.relative(date))"
    }

    private func height(_ value: Double, metric: Bool) -> String {
        if metric { return "\(Int(value)) cm" }
        let inches = Int(value.rounded())
        return "\(inches / 12)′ \(inches % 12)″"
    }

    private func export() async {
        exporting = true
        defer { exporting = false }
        do {
            let data: JSONValue = try await model.api.getFresh("api/user/export")
            let url = FileManager.default.temporaryDirectory.appending(path: "eternal-fitness-export.json")
            try JSONCoding.encoder.encode(data).write(to: url)
            exportURL = url
        } catch { model.notices.problem("The export didn't finish.", error) { Task { await export() } } }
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
    @State private var photo: PhotosPickerItem?
    @State private var savingPhoto = false

    var body: some View {
        let metric = model.useMetric
        NavigationStack {
            CardForm {
                Section {
                    HStack(spacing: Space.l) {
                        Avatar(url: model.profile?.avatarUrl ?? model.profile?.image, name: name, size: 72)
                            .overlay { if savingPhoto { Circle().fill(.black.opacity(0.5)); ProgressView().tint(.white) } }
                        VStack(alignment: .leading, spacing: 0) {
                            PhotosPicker(selection: $photo, matching: .images) {
                                Text(model.profile?.avatarUrl == nil ? "Choose photo" : "Change photo").frame(minHeight: 44)
                            }
                            if model.profile?.avatarUrl != nil {
                                Button("Remove photo", role: .destructive) { Task { await changePhoto(nil) } }.frame(minHeight: 44)
                            }
                        }
                        .buttonStyle(.borderless)
                        .disabled(savingPhoto)
                    }
                } footer: {
                    Text("Your crew sees this next to your name.")
                }
                Section {
                    // Labelled like the rows below: a bare "30" doesn't say it's an age.
                    LabeledContent("Name") {
                        TextField("Your name", text: $name).textContentType(.name).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Age") {
                        TextField("—", value: $age, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    Picker("Gender", selection: $gender) {
                        Text("Not set").tag("")
                        Text("Female").tag("female")
                        Text("Male").tag("male")
                        Text("Other").tag("other")
                    }
                }
                Section {
                    if metric {
                        LabeledContent("Height (cm)") {
                            TextField("—", value: $height, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                    } else {
                        // Nobody knows their height as "70 in": feet and inches, as it's said.
                        LabeledContent("Height") {
                            HStack(spacing: Space.xs) {
                                Picker("Feet", selection: feet) {
                                    Text("—").tag(Int?.none)
                                    ForEach(3...7, id: \.self) { Text("\($0) ft").tag(Int?.some($0)) }
                                }
                                Picker("Inches", selection: inches) {
                                    ForEach(0...11, id: \.self) { Text("\($0) in").tag($0) }
                                }
                                .disabled(height == nil)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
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
            .showsNotices()
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task { await changePhoto(item); photo = nil }
            }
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

    /// Saved right away, apart from the form: it's a picture, not a field.
    private func changePhoto(_ item: PhotosPickerItem?) async {
        savingPhoto = true
        defer { savingPhoto = false }
        do {
            if let item {
                guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
                      let jpeg = await image.byPreparingThumbnail(ofSize: image.size.scaled(toCover: 768))?.jpegData(compressionQuality: 0.85)
                else { throw APIError.decoding("photo") }
                try await model.api.upload("api/profile/avatar", field: "avatar", data: jpeg, type: "image/jpeg")
            } else {
                try await model.api.sendIgnoringResult("DELETE", "api/profile/avatar")
            }
            await model.loadProfile()
        } catch APIError.decoding {
            model.notices.say("That photo couldn't be read. Try another.")
        } catch {
            model.notices.problem("Your photo wasn't changed.", error)
        }
    }

    private var feet: Binding<Int?> {
        Binding {
            height.map { Int(($0 / 12).rounded(.down)) }
        } set: { ft in
            guard let ft else { height = nil; return }
            let inch = height.map { Int($0.rounded()) % 12 } ?? 0
            height = Double(ft * 12 + inch)
        }
    }

    private var inches: Binding<Int> {
        Binding {
            height.map { Int($0.rounded()) % 12 } ?? 0
        } set: { inch in
            let ft = height.map { Int(($0 / 12).rounded(.down)) } ?? 5
            height = Double(ft * 12 + inch)
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            try await model.api.sendIgnoringResult("PUT", "api/profile", body: ProfilePayload(
                name: name.trimmingCharacters(in: .whitespaces), age: age, gender: gender.isEmpty ? nil : gender,
                height: height, weight: weight, useMetric: model.useMetric, weightGoal: goal))
            await model.loadProfile()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Body of the profile PUT. Explicit nulls clear a field; the server treats a
/// missing key as "unchanged" only for useMetric, so send everything.
struct ProfilePayload: Encodable {
    let name: String; let age: Int?; let gender: String?; let height: Double?; let weight: Double?
    let useMetric: Bool; let weightGoal: Double?
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name); try c.encode(age, forKey: .age); try c.encode(gender, forKey: .gender)
        try c.encode(height, forKey: .height); try c.encode(weight, forKey: .weight)
        try c.encode(useMetric, forKey: .useMetric); try c.encode(weightGoal, forKey: .weightGoal)
    }
    enum CodingKeys: String, CodingKey { case name, age, gender, height, weight, useMetric, weightGoal }
}

/// Health has a different value than the profile: offer it, never apply it unasked.
private struct HealthOfferRow: View {
    let text: String
    let busy: Bool
    let accept: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "heart.fill").foregroundStyle(.pink).font(.footnote)
                .accessibilityHidden(true)
            Text(text).font(.subheadline).foregroundStyle(Color(.secondaryLabel))
            Spacer(minLength: 8)
            Button("Not now", action: dismiss)
                .buttonStyle(.borderless).foregroundStyle(Color(.secondaryLabel)).font(.subheadline)
            Button(busy ? "Saving…" : "Use", action: accept)
                .buttonStyle(.borderless).font(.subheadline.weight(.semibold))
                .disabled(busy)
        }
    }
}

private extension CGSize {
    /// This size shrunk, never grown, so its short side is `side`.
    func scaled(toCover side: CGFloat) -> CGSize {
        let k = min(1, side / max(1, min(width, height)))
        return CGSize(width: width * k, height: height * k)
    }
}
