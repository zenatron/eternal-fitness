import Foundation
import OSLog
import UIKit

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
    private static let log = Logger(subsystem: "com.eternalfitness.app", category: "api")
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

    /// `protocols` lets tests answer in the server's place.
    init(session: Session, protocols: [AnyClass]? = nil) {
        self.session = session
        let config = URLSessionConfiguration.default
        if let protocols { config.protocolClasses = protocols }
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
        } catch let error as APIError where error.isConnectivity {
            if let data = ResponseCache.read(key: key), let value = try? decode(T.self, from: data) { return value }
            throw error
        }
    }

    /// A GET that only ever answers with what the server says now. For
    /// anything acted on rather than shown: an old answer about the workout
    /// in progress once deleted the one on the phone.
    func getFresh<T: Decodable>(_ path: String, query: [String: String] = [:], as type: T.Type = T.self) async throws -> T {
        try decode(T.self, from: try await perform(method: "GET", path: path, query: query, body: nil, headers: [:]))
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

    func send<T: Decodable>(_ method: String, _ path: String, body: (any Encodable)? = nil, headers: [String: String] = [:], timeout: TimeInterval? = nil, as type: T.Type = T.self) async throws -> T {
        let encoded = try body.map { try JSONCoding.encoder.encode($0) }
        let data = try await perform(method: method, path: path, query: [:], body: encoded, headers: headers, timeout: timeout)
        return try decode(T.self, from: data)
    }

    func sendIgnoringResult(_ method: String, _ path: String, query: [String: String] = [:], body: (any Encodable)? = nil, headers: [String: String] = [:]) async throws {
        let encoded = try body.map { try JSONCoding.encoder.encode($0) }
        _ = try await perform(method: method, path: path, query: query, body: encoded, headers: headers)
    }

    /// A profile picture: one of the server's own, or an address elsewhere (the
    /// sign-in provider's), which is asked without this server's credential.
    func picture(_ address: String) async -> UIImage? {
        var data: Data?
        if address.hasPrefix("/"), let parts = URLComponents(string: address) {
            let query = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
            data = try? await perform(method: "GET", path: String(parts.path.dropFirst()), query: query, body: nil, headers: [:])
        } else if let url = URL(string: address), url.scheme == "https" {
            data = try? await URLSession.shared.data(from: url).0
        }
        guard let data, let image = UIImage(data: data) else { return nil }
        PictureCache.store(image, for: address)
        return image
    }

    /// Sends one file the way a web form does.
    func upload(_ path: String, field: String, data: Data, type: String) async throws {
        let boundary = UUID().uuidString
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"\(field)\"\r\nContent-Type: \(type)\r\n\r\n".utf8)
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        _ = try await perform(method: "POST", path: path, query: [:], body: body,
                              headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"], timeout: 60)
    }

    func url(for path: String) -> URL? {
        session.serverURL?.appending(path: path)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONCoding.decoder.decode(Envelope<T>.self, from: data).data }
        catch let wrapped {
            do { return try JSONCoding.decoder.decode(T.self, from: data) }
            catch {
                // Screens keep showing their cached copy when this happens, so
                // without a line in the log it looks like nothing is wrong.
                // Names the field the app couldn't read, inside `data` or not.
                let hasData = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] != nil
                let why = String(describing: hasData ? wrapped : error)
                Self.log.error("Couldn't read \(String(describing: T.self), privacy: .public): \(why, privacy: .private)")
                throw APIError.decoding(why)
            }
        }
    }

    private func perform(method: String, path: String, query: [String: String], body: Data?, headers: [String: String], timeout: TimeInterval? = nil) async throws -> Data {
        guard let base = session.serverURL else { throw APIError.notConfigured }
        let wire = wirePath(path)
        var components = URLComponents(url: base.appending(path: wire), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        if let timeout { request.timeoutInterval = timeout }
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
            return try await perform(method: method, path: path, query: query, body: body, headers: headers, timeout: timeout)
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
