import Foundation

/// Display formatting shared by the screens, locale-aware (NFR-14).
enum Format {
    /// "12.4" for 0.124; one decimal below 10%, none above 10% for districts.
    static func percentNumber(_ fraction: Double?, decimals: Int? = nil) -> String {
        guard let fraction else { return "–" }
        let value = fraction * 100
        let digits = decimals ?? (value < 10 ? 1 : (value < 100 ? 1 : 0))
        if value > 0, value < 0.1 { return "<0.1" }
        return value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    static func count(_ n: Int) -> String { n.formatted(.number) }

    /// Area with unit: km² or mi².
    static func area(_ km2: Double, unit: DistanceUnit) -> (value: String, unit: String) {
        let value = unit == .metric ? km2 : km2 * 0.386_102
        let digits = value < 1 ? 2 : (value < 100 ? 1 : 0)
        return (value.formatted(.number.precision(.fractionLength(0...digits))), unit == .metric ? "km²" : "mi²")
    }

    static func areaText(_ km2: Double, unit: DistanceUnit) -> String {
        let a = area(km2, unit: unit)
        return "\(a.value) \(a.unit)"
    }

    /// "14 Mar 2026".
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// "Today, 19:31", "Yesterday, 08:02" or "14 Mar 2026".
    static func relativeDay(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let time = date.formatted(.dateTime.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "Today, \(time)") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return String(localized: "Yesterday, \(time)")
        }
        return day(date)
    }

    /// "Today" or "Aug 2026", for list rows.
    static func lastVisit(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "Today") }
        return date.formatted(.dateTime.month(.abbreviated).year())
    }

    static func time(_ date: Date) -> String { date.formatted(.dateTime.hour().minute()) }

    /// Applies automatic grammar agreement, e.g. "^[1 city](inflect: true)" → "1 city".
    static func inflected(_ resource: LocalizedStringResource) -> String {
        String(AttributedString(localized: resource).characters)
    }

    static func bytes(_ count: Int64) -> String { count.formatted(.byteCount(style: .file)) }
}
