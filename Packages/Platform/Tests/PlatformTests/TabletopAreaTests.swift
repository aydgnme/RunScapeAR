@testable import Platform
import simd
import Testing

struct TabletopAreaTests {
    @Test func completesFourthCornerAndCentersRectangle() throws {
        let area = try #require(TabletopArea(
            firstCorner: .zero, edgeCorner: SIMD2(0.8, 0), depthPoint: SIMD2(0.8, 0.5)
        ))
        #expect(abs(area.width - 0.8) < 0.001)
        #expect(abs(area.depth - 0.5) < 0.001)
        #expect(simd_distance(area.center, SIMD2(0.4, 0.25)) < 0.001)
        #expect(simd_distance(area.corners[3], SIMD2(0, 0.5)) < 0.001)
    }

    @Test func supportsEitherSideOfFirstEdgeWithoutMirroringPlacementAxes() throws {
        let area = try #require(TabletopArea(
            firstCorner: .zero, edgeCorner: SIMD2(0.8, 0), depthPoint: SIMD2(0.8, -0.5)
        ))
        #expect(simd_distance(area.center, SIMD2(0.4, -0.25)) < 0.001)
        #expect(simd_distance(area.corners[3], SIMD2(0, -0.5)) < 0.001)
        #expect(area.widthAxis.x * area.depthAxis.y - area.widthAxis.y * area.depthAxis.x > 0)
    }

    @Test func rotatedTableMeasuresInItsOwnAxes() throws {
        let first = SIMD2<Float>(3, -2)
        let widthAxis = SIMD2<Float>(0.6, 0.8)
        let depthAxis = SIMD2<Float>(-0.8, 0.6)
        let area = try #require(TabletopArea(
            firstCorner: first, edgeCorner: first + widthAxis * 0.8,
            depthPoint: first + widthAxis * 0.8 + depthAxis * 0.5
        ))
        #expect(abs(area.width - 0.8) < 0.001)
        #expect(abs(area.depth - 0.5) < 0.001)
        #expect(simd_distance(area.center, first + widthAxis * 0.4 + depthAxis * 0.25) < 0.001)
        #expect(abs(simd_dot(area.widthAxis, area.depthAxis)) < 0.001)
    }

    @Test func rejectsDegenerateOrUnreasonableMeasurements() {
        #expect(TabletopArea(firstCorner: .zero, edgeCorner: .zero, depthPoint: SIMD2(1, 1)) == nil)
        #expect(TabletopArea(firstCorner: .zero, edgeCorner: SIMD2(1, 0), depthPoint: SIMD2(1, 0.1)) == nil)
        #expect(TabletopArea(firstCorner: .zero, edgeCorner: SIMD2(4, 0), depthPoint: SIMD2(4, 1)) == nil)
        #expect(TabletopArea(firstCorner: .zero, edgeCorner: SIMD2(1, 0), depthPoint: SIMD2(2, 0)) == nil)
        #expect(TabletopArea(firstCorner: SIMD2(.nan, 0), edgeCorner: SIMD2(1, 0), depthPoint: SIMD2(1, 1)) == nil)
    }

    @Test func containmentWorksForEitherBoundaryWinding() throws {
        let area = try #require(TabletopArea(
            firstCorner: SIMD2(0.1, 0.1), edgeCorner: SIMD2(0.9, 0.1), depthPoint: SIMD2(0.9, 0.9)
        ))
        let boundary: [SIMD2<Float>] = [.zero, SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)]
        #expect(area.isContained(in: boundary))
        #expect(area.isContained(in: boundary.reversed()))
        #expect(!area.isContained(in: [.zero, SIMD2(1, 0), SIMD2(2, 0)]))
        #expect(!area.isContained(in: []))
    }

    @Test func rejectsFourthCornerOutsideActualPlaneEvenWhenThreePointsFit() throws {
        let area = try #require(TabletopArea(
            firstCorner: SIMD2(0.1, 0.1), edgeCorner: SIMD2(0.7, 0.1), depthPoint: SIMD2(0.1, 0.7)
        ))
        #expect(!area.isContained(in: [.zero, SIMD2(1, 0), SIMD2(0, 1)]))
    }

    @Test func usesActualPolygonInsteadOfItsBoundingBox() throws {
        let area = try #require(TabletopArea(
            firstCorner: SIMD2(0.55, 0.55), edgeCorner: SIMD2(0.95, 0.55), depthPoint: SIMD2(0.95, 0.95)
        ))
        let diamond: [SIMD2<Float>] = [SIMD2(0, 1), SIMD2(1, 0), SIMD2(0, -1), SIMD2(-1, 0)]
        #expect(!area.isContained(in: diamond))
    }

    @Test func fittedGeometryCannotExceedAreaMarginsOrHeightLimit() throws {
        let area = try #require(TabletopArea(
            firstCorner: .zero, edgeCorner: SIMD2(0.6, 0), depthPoint: SIMD2(0.6, 0.4)
        ))
        let scale = try #require(area.routeScale(width: 0.706, depth: 0.206, height: 1.2))
        #expect(0.706 * scale <= area.width * 0.75 + 0.001)
        #expect(0.206 * scale <= area.depth * 0.75 + 0.001)
        #expect(1.2 * scale <= 0.3 + 0.001)
        #expect(scale < 1)
    }

    @Test func rejectsInvalidGeometryInsteadOfUsingDefaultScale() throws {
        let area = try #require(TabletopArea(
            firstCorner: .zero, edgeCorner: SIMD2(0.6, 0), depthPoint: SIMD2(0.6, 0.4)
        ))
        #expect(area.routeScale(width: 0, depth: 0.5, height: 0.2) == nil)
        #expect(area.routeScale(width: .infinity, depth: 0.5, height: 0.2) == nil)
        #expect(area.routeScale(width: 0.5, depth: 0.5, height: .nan) == nil)
        #expect(area.routeScale(width: 0.5, depth: 0.5, height: 0) != nil)
    }
}
