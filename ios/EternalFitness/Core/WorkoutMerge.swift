import Foundation

/// Decides what to do when this phone and the server disagree about the
/// workout in progress. Pure, so every case can be tested.
///
/// The rule behind all of it: sets logged here that the server hasn't
/// confirmed are never dropped because of what the server says.
nonisolated enum WorkoutMerge {
    struct Local {
        var session: ActiveSession
        /// Edits the server hasn't confirmed.
        var dirty: Bool
        /// Whether the server has this workout. False for one started offline.
        var registered: Bool
    }

    enum Decision: Equatable {
        case nothing
        /// Take the server's workout (or its newer copy of this one).
        case adoptRemote
        /// It was finished or discarded on another device, and nothing here is unsent.
        case dropLocal
        /// The server doesn't have this workout: give it to it.
        case register
        /// Same workout, with edits here: send them over the server's version.
        case resend
        /// The server holds a different workout. Keep this one on the phone.
        case keepOnPhone
        /// Over on this phone, but the server never heard: end it there too.
        case endRemote
    }

    /// Identifies a workout by its template and start. Also the completion's
    /// idempotency key, and the key the Watch's workout carries.
    static func key(_ s: ActiveSession) -> String {
        "complete:\(s.templateId):\(Int(((s.startedAt ?? .distantPast).timeIntervalSince1970 * 1000).rounded()))"
    }

    static func same(_ a: ActiveSession, _ b: ActiveSession) -> Bool {
        a.templateId == b.templateId
            && abs((a.startedAt ?? .distantPast).timeIntervalSince(b.startedAt ?? .distantPast)) <= 1
    }

    /// - Parameters:
    ///   - finishing: keys of finished workouts still waiting to upload.
    ///   - closed: keys of workouts finished or discarded here.
    static func decide(local: Local?, remote: ActiveSession?, finishing: Set<String>, closed: Set<String>) -> Decision {
        if let remote, local.map({ !same($0.session, remote) }) ?? true {
            // Its completion is queued; uploading that ends it on the server.
            if finishing.contains(key(remote)) { return local.map { unsent($0) ? .keepOnPhone : .nothing } ?? .nothing }
            if closed.contains(key(remote)) { return .endRemote }
        }
        switch (local, remote) {
        case (nil, nil): return .nothing
        case (nil, _?): return .adoptRemote
        case (let l?, nil): return unsent(l) ? .register : .dropLocal
        case (let l?, let r?):
            guard same(l.session, r) else { return unsent(l) ? .keepOnPhone : .adoptRemote }
            if unsent(l) { return .resend }
            return (r.version ?? 0) > (l.session.version ?? 0) ? .adoptRemote : .nothing
        }
    }

    private static func unsent(_ l: Local) -> Bool { l.dirty || !l.registered }
}
