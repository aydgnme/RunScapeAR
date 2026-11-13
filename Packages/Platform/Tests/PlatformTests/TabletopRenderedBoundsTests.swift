import Domain
@testable import Platform
import SceneKit
import Testing

@MainActor
@Test
func straightRenderedRouteHasThicknessAndFitsMeasuredTable() throws {
    let points = [
        TrackPoint(latitude: 41, longitude: 29, altitude: 0, distance: 0),
        TrackPoint(latitude: 41, longitude: 29.001, altitude: 100, distance: 100)
    ]
    let node = SceneKitRouteSceneBuilder().makeNode(from: points)
    let bounds = node.boundingBox
    let width = Float(bounds.max.x - bounds.min.x)
    let depth = Float(bounds.max.z - bounds.min.z)
    let height = Float(bounds.max.y - bounds.min.y)
    // A straight GPS trace still has a non-zero rendered stroke, so it can be fitted.
    #expect(width > 0)
    #expect(depth > 0)
    #expect(height > 0)
    let area = try #require(TabletopArea(
        firstCorner: .zero, edgeCorner: SIMD2(0.5, 0), depthPoint: SIMD2(0.5, 0.3)
    ))
    let scale = try #require(area.routeScale(width: width, depth: depth, height: height))
    #expect(width * scale <= 0.5 * 0.75 + 0.001)
    #expect(depth * scale <= 0.3 * 0.75 + 0.001)
    #expect(height * scale <= 0.225 + 0.001)
}
