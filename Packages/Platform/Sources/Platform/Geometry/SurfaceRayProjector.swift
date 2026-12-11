import simd

/// Projects measurement rays onto an already selected surface independently of
/// ARKit's incomplete mesh boundary or changing plane-anchor identifiers.
public enum SurfaceRayProjector {
    public static func isUsableInitialHit(_ point: SIMD3<Float>, camera: SIMD3<Float>) -> Bool {
        guard finite(point), finite(camera), point.y < camera.y - 0.03 else { return false }
        let distance = simd_distance(point, camera)
        return (0.15 ... 3).contains(distance)
    }

    public static func localPoint(
        origin: SIMD3<Float>, direction: SIMD3<Float>, surfaceTransform: simd_float4x4,
        maximumDistance: Float = 3
    ) -> SIMD2<Float>? {
        guard finite(origin), finite(direction), maximumDistance.isFinite, maximumDistance > 0 else { return nil }
        let length = simd_length(direction)
        let determinant = simd_determinant(surfaceTransform)
        guard length.isFinite, length > 0.0001, determinant.isFinite, abs(determinant) > 0.0001 else { return nil }
        let inverse = simd_inverse(surfaceTransform)
        let localOrigin = inverse * SIMD4(origin, 1)
        let localDirection = inverse * SIMD4(direction / length, 0)
        // The chosen horizontal surface must be below the camera, not behind it.
        guard localOrigin.y > 0.03, localDirection.y < -0.05 else { return nil }
        let distance = -localOrigin.y / localDirection.y
        guard distance.isFinite, distance > 0, distance <= maximumDistance else { return nil }
        let point = localOrigin + localDirection * distance
        guard point.x.isFinite, point.z.isFinite else { return nil }
        return SIMD2(point.x, point.z)
    }

    private static func finite(_ vector: SIMD3<Float>) -> Bool {
        vector.x.isFinite && vector.y.isFinite && vector.z.isFinite
    }
}
