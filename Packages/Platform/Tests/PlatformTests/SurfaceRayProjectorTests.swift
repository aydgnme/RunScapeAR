@testable import Platform
import simd
import Testing

struct SurfaceRayProjectorTests {
    @Test func floorAndTabletopAreBothSelectable() {
        let camera = SIMD3<Float>(0, 1.6, 0)
        #expect(SurfaceRayProjector.isUsableInitialHit(SIMD3(0, 0, -0.5), camera: camera))
        #expect(SurfaceRayProjector.isUsableInitialHit(SIMD3(0, 0.8, -0.5), camera: camera))
        #expect(!SurfaceRayProjector.isUsableInitialHit(SIMD3(0, 2, -0.5), camera: camera))
        #expect(!SurfaceRayProjector.isUsableInitialHit(SIMD3(0, -5, 0), camera: camera))
    }

    @Test func projectsCornersWithoutRequiringAnotherDetectedPlaneOrMesh() throws {
        var surface = matrix_identity_float4x4
        surface.columns.3 = SIMD4(0.1, 0, 0.2, 1)
        let point = try #require(SurfaceRayProjector.localPoint(
            origin: SIMD3(0.3, 1, 0.4), direction: SIMD3(0, -1, 0), surfaceTransform: surface
        ))
        #expect(simd_distance(point, SIMD2(0.2, 0.2)) < 0.001)
    }

    @Test func supportsUpdatedAnchorOrientation() throws {
        var surface = simd_float4x4(simd_quatf(angle: .pi / 3, axis: SIMD3(0, 1, 0)))
        surface.columns.3 = SIMD4(2, 0.7, -3, 1)
        let expected = SIMD2<Float>(0.8, 0.4)
        let world = surface * SIMD4(expected.x, 0, expected.y, 1)
        let point = try #require(SurfaceRayProjector.localPoint(
            origin: SIMD3(world.x, world.y + 1, world.z), direction: SIMD3(0, -1, 0),
            surfaceTransform: surface
        ))
        #expect(simd_distance(point, expected) < 0.001)
    }

    @Test func rejectsParallelUpwardAndTooDistantRays() {
        let origin = SIMD3<Float>(0, 1, 0)
        #expect(SurfaceRayProjector.localPoint(
            origin: origin, direction: SIMD3(1, 0, 0), surfaceTransform: matrix_identity_float4x4
        ) == nil)
        #expect(SurfaceRayProjector.localPoint(
            origin: origin, direction: SIMD3(0, 1, 0), surfaceTransform: matrix_identity_float4x4
        ) == nil)
        #expect(SurfaceRayProjector.localPoint(
            origin: SIMD3(0, 5, 0), direction: SIMD3(0, -1, 0), surfaceTransform: matrix_identity_float4x4
        ) == nil)
    }

    @Test func normalizesRayBeforeEnforcingMetreDistanceLimit() {
        #expect(SurfaceRayProjector.localPoint(
            origin: SIMD3(0, 2, 0), direction: SIMD3(0, -10, 0), surfaceTransform: matrix_identity_float4x4
        ) != nil)
        #expect(SurfaceRayProjector.localPoint(
            origin: SIMD3(0, 5, 0), direction: SIMD3(0, -10, 0), surfaceTransform: matrix_identity_float4x4
        ) == nil)
    }

    @Test func rejectsInvalidTrackingValuesAndSingularTransforms() {
        #expect(SurfaceRayProjector.localPoint(
            origin: SIMD3(0, 1, 0), direction: .zero, surfaceTransform: matrix_identity_float4x4
        ) == nil)
        #expect(SurfaceRayProjector.localPoint(
            origin: SIMD3(.nan, 1, 0), direction: SIMD3(0, -1, 0), surfaceTransform: matrix_identity_float4x4
        ) == nil)
        let singular = simd_float4x4(columns: (.zero, .zero, .zero, .zero))
        #expect(SurfaceRayProjector.localPoint(
            origin: SIMD3(0, 1, 0), direction: SIMD3(0, -1, 0), surfaceTransform: singular
        ) == nil)
    }
}
