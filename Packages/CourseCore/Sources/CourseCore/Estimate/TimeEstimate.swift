import Foundation

/// How moving time is estimated. The runner picks one in Settings; every model is explained there.
public enum PaceModel: String, Codable, CaseIterable, Sendable {
    /// ITRA effort: every 100 m of climbing counts as 1 km on the flat. Time = effort-km × flat pace.
    case effortKilometres
    /// Tobler's hiking function, scaled so flat ground takes exactly the runner's flat pace.
    case tobler
    /// Pace per effort-km learned from the runner's own recent runs (Apple Health).
    case learned
}

public struct PaceSettings: Codable, Sendable, Equatable {
    public var model: PaceModel
    /// Seconds per kilometre on flat ground.
    public var flatPace: TimeInterval
    /// Seconds per effort-km measured from past runs; nil until learned.
    public var learnedPace: TimeInterval?

    public init(model: PaceModel = .effortKilometres, flatPace: TimeInterval = 360, learnedPace: TimeInterval? = nil) {
        self.model = model
        self.flatPace = flatPace
        self.learnedPace = learnedPace
    }

    public static let paceRange: ClosedRange<TimeInterval> = 150 ... 1200
}

/// Moving-time estimate over a processed elevation profile. Never applied to visual heights.
public struct TimeEstimator: Sendable {
    public let settings: PaceSettings

    public init(settings: PaceSettings) {
        self.settings = settings
    }

    /// Effort-km between two distances: kilometres plus climbing / 100 m (ITRA).
    public static func effortKilometres(on profile: ElevationProfile, from start: Double, to end: Double) -> Double {
        var effort = 0.0
        forEachStep(on: profile, from: start, to: end) { length, rise in
            effort += length / 1000 + max(rise, 0) / 100
        }
        return effort
    }

    /// Seconds from `start` to `end` metres along the course.
    public func time(on profile: ElevationProfile, from start: Double = 0, to end: Double? = nil) -> TimeInterval {
        let end = end ?? profile.length
        guard end > start else { return 0 }
        switch settings.model {
        case .effortKilometres:
            return Self.effortKilometres(on: profile, from: start, to: end) * settings.flatPace
        case .learned:
            let pace = settings.learnedPace ?? settings.flatPace
            return Self.effortKilometres(on: profile, from: start, to: end) * pace
        case .tobler:
            var seconds = 0.0
            Self.forEachStep(on: profile, from: start, to: end) { length, rise in
                seconds += length / 1000 * settings.flatPace * Self.toblerSlowdown(slope: rise / length)
            }
            return seconds
        }
    }

    /// How many times slower than the flat a slope is: 6·e^(−3.5·|s+0.05|) km/h, relative to s = 0.
    static func toblerSlowdown(slope: Double) -> Double {
        guard slope.isFinite else { return 1 }
        let speed = { (value: Double) in 6 * exp(-3.5 * abs(value + 0.05)) }
        return speed(0) / speed(slope)
    }

    /// Walks the resampled profile between two distances, calling `step(length, rise)`.
    private static func forEachStep(
        on profile: ElevationProfile,
        from start: Double,
        to end: Double,
        _ step: (_ length: Double, _ rise: Double) -> Void
    ) {
        let distances = profile.distances
        guard distances.count >= 2 else { return }
        let lower = max(start, 0)
        let upper = min(end, profile.length)
        guard upper > lower else { return }
        var previousDistance = lower
        var previousElevation = profile.elevation(atDistance: lower)
        for distance in distances where distance > lower && distance < upper {
            let elevation = profile.elevation(atDistance: distance)
            step(distance - previousDistance, elevation - previousElevation)
            previousDistance = distance
            previousElevation = elevation
        }
        let last = profile.elevation(atDistance: upper)
        if upper > previousDistance {
            step(upper - previousDistance, last - previousElevation)
        }
    }

