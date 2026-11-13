@preconcurrency import SceneKit
import simd
import UIKit

@MainActor
enum ARAreaRenderer {
    static func makeNode(
        points: [SIMD2<Float>],
        closed: Bool,
        valid: Bool,
        markCorners: Bool = true,
        confirmedCornerCount: Int? = nil
    ) -> SCNNode {
        let root = SCNNode()
        let color: UIColor = valid ? .systemGreen : .systemOrange
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.lightingModel = .constant
        var vertices = points.map { SIMD3($0.x, Float(0.004), $0.y) }
        if closed, let first = vertices.first {
            vertices.append(first)
        }
        for (start, end) in zip(vertices, vertices.dropFirst()) {
            let length = simd_distance(start, end)
            guard length > 0.001 else { continue }
            let cylinder = SCNCylinder(radius: 0.0015, height: CGFloat(length))
            cylinder.radialSegmentCount = 8
            cylinder.materials = [material]
            let node = SCNNode(geometry: cylinder)
            node.simdPosition = (start + end) / 2
            node.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: (end - start) / length)
            root.addChildNode(node)
        }
        let markedPoints = markCorners ? Array(points.prefix(max(0, confirmedCornerCount ?? points.count))) : []
        for point in markedPoints {
            let marker = SCNSphere(radius: 0.006)
            marker.segmentCount = 12
            marker.materials = [material]
            let node = SCNNode(geometry: marker)
            node.simdPosition = SIMD3(point.x, 0.006, point.y)
            root.addChildNode(node)
        }
        if closed, points.count == 4 {
            let source = SCNGeometrySource(vertices: points.map { SCNVector3($0.x, 0.002, $0.y) })
            let element = SCNGeometryElement(indices: [Int32(0), 1, 2, 0, 2, 3], primitiveType: .triangles)
            let fill = SCNMaterial()
            fill.diffuse.contents = color.withAlphaComponent(0.12)
            fill.lightingModel = .constant
            fill.isDoubleSided = true
            fill.writesToDepthBuffer = false
            let geometry = SCNGeometry(sources: [source], elements: [element])
            geometry.materials = [fill]
            root.addChildNode(SCNNode(geometry: geometry))
        }
        return root
    }
}
