import Foundation

enum APIError: LocalizedError, Equatable {
    case notConfigured
    case unauthorized
    case offline
    case timedOut
    case server(status: Int, message: String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "No server is set up yet."
        case .unauthorized: "Your session ended. Sign in again."
        case .offline: "Can't reach your server. Check your connection."
        case .timedOut: "Your server took too long to answer. Try again."
        case .server(_, let message): message
        case .decoding: "The server sent something this version of the app doesn't understand."
        }
    }

    var isConnectivity: Bool { self == .offline || self == .timedOut }
}

/// Talks to the Eternal Fitness server with the credential from `Session`.
///
/// Calls go to `/api/v1`, where every route answers `{ data }` or
/// `{ error: { message } }`. A server from before v1 answers 404 there; the
/// client then drops to `/api` for the rest of the launch. The decoder still
/// accepts a bare payload, which older servers sent for a few routes.
@Observable
final class APIClient {
    let session: Session
    private let urlSession: URLSession
    /// Called when the server rejects the credential, so the UI can return to sign-in.
    var onUnauthorized: (() -> Void)?
    /// False once the server has shown it has no /api/v1.
    private var versioned = true

    /// "api/dashboard" → "api/v1/dashboard". Call sites and the response cache
    /// keep the unversioned path.
    private func wirePath(_ path: String) -> String {
        guard versioned, path.hasPrefix("api/"), !path.hasPrefix("api/v1/") else { return path }
        return "api/v1/" + path.dropFirst(4)
    }

    init(session: Session) {
        self.session = session
        let config = URLSessionConfiguration.default
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        urlSession = URLSession(configuration: config)
    }

    private struct Envelope<T: Decodable>: Decodable { let data: T }
    private struct ErrorEnvelope: Decodable {
        struct Body: Decodable { let message: String? }
        let error: Body?
    }

    /// GETs are cached on disk, so a launch with no signal still paints the
    /// last thing the server said instead of an empty screen.
    func get<T: Decodable>(_ path: String, query: [String: String] = [:], as type: T.Type = T.self) async throws -> T {
        let key = cacheKey(path: path, query: query)
        do {
            let data = try await perform(method: "GET", path: path, query: query, body: nil, headers: [:])
            let value = try decode(T.self, from: data)
            ResponseCache.write(data, key: key)
            return value
        } catch APIError.offline {
            if let data = ResponseCache.read(key: key), let value = try? decode(T.self, from: data) { return value }
            throw APIError.offline
        }
    }

    /// The cached copy only, for painting instantly before the network answers.
    func cached<T: Decodable>(_ path: String, query: [String: String] = [:], as type: T.Type = T.self) -> T? {
        guard let data = ResponseCache.read(key: cacheKey(path: path, query: query)) else { return nil }
        return try? decode(T.self, from: data)
    }

    private func cacheKey(path: String, query: [String: String]) -> String {
        let q = query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        return "\(session.serverURL?.host() ?? "")|\(path)?\(q)"
    }

    func send<T: Decodable>(_ method: String, _ path: String, body: (any Encodable)? = nil, headers: [String: String] = [:], as type: T.Type = T.self) async throws -> T {
        let encoded = try body.map { try JSONCoding.encoder.encode($0) }
        let data = try await perform(method: method, path: path, query: [:], body: encoded, headers: headers)
        return try decode(T.self, from: data)
    }

    func sendIgnoringResult(_ method: String, _ path: String, body: (any Encodable)? = nil, headers: [String: String] = [:]) async throws {
        let encoded = try body.map { try JSONCoding.encoder.encode($0) }
        _ = try await perform(method: method, path: path, query: [:], body: encoded, headers: headers)
    }

    func url(for path: String) -> URL? {
        session.serverURL?.appending(path: path)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        if let wrapped = try? JSONCoding.decoder.decode(Envelope<T>.self, from: data) { return wrapped.data }
        do { return try JSONCoding.decoder.decode(T.self, from: data) }
        catch { throw APIError.decoding(String(describing: error)) }
    }

    private func perform(method: String, path: String, query: [String: String], body: Data?, headers: [String: String]) async throws -> Data {
        guard let base = session.serverURL else { throw APIError.notConfigured }
        let wire = wirePath(path)
        var components = URLComponents(url: base.appending(path: wire), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = session.token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else if !session.cookies.isEmpty {
            request.setValue(session.cookieHeader, forHTTPHeaderField: "Cookie")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw APIError.timedOut
        } catch let error as URLError where error.code != .cancelled {
            throw APIError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.offline }
        session.absorb(response: http)

        switch http.statusCode {
        case 200..<300:
            return data.isEmpty ? Data("null".utf8) : data
        case 401:
            onUnauthorized?()
            throw APIError.unauthorized
        case 404 where wire != path && (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.error == nil:
            // Next's own not-found page, not a route's JSON 404: this server
            // predates /api/v1. Use /api from now on and try once more.
            versioned = false
            return try await perform(method: method, path: path, query: query, body: body, headers: headers)
        default:
            let message = (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.error?.message
            throw APIError.server(status: http.statusCode, message: message ?? "The server answered \(http.statusCode).")
        }
    }
}

/// Decodes and ignores whatever a write endpoint answers with.
struct Ignored: Decodable {
    init(from decoder: Decoder) throws {}
}
