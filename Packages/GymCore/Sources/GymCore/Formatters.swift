import Foundation

public enum Fmt {
    private static let number: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = 0
        f.locale = Locale(identifier: "en_US")
        return f
    }()

    /// 90 -> "90", 92.5 -> "92.5", 9340 -> "9,340" (no trailing ".0").
    public static func weight(_ value: Double) -> String { number.string(from: NSNumber(value: value)) ?? "\(value)" }

    /// "90 lb x 9"; reps only -> "9 reps"; weight only -> "90 lb".
    public static func set(weight: Double?, reps: Int?) -> String {
        switch (weight, reps) {
        case let (w?, r?): "\(Fmt.weight(w)) lb x \(r)"
        case let (nil, r?): "\(r) reps"
        case let (w?, nil): "\(Fmt.weight(w)) lb"
        default: "-"
        }
    }

    /// Countdown / rest style: 100 -> "1:40", 3725 -> "1:02:05".
    public static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Workout length style: 45 -> "45s", 720 -> "12m", 3900 -> "1h 5m", 3600 -> "1h".
    public static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s < 60 { return "\(s)s" }
        let h = s / 3600, m = s / 60 % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// Last-performed style: "Just now", "12 minutes ago", "3 hours ago", "7 days ago"; beyond 30 days a date ("Nov 3, 2026").
    public static func relative(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        func plural(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s") ago" }
        if seconds < 60 { return "Just now" }
        if seconds < 3600 { return plural(Int(seconds / 60), "minute") }
        if seconds < 86400 { return plural(Int(seconds / 3600), "hour") }
        let days = Int(seconds / 86400)
        if days <= 30 { return plural(days, "day") }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.setLocalizedDateFormatFromTemplate("MMMdyyyy")
        return f.string(from: date)
    }

    /// 1342 -> "1,342nd", 11 -> "11th", 23 -> "23rd".
    public static func ordinal(_ n: Int) -> String {
        let suffix: String
        switch (n % 100, n % 10) {
        case (11...13, _): suffix = "th"
        case (_, 1): suffix = "st"
        case (_, 2): suffix = "nd"
        case (_, 3): suffix = "rd"
        default: suffix = "th"
        }
        return weight(Double(n)) + suffix
    }

    /// Strong CSV duration ("8m", "1h 5m", "45s", "1h") -> seconds. Unknown tokens are ignored.
    public static func parseStrongDuration(_ text: String) -> TimeInterval {
        var total: TimeInterval = 0
        for token in text.split(separator: " ") {
            guard let unit = token.last, let value = Double(token.dropLast()) else { continue }
            switch unit {
            case "h": total += value * 3600
            case "m": total += value * 60
            case "s": total += value
            default: break
            }
        }
        return total
    }
}
