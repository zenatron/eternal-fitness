import Foundation
@testable import EternalFitness

/// Stands in for the server's workout-in-progress routes, close enough to
/// `src/app/api/session/active` to test the phone's side of the conversation.
nonisolated final class FakeServer: URLProtocol, @unchecked Sendable {
    struct State {
        var active: [String: Any]?
        var reachable = true
        /// Hang up instead of answering, after doing the work.
        var loseReplies = false
        var completed: [String] = []
        var log: [String] = []
    }
    nonisolated(unsafe) private static var state = State()
    private static let lock = NSLock()

    static func update<T>(_ body: (inout State) -> T) -> T { lock.withLock { body(&state) } }
    static func reset() { update { $0 = State() } }
    static var now: State { update { $0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let body = Self.json(request)
        let answer: (Int, [String: Any])? = Self.update { s in
            guard s.reachable else { return nil }
            let a = Self.handle(request, body, &s)
            return s.loseReplies ? nil : a
        }
        guard let (status, payload) = answer else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: payload))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func ok(_ data: Any) -> (Int, [String: Any]) { (200, ["data": data]) }
    private static func fail(_ status: Int, _ message: String) -> (Int, [String: Any]) { (status, ["error": ["message": message]]) }
    private static func envelope(_ s: State) -> (Int, [String: Any]) { ok(["activeSession": s.active.map { $0 as Any } ?? NSNull()]) }

    private static func handle(_ r: URLRequest, _ body: [String: Any], _ s: inout State) -> (Int, [String: Any]) {
        let method = r.httpMethod ?? "GET", path = r.url!.path()
        s.log.append("\(method) \(path)")
        guard path.hasPrefix("/api/v1/session/active") else { return fail(404, "Not in this fake") }
        if path.hasSuffix("/complete") {
            let key = r.value(forHTTPHeaderField: "Idempotency-Key") ?? ""
            if !s.completed.contains(key) { s.completed.append(key) }
            let snapshot = body["snapshot"] as? [String: Any]
            if snapshot?["startedAt"] as? String == s.active?["startedAt"] as? String { s.active = nil }
            return ok([:] as [String: Any])
        }
        switch method {
        case "GET": return envelope(s)
        case "POST":
            guard s.active == nil else { return fail(409, "Already active") }
            s.active = ["templateId": body["templateId"]!, "templateName": body["templateName"]!, "originalTemplate": body["template"]!,
                        "startedAt": body["startedAt"]!, "performance": [String: Any](), "isTimerActive": true, "version": 1]
            return envelope(s)
        case "PATCH":
            guard var active = s.active else { return fail(404, "None") }
            guard body["startedAt"] as? String == active["startedAt"] as? String,
                  body["version"] as? Int == active["version"] as? Int else { return fail(409, "Conflict") }
            for key in ["performance", "modifiedTemplate", "accumulatedSeconds", "isTimerActive"] where body[key] != nil { active[key] = body[key] }
            active["version"] = (active["version"] as! Int) + 1
            s.active = active
            return envelope(s)
        default:
            let about = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "startedAt" }?.value
            if about == s.active?["startedAt"] as? String { s.active = nil }
            return ok([:] as [String: Any])
        }
    }

    private static func json(_ r: URLRequest) -> [String: Any] {
        var data = r.httpBody ?? Data()
        if data.isEmpty, let stream = r.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 65536)
            while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 { data.append(buffer, count: n) }
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}
