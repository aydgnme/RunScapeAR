import Foundation

/// Where a course's elevation numbers come from. Always shown to the user (D6).
public enum ElevationSource: Sendable, Equatable {
    /// Validated, smoothed elevation from the GPX file.
    case gpx
    /// Sampled from the terrain elevation model because the file's elevation was missing or unusable.
    case terrain
}

/// Supplies terrain-model elevations for coordinates (the DEM fallback). Implemented in M2/M4.
/// Return nil for a coordinate the model does not cover; throw for transient failures (e.g. offline).
public protocol ElevationProvider: Sendable {
    func elevations(for coordinates: [Coordinate]) async throws -> [Double?]
}

/// Removes impossible values and isolated single-sample spikes. Never invents values: rejected
/// samples become nil. A real step in the terrain (several samples at the new level) is kept.
struct ElevationValidator {
    let thresholds: AnalysisThresholds

    private struct Point {
        let elevation: Double
        let distance: Double
    }

    func clean(_ samples: [CourseSample]) -> [Double?] {
        let ranged = samples.map { sample in
            sample.elevation.flatMap { thresholds.elevationRange.contains($0) ? $0 : nil }
        }
        let valid = ranged.indices.compactMap { index in
            ranged[index].map { (index, Point(elevation: $0, distance: samples[index].distance)) }
        }
        let points = valid.map(\.1)
        var result = ranged
        for position in points.indices where isSpike(at: position, in: points) {
            result[valid[position].0] = nil
        }
        return result
    }

    /// Interior: steep jump away from both neighbours, in the same direction.
    /// End point: steep jump away from its neighbour while that neighbour agrees with the next one.
    private func isSpike(at position: Int, in points: [Point]) -> Bool {
        let point = points[position]
        let previous = position > 0 ? points[position - 1] : nil
        let next = position + 1 < points.count ? points[position + 1] : nil
        switch (previous, next) {
        case let (.some(before), .some(after)):
            let sameSide = (point.elevation - before.elevation) * (point.elevation - after.elevation) > 0
            return sameSide && isJump(point, from: before) && isJump(point, from: after)
        case let (.none, .some(after)):
            let confirm = position + 2 < points.count ? points[position + 2] : nil
            return isJump(point, from: after) && confirm.map { !isJump(after, from: $0) } == true
        case let (.some(before), .none):
            let confirm = position >= 2 ? points[position - 2] : nil
            return isJump(point, from: before) && confirm.map { !isJump(before, from: $0) } == true
        case (.none, .none):
            return false
        }
    }

    private func isJump(_ point: Point, from other: Point) -> Bool {
        let jump = abs(point.elevation - other.elevation)
        let horizontal = max(abs(point.distance - other.distance), 1)
        return jump >= thresholds.spikeMinimumJump && jump / horizontal * 100 > thresholds.spikeGradient
    }

    func isUsable(_ cleaned: [Double?]) -> Bool {
        guard !cleaned.isEmpty else { return false }
        let usable = cleaned.lazy.filter { $0 != nil }.count
        return Double(usable) / Double(cleaned.count) >= thresholds.minimumUsableElevationShare
    }
}

/// The single processed elevation series behind every number the user sees (D6): gain, loss,
/// min/max, gradients, climbs and the chart. Evenly resampled along distance.
public struct ElevationProfile: Sendable, Equatable {
    public let source: ElevationSource
    /// Distance from the start in metres, every `resampleSpacing`, last value = course length.
    public let distances: [Double]
    /// Elevation in metres at each distance.
    public let elevations: [Double]
    /// Total ascent with the deadband applied, metres.
    public let gain: Double
    /// Total descent with the deadband applied, metres (positive).
    public let loss: Double
    public let minimum: Double
    public let maximum: Double

    public var length: Double {
        distances.last ?? 0
    }

    /// Linear interpolation at any distance along the course (clamped to the ends).
    public func elevation(atDistance distance: Double) -> Double {
        Resampler.interpolate(xs: distances, ys: elevations, at: [distance])[0]
    }
}

struct ProfileBuilder {
    let thresholds: AnalysisThresholds

    /// - Parameters:
    ///   - distances: cumulative distance of every full-resolution sample.
    ///   - elevations: cleaned elevation per sample; nil gaps are bridged by interpolation.
    func build(distances: [Double], elevations: [Double?], source: ElevationSource) -> ElevationProfile? {
        let known = zip(distances, elevations).compactMap { distance, elevation in
            elevation.map { (distance, $0) }
        }
        guard known.count >= 2, let total = distances.last, total > 0 else { return nil }
        let grid = Array(stride(from: 0, to: total, by: thresholds.resampleSpacing)) + [total]
        let resampled = Resampler.interpolate(xs: known.map(\.0), ys: known.map(\.1), at: grid)
        let (gain, loss) = Self.deadbandGainLoss(resampled, deadband: thresholds.gainDeadband)
        return ElevationProfile(
            source: source,
            distances: grid,
            elevations: resampled,
            gain: gain,
            loss: loss,
            minimum: resampled.min() ?? 0,
            maximum: resampled.max() ?? 0
        )
    }

    /// Hysteresis: a change counts only once it exceeds the deadband from the last counted level.
    static func deadbandGainLoss(_ values: [Double], deadband: Double) -> (gain: Double, loss: Double) {
        guard var level = values.first else { return (0, 0) }
        var gain = 0.0
        var loss = 0.0
        for value in values.dropFirst() {
            if value - level >= deadband {
                gain += value - level
                level = value
            } else if level - value >= deadband {
                loss += level - value
                level = value
            }
        }
        return (gain, loss)
    }
}

enum Resampler {
    /// Piecewise-linear interpolation. `xs` must be non-decreasing; queries are clamped to the ends.
    static func interpolate(xs: [Double], ys: [Double], at queries: [Double]) -> [Double] {
        guard let firstX = xs.first, let lastX = xs.last else { return queries.map { _ in 0 } }
        return queries.map { query in
            if query <= firstX {
                return ys[0]
            }
            if query >= lastX {
                return ys[ys.count - 1]
            }
            let upper = firstIndex(in: xs, greaterThan: query)
            let lower = upper - 1
            let span = xs[upper] - xs[lower]
            guard span > 0 else { return ys[upper] }
            let fraction = (query - xs[lower]) / span
            return ys[lower] + (ys[upper] - ys[lower]) * fraction
        }
    }

    /// Binary search for the first index whose value is > `value`.
    static func firstIndex(in sorted: [Double], greaterThan value: Double) -> Int {
        var low = 0
        var high = sorted.count
        while low < high {
            let middle = (low + high) / 2
            if sorted[middle] > value {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}
