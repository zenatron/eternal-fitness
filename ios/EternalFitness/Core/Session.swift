import Foundation
import Observation
import UIKit

/// Which server this phone talks to, and the credential for it.
///
/// Eternal Fitness is self-hosted, so the first thing the app needs is an
/// address. Sign-in then runs through that server's own web login (PocketID),
/// and `/mobile/auth` hands back a token for this install alone, which the
/// person can revoke from any other device. Servers from before device tokens
/// hand back the browser's session cookie instead; that still works.
@Observable
final class Session {
    struct StoredCookie: Codable, Hashable {
        var name: String
        var value: String
    }

    private static let serverKey = "serverURL"
    private static let cookieAccount = "cookies"
    private static let tokenAccount = "deviceToken"

    private(set) var serverURL: URL?
    private(set) var cookies: [StoredCookie] = []
    /// This install's bearer token, when the server issued one.
    private(set) var token: String?
    /// The sign-in attempt in flight, so a callback we did not start is refused.
    private var pendingState: String?

    var isSignedIn: Bool { serverURL != nil && (token != nil || !cookies.isEmpty) }

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.serverKey) { serverURL = URL(string: raw) }
        if let data = Keychain.get(Self.cookieAccount),
           let stored = try? JSONDecoder().decode([StoredCookie].self, from: data) {
            cookies = stored
        }
        if let data = Keychain.get(Self.tokenAccount) { token = String(data: data, encoding: .utf8) }
        #if DEBUG
        // `-devServer http://localhost:3000 -devToken eft_…`: a signed-in
        // launch against a local server, for the simulator and UI tests.
        // Nothing is stored, so the next ordinary launch is unaffected.
        let args = UserDefaults.standard
        if let server = args.string(forKey: "devServer").flatMap(Self.normalise), let dev = args.string(forKey: "devToken") {
            (serverURL, token, cookies) = (server, dev, [])
        }
        #endif
    }

    #if DEBUG
    /// Signed in to `server` in memory only, for tests.
    init(server: URL, token: String) { serverURL = server; self.token = token }
    #endif

    /// Accepts "fitness.example.com", "https://fitness.example.com/" or a LAN
    /// address, and returns the normalised origin, or nil if it is not a URL.
    static func normalise(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") {
            let looksLocal = text.hasPrefix("localhost") || text.hasPrefix("127.") || text.hasPrefix("192.168.") || text.hasPrefix("10.") || text.hasSuffix(".local") || text.contains(".local:")
            text = (looksLocal ? "http://" : "https://") + text
        }
        guard var components = URLComponents(string: text), let host = components.host, !host.isEmpty,
              components.scheme == "http" || components.scheme == "https" else { return nil }
        components.path = ""
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// A link that opens the app with this server filled in:
    /// eternalfitness://join?server=https://fitness.example.com
    static func inviteURL(for server: URL) -> URL? {
        var components = URLComponents()
        components.scheme = "eternalfitness"
        components.host = "join"
        components.queryItems = [URLQueryItem(name: "server", value: server.absoluteString)]
        return components.url
    }

    /// The server an invite link names, or nil if `url` is not one.
    static func server(fromInvite url: URL) -> URL? {
        guard url.scheme == "eternalfitness", url.host() == "join",
              let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "server" })?.value
        else { return nil }
        return normalise(raw)
    }

    func setServer(_ url: URL) {
        if url != serverURL { clearCredentials() }
        serverURL = url
        UserDefaults.standard.set(url.absoluteString, forKey: Self.serverKey)
    }

    func forgetServer() {
        clearCredentials()
        serverURL = nil
        UserDefaults.standard.removeObject(forKey: Self.serverKey)
    }

    /// The URL to open in the web authentication session.
    func beginSignIn() -> URL? {
        guard let serverURL else { return nil }
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let state = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        pendingState = state
        var components = URLComponents(url: serverURL.appending(path: "mobile/auth"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "state", value: state),
            // Asks for a device token, and names the row in Profile › Devices.
            URLQueryItem(name: "device", value: UIDevice.current.name),
        ]
        return components?.url
    }

    enum SignInError: LocalizedError {
        case mismatchedState, missingCookies
        var errorDescription: String? {
            switch self {
            case .mismatchedState: "That sign-in was started somewhere else. Try again from this screen."
            case .missingCookies: "The server signed you in but sent no session back. Check it runs version 3.17 or later."
            }
        }
    }

    func completeSignIn(callback: URL) throws {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let state = items.first { $0.name == "state" }?.value
        guard let state, state == pendingState else { throw SignInError.mismatchedState }
        pendingState = nil
        if let issued = items.first(where: { $0.name == "token" })?.value, issued.hasPrefix("eft_") {
            clearCredentials()
            token = issued
            Keychain.set(Data(issued.utf8), for: Self.tokenAccount)
            return
        }
        guard let encoded = items.first(where: { $0.name == "cookies" })?.value,
              let data = Data(base64URLEncoded: encoded),
              let received = try? JSONDecoder().decode([StoredCookie].self, from: data),
              !received.isEmpty else { throw SignInError.missingCookies }
        store(received)
    }

    /// Auth.js rolls the session cookie forward on use. Keep whatever the
    /// server last sent so a regularly used app never gets signed out.
    func absorb(response: HTTPURLResponse) {
        guard token == nil, let url = response.url,
              let fields = response.allHeaderFields as? [String: String] else { return }
        let fresh = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
            .filter { $0.name.contains("authjs.session-token") }
        guard !fresh.isEmpty else { return }
        var merged = Dictionary(uniqueKeysWithValues: cookies.map { ($0.name, $0) })
        for cookie in fresh {
            if cookie.value.isEmpty || (cookie.expiresDate.map { $0 < .now } ?? false) {
                merged[cookie.name] = nil
            } else {
                merged[cookie.name] = StoredCookie(name: cookie.name, value: cookie.value)
            }
        }
        let next = merged.values.sorted { $0.name < $1.name }
        if next != cookies { store(next) }
    }

    var cookieHeader: String {
        cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    func signOut() { clearCredentials() }

    private func store(_ list: [StoredCookie]) {
        cookies = list
        if let data = try? JSONEncoder().encode(list) { Keychain.set(data, for: Self.cookieAccount) }
    }

    private func clearCredentials() {
        cookies = []
        token = nil
        Keychain.delete(Self.cookieAccount)
        Keychain.delete(Self.tokenAccount)
    }
}

extension Data {
    init?(base64URLEncoded string: String) {
        var s = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        self.init(base64Encoded: s)
    }
}
