import SwiftUI

nonisolated struct SignedInDevice: Decodable, Identifiable, Sendable {
    var id: String
    var name: String
    var createdAt: Date
    var lastUsedAt: Date?
    var current: Bool
}

private nonisolated struct DevicesPayload: Decodable, Sendable { var devices: [SignedInDevice] }

/// Every install signed in to this account. A lost phone is signed out from
/// here, from any other device, without touching the rest.
struct DevicesView: View {
    @Environment(AppModel.self) private var model
    @State private var devices: [SignedInDevice]?
    @State private var problem: String?
    @State private var revoking: SignedInDevice?

    var body: some View {
        List {
            if let devices {
                Section {
                    ForEach(devices) { device in
                        row(device)
                            .swipeActions {
                                if !device.current {
                                    Button("Sign out", role: .destructive) { revoking = device }
                                }
                            }
                    }
                } footer: {
                    Text("Signing a device out ends its access right away. Anything it hasn't sent yet stays on it until it signs back in.")
                }
            } else if let problem {
                ContentUnavailableView("Couldn't load devices", systemImage: "iphone.slash", description: Text(problem))
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Devices")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog(
            "Sign out \(revoking?.name ?? "this device")?",
            isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
            titleVisibility: .visible,
            presenting: revoking
        ) { device in
            Button("Sign out", role: .destructive) { Task { await revoke(device) } }
        }
    }

    private func row(_ device: SignedInDevice) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(device.name)
                if device.current {
                    Text("This device").font(.caption.weight(.semibold)).foregroundStyle(.tint)
                }
            }
            Group {
                if let used = device.lastUsedAt {
                    Text("Last used \(used, format: .relative(presentation: .named))")
                } else {
                    Text("Signed in \(device.createdAt, format: .dateTime.day().month().year())")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Sign out") { if !device.current { revoking = device } }
    }

    private func load() async {
        do {
            devices = try await model.api.get("api/devices", as: DevicesPayload.self).devices
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func revoke(_ device: SignedInDevice) async {
        devices?.removeAll { $0.id == device.id }
        Haptics.tick()
        do { try await model.api.sendIgnoringResult("DELETE", "api/devices/\(device.id)") } catch { await load() }
    }
}