    /// Learned pace from past runs: total time ÷ total effort-km. Needs at least 3 runs of 3 km.
    public static func learnedPace(from runs: [PastRun]) -> TimeInterval? {
        let usable = runs.filter { $0.distance >= 3000 && $0.duration > 0 }
        guard usable.count >= 3 else { return nil }
        let effort = usable.reduce(0) { $0 + $1.distance / 1000 + $1.ascent / 100 }
        let time = usable.reduce(0) { $0 + $1.duration }
        guard effort > 0 else { return nil }
        let pace = time / effort
        return PaceSettings.paceRange.contains(pace) ? pace : nil
    }
}

/// One finished run, as read from Apple Health.
public struct PastRun: Sendable, Equatable {
    public let distance: Double
    public let ascent: Double
    public let duration: TimeInterval

    public init(distance: Double, ascent: Double, duration: TimeInterval) {
        self.distance = distance
        self.ascent = ascent
        self.duration = duration
    }
}

/// The numbers on the course info card, all from the processed profile (D6).
public struct CourseInsights: Sendable, Equatable {
    public struct Point: Sendable, Equatable {
        public let distance: Double
        public let elevation: Double
    }

    public let summit: Point
    public let lowPoint: Point
    public let gain: Double
    public let loss: Double
    /// Metres of the course that go downhill (any negative step).
    public let downhillDistance: Double
    /// Steepest sustained gradient of any climb, percent.
    public let steepestClimb: Double?
    /// Steepest sustained gradient of any descent, percent.
    public let steepestDescent: Double?
    public let timeToSummit: TimeInterval
    public let totalTime: TimeInterval

    public init?(course: Course, settings: PaceSettings) {
        guard let profile = course.profile, let top = profile.elevations.indices.max(by: {
            profile.elevations[$0] < profile.elevations[$1]
        }), let bottom = profile.elevations.indices.min(by: {
            profile.elevations[$0] < profile.elevations[$1]
        }) else { return nil }
        summit = Point(distance: profile.distances[top], elevation: profile.elevations[top])
        lowPoint = Point(distance: profile.distances[bottom], elevation: profile.elevations[bottom])
        gain = profile.gain
        loss = profile.loss
        downhillDistance = zip(profile.distances.indices.dropFirst(), profile.distances.indices).reduce(0) {
            profile.elevations[$1.0] < profile.elevations[$1.1]
                ? $0 + profile.distances[$1.0] - profile.distances[$1.1] : $0
        }
        steepestClimb = course.climbs.map(\.maximumSustainedGradient).max()
        steepestDescent = course.descents.map(\.maximumSustainedGradient).max()
        let estimator = TimeEstimator(settings: settings)
        timeToSummit = estimator.time(on: profile, from: 0, to: summit.distance)
        totalTime = estimator.time(on: profile)
    }
}

/// Elevation callouts on the 3D course: the summit, the low point and the top of each key climb.
public struct ElevationCallout: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case summit
        case lowPoint
        case climbTop(number: Int)
    }

    public let kind: Kind
    public let distance: Double
    public let elevation: Double

    /// Summit first, never two callouts within `spacing` metres of each other.
    public static func callouts(for course: Course, spacing: Double = 400) -> [ElevationCallout] {
        guard let insights = CourseInsights(course: course, settings: PaceSettings()) else { return [] }
        var result = [ElevationCallout(
            kind: .summit,
            distance: insights.summit.distance,
            elevation: insights.summit.elevation
        )]
        let tops = course.keyClimbs.sorted { $0.number < $1.number }.map {
            ElevationCallout(kind: .climbTop(number: $0.number), distance: $0.endDistance, elevation: $0.endElevation)
        }
        let low = ElevationCallout(
            kind: .lowPoint,
            distance: insights.lowPoint.distance,
            elevation: insights.lowPoint.elevation
        )
        for candidate in tops + [low] where result.allSatisfy({ abs($0.distance - candidate.distance) >= spacing }) {
            result.append(candidate)
        }
        return result
    }
}
