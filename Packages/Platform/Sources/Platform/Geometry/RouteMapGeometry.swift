import Domain
import MapKit

/// A square, north-up Mercator extent shared by the map and its AR footprint.
public struct RouteMapGeometry {
    public let points: [TrackPoint]
    public let mapRect: MKMapRect

    public init?(points: [TrackPoint]) {
        let valid = points.filter {
            $0.latitude.isFinite && $0.longitude.isFinite && $0.altitude.isFinite
                && abs($0.latitude) <= 85 && abs($0.longitude) <= 180
        }
        guard valid.count >= 2, let first = valid.first else { return nil }
        self.points = valid
        let origin = MKMapPoint(CLLocationCoordinate2D(latitude: first.latitude, longitude: first.longitude))
        let projected = valid.map {
            let point = MKMapPoint(CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude))
            return MKMapPoint(x: Self.unwrapped(point.x, near: origin.x), y: point.y)
        }
        let minX = projected.map(\.x).min() ?? origin.x
        let maxX = projected.map(\.x).max() ?? origin.x
        let minY = projected.map(\.y).min() ?? origin.y
        let maxY = projected.map(\.y).max() ?? origin.y
        let minimum = 200 * MKMapPointsPerMeterAtLatitude(first.latitude)
        let side = max(max(maxX - minX, maxY - minY) * 1.25, minimum)
        mapRect = MKMapRect(
            x: (minX + maxX - side) / 2,
            y: (minY + maxY - side) / 2,
            width: side,
            height: side
        )
    }

    public func coordinate(for point: TrackPoint) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
    }

    /// Image coordinates: east is right, north is up. Handles date-line crossings.
    public func unitPoint(for point: TrackPoint) -> SIMD2<Double> {
        let projected = MKMapPoint(coordinate(for: point))
        let x = Self.unwrapped(projected.x, near: mapRect.midX)
        return SIMD2((x - mapRect.minX) / mapRect.width, (projected.y - mapRect.minY) / mapRect.height)
    }

    public var widthInMeters: Double {
        mapRect.width * MKMetersPerMapPointAtLatitude(mapRect.centerCoordinate.latitude)
    }

    private static func unwrapped(_ x: Double, near reference: Double) -> Double {
        let world = MKMapRect.world.width
        return x + ((reference - x) / world).rounded() * world
    }
}

private extension MKMapRect {
    var centerCoordinate: CLLocationCoordinate2D {
        MKMapPoint(x: midX, y: midY).coordinate
    }
}
