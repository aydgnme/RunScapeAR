import Foundation

public struct Coordinate: Sendable, Equatable, Hashable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    var isValid: Bool {
        latitude.isFinite && longitude.isFinite && (-90 ... 90).contains(latitude) && (-180 ... 180).contains(longitude)
    }
}

/// One point of an imported course at full resolution.
public struct CourseSample: Sendable, Equatable {
    public let coordinate: Coordinate
    /// Elevation exactly as recorded in the file (metres), or nil when absent or not a number.
    public let elevation: Double?
    /// Cumulative distance from the start along the course, in metres.
    public let distance: Double

    public init(coordinate: Coordinate, elevation: Double?, distance: Double) {
        self.coordinate = coordinate
        self.elevation = elevation
        self.distance = distance
    }
}

enum Geodesy {
    /// Mean Earth radius (IUGG), metres.
    static let earthRadius = 6_371_008.8

    /// Great-circle distance in metres.
    static func distance(_ from: Coordinate, _ to: Coordinate) -> Double {
        let lat1 = from.latitude * .pi / 180
        let lat2 = to.latitude * .pi / 180
        let deltaLat = lat2 - lat1
        let deltaLon = normalizedLongitudeDelta(to.longitude - from.longitude) * .pi / 180
        let chord = sin(deltaLat / 2) * sin(deltaLat / 2)
            + cos(lat1) * cos(lat2) * sin(deltaLon / 2) * sin(deltaLon / 2)
        return 2 * earthRadius * atan2(chord.squareRoot(), (1 - chord).squareRoot())
    }

    /// Local planar metres around `origin` (equirectangular). Good enough for simplification tolerances.
    static func planar(_ point: Coordinate, origin: Coordinate) -> SIMD2<Double> {
        let deltaLon = normalizedLongitudeDelta(point.longitude - origin.longitude) * .pi / 180
        let deltaLat = (point.latitude - origin.latitude) * .pi / 180
        let scale = cos(origin.latitude * .pi / 180)
        return SIMD2(earthRadius * deltaLon * scale, earthRadius * deltaLat)
    }

    /// Wraps a longitude difference into −180…180 so date-line crossings stay short.
    static func normalizedLongitudeDelta(_ delta: Double) -> Double {
        var value = delta.truncatingRemainder(dividingBy: 360)
        if value > 180 {
            value -= 360
        }
        if value < -180 {
            value += 360
        }
        return value
    }
}
