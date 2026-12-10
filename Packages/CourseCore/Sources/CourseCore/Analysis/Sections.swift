import Foundation

/// A climb, descent or notable section of a course, measured on the processed profile.
public struct CourseSection: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case climb
        case descent
        case notableClimb
        case notableDescent

        var isDescending: Bool {
            self == .descent || self == .notableDescent
        }
    }

    public let kind: Kind
    /// "Climb N": 1-based, in route order within its kind (D10).
    public let number: Int
    public let startDistance: Double
    public let endDistance: Double
    public let startElevation: Double
    public let endElevation: Double
    /// Metres climbed (climbs) or descended (descents); always positive.
    public let elevationChange: Double
    /// Average gradient in percent; always positive (direction is in `kind`).
    public let averageGradient: Double
    /// Steepest average gradient over `sustainedGradientWindow`, percent, positive.
    public let maximumSustainedGradient: Double
    /// Ranking score: change × average gradient. A prioritisation aid, not an effort model.
    public let score: Double

    public var id: String {
        "\(kind)-\(number)"
    }

    public var length: Double {
        endDistance - startDistance
    }
}

struct SectionDetector {
    let thresholds: AnalysisThresholds

    struct Requirements {
        let minimumChange: Double
        let minimumGradient: Double
        let minimumLength: Double
    }

    var climbRequirements: Requirements {
        Requirements(
            minimumChange: thresholds.climbMinimumGain,
            minimumGradient: thresholds.climbMinimumAverageGradient,
            minimumLength: 0
        )
    }

    var notableRequirements: Requirements {
        Requirements(
            minimumChange: thresholds.notableMinimumGain,
            minimumGradient: thresholds.notableMinimumAverageGradient,
            minimumLength: thresholds.notableMinimumLength
        )
    }

    func sections(_ kind: CourseSection.Kind, in profile: ElevationProfile, requiring rules: Requirements)
        -> [CourseSection]
    {
        let values = kind.isDescending ? profile.elevations.map { -$0 } : profile.elevations
        let accepted = rises(in: values).compactMap { range in
            measure(range, values: values, profile: profile, rules: rules)
        }
        return accepted.enumerated().map { offset, measured in
            CourseSection(
                kind: kind,
                number: offset + 1,
                startDistance: profile.distances[measured.range.lowerBound],
                endDistance: profile.distances[measured.range.upperBound],
                startElevation: profile.elevations[measured.range.lowerBound],
                endElevation: profile.elevations[measured.range.upperBound],
                elevationChange: measured.change,
                averageGradient: measured.gradient,
                maximumSustainedGradient: measured.sustained,
                score: measured.change * measured.gradient
            )
        }
    }

    /// Index ranges from a low point to the following high point, where drops smaller than the
    /// dip tolerance do not end the rise. Ranges are in route order and never overlap.
    func rises(in values: [Double]) -> [ClosedRange<Int>] {
        guard values.count >= 2 else { return [] }
        var ranges: [ClosedRange<Int>] = []
        var low = 0
        var peak = 0
        for index in 1 ..< values.count {
            let value = values[index]
            if value > values[peak] {
                peak = index
            } else if values[peak] - value >= thresholds.dipMergeTolerance {
                if peak > low {
                    ranges.append(low ... peak)
                }
                low = index
                peak = index
            } else if value < values[low] || (peak == low && value == values[low]) {
                // Before any rise, follow flat ground forward so a climb starts where it starts.
                low = index
                peak = index
            }
        }
        if peak > low {
            ranges.append(low ... peak)
        }
        return ranges
    }

    private struct Measured {
        let range: ClosedRange<Int>
        let change: Double
        let gradient: Double
        let sustained: Double
    }

    private func measure(
        _ range: ClosedRange<Int>, values: [Double], profile: ElevationProfile, rules: Requirements
    ) -> Measured? {
        let length = profile.distances[range.upperBound] - profile.distances[range.lowerBound]
        guard length > 0 else { return nil }
        let change = values[range.upperBound] - values[range.lowerBound]
        let gradient = change / length * 100
        guard change >= rules.minimumChange, gradient >= rules.minimumGradient, length >= rules.minimumLength
        else { return nil }
        let sustained = sustainedGradient(range, values: values, distances: profile.distances) ?? gradient
        return Measured(range: range, change: change, gradient: gradient, sustained: max(sustained, gradient))
    }

    /// Steepest average gradient over any stretch of at least the window length inside `range`.
    /// Nil when the range is shorter than the window (the section average is used instead).
    func sustainedGradient(_ range: ClosedRange<Int>, values: [Double], distances: [Double]) -> Double? {
        let window = thresholds.sustainedGradientWindow
        var best: Double?
        var end = range.lowerBound
        for start in range {
            while end <= range.upperBound, distances[end] - distances[start] < window {
                end += 1
            }
            guard end <= range.upperBound else { break }
            let gradient = (values[end] - values[start]) / (distances[end] - distances[start]) * 100
            best = max(best ?? gradient, gradient)
        }
        return best
    }
}
