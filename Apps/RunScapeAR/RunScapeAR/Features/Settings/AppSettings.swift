import Foundation
import Observation
import Platform

/// The runner's preferences, kept on the phone (UserDefaults). No account, nothing leaves the device.
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    var pace: PaceSettings {
        didSet { save(pace, key: Keys.pace) }
    }

    /// Summit, low point and climb-top elevations above the route, plus contour numbers.
    var showsElevationLabels: Bool {
        didSet { defaults.set(showsElevationLabels, forKey: Keys.labels) }
    }

    /// Sentinel-2 imagery on the 3D terrain instead of the topographic shading.
    var showsSatelliteOnTerrain: Bool {
        didSet { defaults.set(showsSatelliteOnTerrain, forKey: Keys.satellite) }
    }

    /// When the pace was last learned from Apple Health, and from how many runs.
    var learnedFrom: LearnedPace? {
        didSet { save(learnedFrom, key: Keys.learned) }
    }

    struct LearnedPace: Codable, Equatable {
        let date: Date
        let runs: Int
    }

    private enum Keys {
        static let pace = "settings.pace"
        static let labels = "settings.elevationLabels"
        static let satellite = "settings.satelliteOnTerrain"
        static let learned = "settings.learnedFrom"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        pace = Self.load(PaceSettings.self, key: Keys.pace, from: defaults) ?? PaceSettings()
        showsElevationLabels = defaults.object(forKey: Keys.labels) as? Bool ?? true
        showsSatelliteOnTerrain = defaults.bool(forKey: Keys.satellite)
        learnedFrom = Self.load(LearnedPace.self, key: Keys.learned, from: defaults)
    }

    private func save(_ value: some Encodable, key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, key: String, from defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}

extension PaceModel {
    var title: String {
        switch self {
        case .effortKilometres: "Effort distance"
        case .tobler: "Hiking speed (Tobler)"
        case .learned: "Learned from my runs"
        }
    }

    var explanation: String {
        switch self {
        case .effortKilometres:
            "Every 100 m of climbing counts as 1 km on the flat (the ITRA rule), at your flat pace."
        case .tobler:
            "Slows you down by slope: steep climbs and steep descents take longer, gentle downhills are fastest."
        case .learned:
            "Your pace per effort kilometre from your recent runs in Apple Health."
        }
    }
}

extension CourseFormat {
    /// "1 h 52 min", "48 min".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let hours = minutes / 60
        return hours > 0 ? "\(hours) h \(String(format: "%02d", minutes % 60)) min" : "\(minutes) min"
    }

    /// "6:00 /km" or "9:39 /mi" from seconds per kilometre.
    static func pace(_ secondsPerKilometre: TimeInterval) -> String {
        let seconds = Int((usesMetric ? secondsPerKilometre : secondsPerKilometre * 1.609_344).rounded())
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60)) /\(axisUnit)"
    }

    /// Callout text: "Summit · 1,909 m", "Climb 2 · 1,450 m".
    static func callout(_ callout: ElevationCallout) -> String {
        let height = elevation(callout.elevation)
        return switch callout.kind {
        case .summit: "▲ \(height)"
        case .lowPoint: "▼ \(height)"
        case let .climbTop(number): "Climb \(number) · \(height)"
        }
    }
}
