import AuthenticationServices
import SwiftUI

/// First run: where the server is, then sign in through its own login page.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var address = ""
    @State private var checking = false
    @State private var error: String?
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(model.accent.color)
                            .accessibilityHidden(true)
                        Text("Eternal")
                            .font(.figure(.largeTitle))
                        Text("Your crew's lifting log, on your own server. Sign in with the same account you use on the web.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }

                    if let server = model.session.serverURL {
                        signInStep(server)
                    } else {
                        serverStep
                    }

                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(Theme.danger)
                    }
                }
                .padding(24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
        }
        .onAppear { model.needsSignIn = false }
        .task(id: model.invitedServer) { await acceptInvite() }
    }

    private var serverStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Server address")
                .font(.headline)
            TextField("fitness.example.com", text: $address)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.continue)
                .focused($fieldFocused)
                .onSubmit { Task { await connect() } }
                .padding(14)
                .background(Theme.card, in: .rect(cornerRadius: 14, style: .continuous))
            Text("The address you open Eternal Fitness at in a browser. If someone sent you an invite link or code, open it and this fills in.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                Task { await connect() }
            } label: {
                Text(checking ? "Checking…" : "Continue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .foregroundStyle(model.accent.onAccent)
            .controlSize(.large)
            .disabled(address.isEmpty || checking)
        }
        .onAppear { fieldFocused = true }
    }

    private func signInStep(_ server: URL) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Server") {
                Text(server.port.map { "\(server.host() ?? ""):\($0)" } ?? server.host() ?? server.absoluteString)
                    .foregroundStyle(.primary)
            }
            .padding(14)
            .background(Theme.card, in: .rect(cornerRadius: 14, style: .continuous))

            Button {
                Task { await signIn() }
            } label: {
                Text(checking ? "Signing in…" : "Sign in")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .foregroundStyle(model.accent.onAccent)
            .controlSize(.large)
            .disabled(checking)

            Button("Use a different server") {
                model.session.forgetServer()
                error = nil
            }
            .font(.callout)
        }
    }

    /// From an invite link: fill in the address and check it, as if typed.
    private func acceptInvite() async {
        guard let invited = model.invitedServer else { return }
        model.invitedServer = nil
        if model.session.serverURL != nil { model.session.forgetServer() }
        address = invited.absoluteString
        await connect()
    }

    private func connect() async {
        error = nil
        guard let url = Session.normalise(address) else {
            error = "That doesn't look like an address. Try something like fitness.example.com."
            return
        }
        checking = true
        defer { checking = false }
        // /api/auth/providers is public on every Auth.js server; anything else
        // at this address isn't Eternal Fitness.
        var request = URLRequest(url: url.appending(path: "api/auth/providers"))
        request.timeoutInterval = 10
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else {
                error = "Something answered at \(url.host() ?? "that address"), but it isn't Eternal Fitness."
                return
            }
            model.session.setServer(url)
        } catch {
            self.error = "Couldn't reach \(url.host() ?? "that address"). Check the address and that you're on the right network."
        }
    }

    private func signIn() async {
        error = nil
        guard let url = model.session.beginSignIn() else { return }
        checking = true
        defer { checking = false }
        do {
            let callback = try await webAuth.authenticate(using: url, callback: .customScheme("eternalfitness"),
                                                          preferredBrowserSession: .ephemeral, additionalHeaderFields: [:])
            try model.session.completeSignIn(callback: callback)
            model.needsSignIn = false
            await model.bootstrap()
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            // The person closed the sheet; nothing to say.
        } catch {
            self.error = error.localizedDescription
        }
    }
}
