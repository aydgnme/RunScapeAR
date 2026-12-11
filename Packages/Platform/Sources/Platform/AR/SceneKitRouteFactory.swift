import SceneKit
import simd

public struct SceneKitRouteFactory: Sendable {
    public let radius: Float

    public init(radius: Float = 0.003) {
        self.radius = radius
    }

    @MainActor
    public func makeNode(
        from segments: [RouteSegment]
    ) -> SCNNode {
        let root = SCNNode()

        var materialCache: [GradientClass: SCNMaterial] = [:]

        for segment in segments {
            guard segment.length > 0 else { continue }
            let mat = material(
                for: segment.gradientClass,
                cache: &materialCache
            )
            let node = makeSegmentNode(
                from: segment,
                material: mat
            )
            root.addChildNode(node)
        }

        return root
    }

    private func material(
        for gradientClass: GradientClass?,
        cache: inout [GradientClass: SCNMaterial]
    ) -> SCNMaterial {
        guard let gradientClass else {
            return defaultMaterial()
        }
        if let cached = cache[gradientClass] {
            return cached
        }
        let mat = SCNMaterial()
        mat.diffuse.contents = color(for: gradientClass)
        mat.roughness.contents = 0.6
        cache[gradientClass] = mat
        return mat
    }

    private func defaultMaterial() -> SCNMaterial {
        let mat = SCNMaterial()
        mat.diffuse.contents = CGColor(
            red: 1.0, green: 0.5, blue: 0.0, alpha: 1.0
        )
        mat.roughness.contents = 0.6
        return mat
    }

    private func color(
        for gradientClass: GradientClass
    ) -> CGColor {
        switch gradientClass {
        case .steepDescent:
            CGColor(
                red: 0.2, green: 0.4, blue: 1.0, alpha: 1.0
            )
        case .descent:
            CGColor(
                red: 0.4, green: 0.7, blue: 1.0, alpha: 1.0
            )
        case .flat:
            CGColor(
                red: 0.3, green: 0.85, blue: 0.3, alpha: 1.0
            )
        case .moderateClimb:
            CGColor(
                red: 1.0, green: 0.75, blue: 0.0, alpha: 1.0
            )
        case .steepClimb:
            CGColor(
                red: 1.0, green: 0.2, blue: 0.2, alpha: 1.0
            )
        }
    }

    private func makeSegmentNode(
        from segment: RouteSegment,
        material: SCNMaterial
    ) -> SCNNode {
        let start = vector(from: segment.start)
        let end = vector(from: segment.end)
        let direction = end - start
        let length = simd_length(direction)

        let thickness = CGFloat(radius * 2)

        let box = SCNBox(
            width: thickness,
            height: CGFloat(length),
            length: thickness,
            chamferRadius: CGFloat(radius)
        )
        box.materials = [material]

        let node = SCNNode(geometry: box)
        node.simdPosition = (start + end) / 2
        node.simdOrientation = rotation(
            direction: direction
        )

        return node
    }

    private func vector(
        from point: LocalPoint3D
    ) -> SIMD3<Float> {
        SIMD3<Float>(
            Float(point.x),
            Float(point.y),
            Float(point.z)
        )
    }

    private func rotation(
        direction: SIMD3<Float>
    ) -> simd_quatf {
        let normalized = simd_normalize(direction)
        return simd_quatf(
            from: SIMD3<Float>(0, 1, 0),
            to: normalized
        )
    }
}
