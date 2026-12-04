import Foundation
import Observation

/// Which server this phone talks to, and the credential for it.
///
/// Eternal Fitness is self-hosted, so the first thing the app needs is an
/// address. Sign-in then runs through that server's own web login (PocketID),
/// which hands the Auth.js session cookie back through `/mobile/auth`.
@Observable
final class Session {
    struct StoredCookie: Codable, Hashable {
        var name: String
        var value: String
    }

    private static let serverKey = "serverURL"
    private static let cookieAccount = "cookies"

    private(set) var serverURL: URL?
    private(set) var cookies: [StoredCookie] = []
    /// The sign-in attempt in flight, so a callback we did not start is refused.
    private var pendingState: String?

    var isSignedIn: Bool { serverURL != nil && !cookies.isEmpty }

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.serverKey) { serverURL = URL(string: raw) }
        if let data = Keychain.get(Self.cookieAccount),
           let stored = try? JSONDecoder().decode([StoredCookie].self, from: data) {
            cookies = stored
        }
    }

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

    func setServer(_ url: URL) {
        if url != serverURL { clearCookies() }
        serverURL = url
        UserDefaults.standard.set(url.absoluteString, forKey: Self.serverKey)
    }

    func forgetServer() {
        clearCookies()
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
        components?.queryItems = [URLQueryItem(name: "state", value: state)]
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
        guard let encoded = items.first(where: { $0.name == "cookies" })?.value,
              let data = Data(base64URLEncoded: encoded),
              let received = try? JSONDecoder().decode([StoredCookie].self, from: data),
              !received.isEmpty else { throw SignInError.missingCookies }
        store(received)
    }

    /// Auth.js rolls the session cookie forward on use. Keep whatever the
    /// server last sent so a regularly used app never gets signed out.
    func absorb(response: HTTPURLResponse) {
        guard let url = response.url,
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

    func signOut() { clearCookies() }

    private func store(_ list: [StoredCookie]) {
        cookies = list
        if let data = try? JSONEncoder().encode(list) { Keychain.set(data, for: Self.cookieAccount) }
    }

    private func clearCookies() {
        cookies = []
        Keychain.delete(Self.cookieAccount)
    }
}

extension Data {
    init?(base64URLEncoded string: String) {
        var s = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        self.init(base64Encoded: s)
    }
}
