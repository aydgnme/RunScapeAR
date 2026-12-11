import Foundation

/// A simplified polyline for drawing the route, with every vertex carrying its distance along
/// the full-resolution course. This is the distance map between the profile (analysis, full
/// resolution) and the 3D line (render, simplified): the profile marker and climb highlights look
/// positions up here, so they always land on the drawn line.
public struct RenderLine: Sendable, Equatable {
    public struct Vertex: Sendable, Equatable {
        public let coordinate: Coordinate
        /// Distance from the start along the full-resolution course, metres.
        public let distance: Double
    }

    public let vertices: [Vertex]
    /// Cached vertex distances for O(log n) lookups while scrubbing.
    private let distances: [Double]

    init(vertices: [Vertex]) {
        self.vertices = vertices
        distances = vertices.map(\.distance)
    }

    /// Index of the segment (vertex i → i+1) that contains `distance`, clamped to the line.
    public func segmentIndex(atDistance distance: Double) -> Int {
        guard vertices.count >= 2 else { return 0 }
        let upper = Resampler.firstIndex(in: distances, greaterThan: distance)
        return min(max(upper - 1, 0), vertices.count - 2)
    }

    /// Interpolated coordinate on the drawn line at a course distance (clamped to the ends).
    public func coordinate(atDistance distance: Double) -> Coordinate {
        guard let first = vertices.first, let last = vertices.last else {
            return Coordinate(latitude: 0, longitude: 0)
        }
        if distance <= first.distance {
            return first.coordinate
        }
        if distance >= last.distance {
            return last.coordinate
        }
        let index = segmentIndex(atDistance: distance)
        let start = vertices[index]
        let end = vertices[index + 1]
        let span = end.distance - start.distance
        let fraction = span > 0 ? (distance - start.distance) / span : 0
        let deltaLon = Geodesy.normalizedLongitudeDelta(end.coordinate.longitude - start.coordinate.longitude)
        return Coordinate(
            latitude: start.coordinate.latitude + (end.coordinate.latitude - start.coordinate.latitude) * fraction,
            longitude: start.coordinate.longitude + deltaLon * fraction
        )
    }
}

/// Douglas–Peucker on local planar metres. The tolerance doubles until the vertex cap is met;
/// the first and last samples are always kept.
struct LineSimplifier {
    let thresholds: AnalysisThresholds

    func simplify(_ samples: [CourseSample]) -> RenderLine {
        guard samples.count > 2, let origin = samples.first?.coordinate else {
            return RenderLine(vertices: samples
                .map { RenderLine.Vertex(coordinate: $0.coordinate, distance: $0.distance) })
        }
        let points = samples.map { Geodesy.planar($0.coordinate, origin: origin) }
        var tolerance = thresholds.renderTolerance
        var kept = keptIndices(points, tolerance: tolerance)
        while kept.count > thresholds.maximumRenderPoints, tolerance < 100_000 {
            tolerance *= 2
            kept = keptIndices(points, tolerance: tolerance)
        }
        return RenderLine(vertices: kept.map {
            RenderLine.Vertex(coordinate: samples[$0].coordinate, distance: samples[$0].distance)
        })
    }

    /// Iterative (stack-based) so very long tracks cannot overflow the call stack.
    func keptIndices(_ points: [SIMD2<Double>], tolerance: Double) -> [Int] {
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        while let (start, end) = stack.popLast() {
            guard end > start + 1 else { continue }
            var farthest = start
            var farthestDistance = 0.0
            for index in (start + 1) ..< end {
                let distance = Self.distance(points[index], toSegment: points[start], points[end])
                if distance > farthestDistance {
                    farthestDistance = distance
                    farthest = index
                }
            }
            if farthestDistance > tolerance {
                keep[farthest] = true
                stack.append((start, farthest))
                stack.append((farthest, end))
            }
        }
        return keep.indices.filter { keep[$0] }
    }

    static func distance(_ point: SIMD2<Double>, toSegment start: SIMD2<Double>, _ end: SIMD2<Double>) -> Double {
        let segment = end - start
        let lengthSquared = (segment * segment).sum()
        guard lengthSquared > 0 else {
            let offset = point - start
            return (offset * offset).sum().squareRoot()
        }
        let projection = min(max(((point - start) * segment).sum() / lengthSquared, 0), 1)
        let closest = start + segment * projection
        let offset = point - closest
        return (offset * offset).sum().squareRoot()
    }
}

public extension RenderLine {
    /// The part of the drawn line between two course distances, with interpolated end points.
    /// Used for climb highlights, so a highlight always lies exactly on the drawn route.
    func slice(from start: Double, to end: Double) -> RenderLine {
        let low = min(start, end)
        let high = max(start, end)
        var result = [Vertex(coordinate: coordinate(atDistance: low), distance: low)]
        result += vertices.filter { $0.distance > low && $0.distance < high }
        result.append(Vertex(coordinate: coordinate(atDistance: high), distance: high))
        return RenderLine(vertices: result)
    }
}
