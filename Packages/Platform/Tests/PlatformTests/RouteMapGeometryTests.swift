import Domain
import MapKit
@testable import Platform
import Testing

private func mapPoint(_ latitude: Double, _ longitude: Double) -> TrackPoint {
    TrackPoint(latitude: latitude, longitude: longitude, altitude: 100, distance: 0)
}

@Test
func mapBoundsPreserveNorthEastAndPadding() throws {
    let southWest = mapPoint(41, 29)
    let northEast = mapPoint(41.01, 29.02)
    let geometry = try #require(RouteMapGeometry(points: [southWest, northEast]))
    let start = geometry.unitPoint(for: southWest)
    let end = geometry.unitPoint(for: northEast)
    #expect(start.x < end.x)
    #expect(start.y > end.y)
    for point in [start, end] {
        #expect(point.x >= 0.09 && point.x <= 0.91)
        #expect(point.y >= 0.09 && point.y <= 0.91)
    }
    #expect(geometry.mapRect.width == geometry.mapRect.height)
}

@Test
func dateLineRouteUsesLocalExtent() throws {
    let points = [mapPoint(10, 179.999), mapPoint(10, -179.999)]
    let geometry = try #require(RouteMapGeometry(points: points))
    #expect(geometry.widthInMeters < 1000)
    #expect(geometry.unitPoint(for: points[0]).x < geometry.unitPoint(for: points[1]).x)
}

@Test
func duplicateCoordinatesHaveUsableMapExtent() throws {
    let point = mapPoint(41, 29)
    let geometry = try #require(RouteMapGeometry(points: [point, point]))
    #expect(geometry.widthInMeters > 199)
    #expect(abs(geometry.unitPoint(for: point).x - 0.5) < 0.0001)
}

@Test
func mapRejectsInvalidCoordinates() {
    #expect(RouteMapGeometry(points: []) == nil)
    #expect(RouteMapGeometry(points: [mapPoint(91, 0), mapPoint(.nan, 0)]) == nil)
    #expect(RouteMapGeometry(points: [mapPoint(40, 29)]) == nil)
}
