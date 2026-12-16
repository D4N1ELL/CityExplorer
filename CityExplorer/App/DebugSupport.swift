#if DEBUG
import Foundation

/// Debug-only helpers driven by launch arguments, for demos and screenshots:
///
/// - `-seedDemo` imports a month of generated walks through Chișinău's
///   districts (through the normal import pipeline) the first time it runs.
/// - `-startTab map|cities|stats|settings` and `-startRoute city:<name>|achievements|mapThemes|dataPrivacy`
///   open a screen directly.
/// - `-skipOnboarding` marks onboarding as done.
enum DebugSupport {
    static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    static var startTab: AppTab? {
        switch value(after: "-startTab") {
        case "map": .map
        case "cities": .cities
        case "stats": .stats
        case "settings": .settings
        default: nil
        }
    }

    static var startRoute: (Route, AppTab)? {
        guard let raw = value(after: "-startRoute") else { return nil }
        if raw.hasPrefix("city:") { return (.city(String(raw.dropFirst(5))), .cities) }
        switch raw {
        case "achievements": return (.achievements, .stats)
        case "mapThemes": return (.mapThemes, .settings)
        case "dataPrivacy": return (.dataPrivacy, .settings)
        default: return nil
        }
    }

    @MainActor
    static func prepare(_ container: AppContainer) async {
        if arguments.contains("-skipOnboarding") { container.settings.onboardingCompleted = true }
        guard arguments.contains("-seedDemo"), ((try? await container.tileRepository.tileCount()) ?? 0) == 0 else { return }
        let samples = demoWalks()
        _ = try? await container.historyImporter.importSamples(samples)
        await container.regionResolver.resolvePending()
        await container.reloadFog()
    }

    /// Walks on most of the last 30 days, mostly in Centru and Buiucani.
    static func demoWalks(now: Date = .now) -> [LocationSample] {
        var rng = SeededGenerator(seed: 42)
        let starts: [(Coordinate, Double)] = [
            (Coordinate(latitude: 47.0245, longitude: 28.8323), 5),   // Centru
            (Coordinate(latitude: 47.0280, longitude: 28.8100), 3),   // Buiucani
            (Coordinate(latitude: 46.9900, longitude: 28.8560), 2),   // Botanica
            (Coordinate(latitude: 47.0450, longitude: 28.8600), 2),   // Râșcani
            (Coordinate(latitude: 47.0400, longitude: 28.8900), 1),   // Ciocana
        ]
        let totalWeight = starts.reduce(0) { $0 + $1.1 }
        var samples: [LocationSample] = []
        let calendar = Calendar.current
        for dayOffset in (0...30).reversed() {
            if dayOffset > 9, rng.nextDouble() < 0.35 { continue }   // keeps a 9-day streak at the end
            var pick = rng.nextDouble() * totalWeight
            var start = starts[0].0
            for (coordinate, weight) in starts {
                pick -= weight
                if pick <= 0 { start = coordinate; break }
            }
            guard let day = calendar.date(byAdding: .day, value: -dayOffset, to: calendar.startOfDay(for: now)),
                  var time = calendar.date(bySettingHour: 17, minute: Int(rng.nextDouble() * 50), second: 0, of: day) else { continue }
            var position = start.offset(meters: rng.nextDouble() * 600, bearing: rng.nextDouble() * 360)
            var bearing = rng.nextDouble() * 360
            let steps = 120 + Int(rng.nextDouble() * 160)
            for _ in 0..<steps {
                bearing += (rng.nextDouble() - 0.5) * 50
                position = position.offset(meters: 14, bearing: bearing)
                time = time.addingTimeInterval(11)
                if dayOffset == 0, time > now { break }
                samples.append(LocationSample(coordinate: position, horizontalAccuracy: 6, speed: 1.3, timestamp: time))
            }
        }
        // One walk each in Bălți and Iași, so other cities appear in Cities.
        for (centre, daysAgo) in [(Coordinate(latitude: 47.7617, longitude: 27.9289), 12), (Coordinate(latitude: 47.1585, longitude: 27.6014), 20)] {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now)),
                  var time = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: day) else { continue }
            var position = centre
            var bearing = rng.nextDouble() * 360
            for _ in 0..<220 {
                bearing += (rng.nextDouble() - 0.5) * 50
                position = position.offset(meters: 14, bearing: bearing)
                time = time.addingTimeInterval(11)
                samples.append(LocationSample(coordinate: position, horizontalAccuracy: 6, speed: 1.3, timestamp: time))
            }
        }
        return samples
    }
}

private extension Coordinate {
    func offset(meters: Double, bearing: Double) -> Coordinate {
        let rad = bearing * .pi / 180
        return Coordinate(latitude: latitude + meters * cos(rad) / 111_320,
                          longitude: longitude + meters * sin(rad) / (111_320 * cos(latitude * .pi / 180)))
    }
}

private struct SeededGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func nextDouble() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }
}
#endif
