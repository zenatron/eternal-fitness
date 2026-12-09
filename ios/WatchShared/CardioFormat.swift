import Foundation

/// Distance, pace and climb as both apps write them: "5.02 km",
/// "5'14\" /km", "24.3 mph", "1'52\" /100m", "+42 m".
nonisolated enum CardioFormat {
    static func distance(_ meters: Double, metric: Bool, swim: Bool = false) -> String {
        if swim {
            let value = metric ? meters : meters / 0.9144
            return "\(Int(value.rounded())) \(metric ? "m" : "yd")"
        }
        let value = metric ? meters / 1000 : meters / 1609.344
        return value.formatted(.number.precision(.fractionLength(2))) + (metric ? " km" : " mi")
    }

    /// The pace for an activity, from meters a second.
    static func pace(_ speed: Double?, style: WatchActivity.Pace?, metric: Bool) -> String? {
        guard let speed, speed > 0.2, let style else { return nil }
        switch style {
        case .perDistance:
            return clock(metric ? 1000 / speed : 1609.344 / speed) + (metric ? " /km" : " /mi")
        case .speed:
            let value = metric ? speed * 3.6 : speed * 2.236_936
            return value.formatted(.number.precision(.fractionLength(1))) + (metric ? " km/h" : " mph")
        case .per100:
            return clock((metric ? 100 : 91.44) / speed) + (metric ? " /100m" : " /100yd")
        case .per500:
            return clock(500 / speed) + " /500m"
        }
    }

    static func climb(_ meters: Double, metric: Bool) -> String {
        metric ? "+\(Int(meters.rounded())) m" : "+\(Int((meters * 3.280_84).rounded())) ft"
    }

    /// 5'14" for a pace.
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds < 3600 else { return "--" }
        let s = Int(seconds.rounded())
        return "\(s / 60)'\(String(format: "%02d", s % 60))\""
    }

    /// 12:05 or 1:02:05 for a running time.
    static func elapsed(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}
