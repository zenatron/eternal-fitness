import Foundation

/// Display formatting, following the web app's copy rules: a set is written
/// weight first ("135 lbs × 10"), units are "lbs"/"kg", big volumes shorten.
enum Format {
    static func unit(_ metric: Bool) -> String { metric ? "kg" : "lbs" }

    static func number(_ value: Double, maxFraction: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...maxFraction)))
    }

    static func weight(_ value: Double, metric: Bool) -> String {
        "\(number(value)) \(unit(metric))"
    }

    static func set(weight: Double?, reps: Int?, metric: Bool) -> String {
        switch (weight, reps) {
        case let (w?, r?) where w > 0: "\(Format.weight(w, metric: metric)) × \(r)"
        case let (_, r?): Format.count(r, "rep")
        case let (w?, nil): Format.weight(w, metric: metric)
        default: "—"
        }
    }

    static func volume(_ value: Double, metric: Bool) -> String {
        let u = unit(metric)
        switch value {
        case 1_000_000...: return "\(number(value / 1_000_000))M \(u)"
        case 10_000...: return "\(number(value / 1_000))k \(u)"
        default: return "\(number(value, maxFraction: 0)) \(u)"
        }
    }

    /// Compact figure without a unit, for tiles: 14.2k.
    static func compact(_ value: Double) -> String {
        // Lowercase to match Format.volume ("20.8k lbs") wherever the two sit side by side.
        value.formatted(.number.notation(.compactName).precision(.fractionLength(0...1))).lowercased()
    }

    /// A volume as a big figure, unit in its label: whole up to 10k ("4,050"),
    /// shortened past it ("14.2k"), the same cut-off `volume` uses in running text.
    static func volumeFigure(_ value: Double) -> String {
        value < 10_000 ? number(value, maxFraction: 0) : compact(value)
    }

    static func duration(seconds: Double) -> String {
        let s = Int(seconds.rounded())
        let h = s / 3600, m = (s % 3600) / 60
        if h > 0 { return m > 0 ? "\(h) h \(m) min" : "\(h) h" }
        // Short efforts step in 30 s, so a 1:30 plank must not read "1 min";
        // past ten minutes the seconds are noise.
        let sec = s % 60
        if m > 0 { return m < 10 && sec > 0 ? "\(m) min \(sec) s" : "\(m) min" }
        return "\(s) s"
    }

    static func clock(seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static func distance(meters: Double, metric: Bool) -> String {
        metric ? "\(number(meters / 1000, maxFraction: 2)) km" : "\(number(meters / 1609.344, maxFraction: 2)) mi"
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "" }
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: .now)).day ?? 0
        if days < 7 { return date.formatted(.dateTime.weekday(.wide)) }
        if cal.isDate(date, equalTo: .now, toGranularity: .year) { return date.formatted(.dateTime.month(.abbreviated).day()) }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "1 set", "6 sets". English-only, like the rest of the app's copy.
    static func count(_ n: Int, _ noun: String) -> String {
        "\(n.formatted()) \(n == 1 ? noun : noun + "s")"
    }

    static func percent(_ fraction: Double, signed: Bool = true) -> String {
        let p = (fraction * 100).rounded()
        // A true minus sign, not a hyphen, so it lines up with "+" in compressed figures.
        let sign = p < 0 ? "\u{2212}" : (signed && p > 0 ? "+" : "")
        return sign + "\(Int(abs(p)))%"
    }

    /// Server day keys are "yyyy-MM-dd" in the person's own time zone.
    /// A server day key, "2026-12-03", as local midnight. Monthly buckets come as
    /// "2026-12" and mean the first of the month; rejecting them put every month
    /// of a 1Y or All chart on today, stacked into one bar.
    static func day(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 || parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts.count == 3 ? parts[2] : 1))
    }

    static func prType(_ type: String) -> String {
        switch type {
        case "weight", "maxWeight": "Heaviest"
        case "volume", "maxVolume": "Most volume"
        case "oneRepMax", "maxOneRepMax": "Est. 1RM"
        case "duration", "maxDuration": "Longest"
        case "distance", "maxDistance": "Farthest"
        default: type.capitalized
        }
    }
}
