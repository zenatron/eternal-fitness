import Foundation

/// What the home-screen and Lock Screen widgets show, written by the app to
/// the shared App Group whenever Today loads. The widget extension has no
/// credential and makes no network calls; it reads this and works out from
/// the forge's half-life how far the heat has fallen since.
nonisolated struct WidgetSnapshot: Codable, Sendable {
    /// Days lit as of `heatAt`.
    var streak: Int
    var heat: Double
    var heatAt: Date
    var coolsAt: Date?
    /// The best-recovered template and how ready its muscles are, 0…1.
    var suggestion: String?
    var readiness: Double?

    static let appGroup = "group.com.eternalfitness.app"
    /// Must match FORGE.halfLifeHours on the server (lib/workout/completion.ts).
    static let halfLife: TimeInterval = 52 * 3600

    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "widget.json")
    }

    static func load() -> WidgetSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        guard let url = Self.fileURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        try? encoder.encode(self).write(to: url, options: .atomic)
    }

    static func remove() {
        if let url = fileURL { try? FileManager.default.removeItem(at: url) }
    }

    func heat(at date: Date) -> Double {
        heat * pow(0.5, max(0, date.timeIntervalSince(heatAt)) / Self.halfLife)
    }

    func isLit(at date: Date) -> Bool { coolsAt.map { date < $0 } ?? false }

    /// Days lit at `date`: the run keeps counting calendar days while lit.
    func streak(at date: Date, calendar: Calendar = .current) -> Int {
        guard isLit(at: date) else { return 0 }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: heatAt), to: calendar.startOfDay(for: date)).day ?? 0
        return streak + max(0, days)
    }
}
