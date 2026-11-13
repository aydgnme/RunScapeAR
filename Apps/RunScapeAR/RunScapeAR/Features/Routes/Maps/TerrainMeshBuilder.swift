import MapKit
import Platform
import SceneKit
import UIKit

@MainActor
struct TerrainMeshBuilder {
    let heights: TerrainHeightGrid
    let map: RouteMapGeometry
    let snapshot: MKMapSnapshotter.Snapshot
    let side = 0.7

    var verticalScale: Double {
        side / map.widthInMeters * 3
    }

    func position(at unit: SIMD2<Double>) -> SCNVector3 {
        SCNVector3(
            (unit.x - 0.5) * side,
            (heights.elevation(at: unit) - heights.minimum) * verticalScale + 0.02,
            (unit.y - 0.5) * side
        )
    }

    func makeNode() -> SCNNode {
        let size = heights.size
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var texture: [CGPoint] = []
        for row in 0 ..< size {
            for col in 0 ..< size {
                let unit = SIMD2(Double(col) / Double(size - 1), Double(row) / Double(size - 1))
                vertices.append(position(at: unit))
                let step = 1 / Double(size - 1)
                let left = position(at: SIMD2(max(0, unit.x - step), unit.y))
                let right = position(at: SIMD2(min(1, unit.x + step), unit.y))
                let north = position(at: SIMD2(unit.x, max(0, unit.y - step)))
                let south = position(at: SIMD2(unit.x, min(1, unit.y + step)))
                let normal = simd_normalize(simd_cross(
                    SIMD3(south.x - north.x, south.y - north.y, south.z - north.z),
                    SIMD3(right.x - left.x, right.y - left.y, right.z - left.z)
                ))
                normals.append(SCNVector3(normal))
                let coordinate = MKMapPoint(
                    x: map.mapRect.minX + unit.x * map.mapRect.width,
                    y: map.mapRect.minY + unit.y * map.mapRect.height
                ).coordinate
                let pixel = snapshot.point(for: coordinate)
                texture.append(CGPoint(
                    x: pixel.x / snapshot.image.size.width,
                    y: pixel.y / snapshot.image.size.height
                ))
            }
        }
        var indices: [Int32] = []
        for row in 0 ..< size - 1 {
            for col in 0 ..< size - 1 {
                let index = Int32(row * size + col)
                let next = index + Int32(size)
                indices += [index, next, index + 1, index + 1, next, next + 1]
            }
        }
        let mesh = SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: vertices),
                SCNGeometrySource(normals: normals),
                SCNGeometrySource(textureCoordinates: texture)
            ],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
        let material = SCNMaterial()
        material.diffuse.contents = snapshot.image
        material.lightingModel = .blinn
        material.ambient.contents = UIColor(white: 0.45, alpha: 1)
        material.isDoubleSided = true
        mesh.materials = [material]
        let root = SCNNode(geometry: mesh)
        addSkirt(to: root, vertices: vertices)
        let base = SCNBox(width: 0.708, height: 0.01, length: 0.708, chamferRadius: 0.003)
        base.firstMaterial?.diffuse.contents = UIColor(red: 0.25, green: 0.32, blue: 0.27, alpha: 1)
        base.firstMaterial?.roughness.contents = 1
        let foundation = SCNNode(geometry: base)
        foundation.position.y = -0.005
        root.addChildNode(foundation)
        return root
    }

    private func addSkirt(to root: SCNNode, vertices: [SCNVector3]) {
        let size = heights.size
        let perimeter = Array(0 ..< size) + (1 ..< size).map { $0 * size + size - 1 }
            + (0 ..< size - 1).reversed().map { (size - 1) * size + $0 }
            + (1 ..< size - 1).reversed().map { $0 * size }
        var walls: [SCNVector3] = []
        var colors: [SIMD4<Float>] = []
        var indices: [Int32] = []
        for (index, vertex) in perimeter.enumerated() {
            let top = vertices[vertex]
            walls += [top, SCNVector3(top.x, 0, top.z)]
            colors += [SIMD4(0.43, 0.49, 0.38, 1), SIMD4(0.23, 0.30, 0.25, 1)]
            let current = Int32(index * 2)
            let next = Int32((index + 1) % perimeter.count * 2)
            indices += [current, current + 1, next, next, current + 1, next + 1]
        }
        let colorData = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let colorSource = SCNGeometrySource(
            data: colorData, semantic: .color, vectorCount: colors.count, usesFloatComponents: true,
            componentsPerVector: 4, bytesPerComponent: MemoryLayout<Float>.size,
            dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride
        )
        let mesh = SCNGeometry(
            sources: [SCNGeometrySource(vertices: walls), colorSource],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
        let material = SCNMaterial()
        material.diffuse.contents = UIColor.white
        material.lightingModel = .constant
        material.isDoubleSided = true
        mesh.materials = [material]
        root.addChildNode(SCNNode(geometry: mesh))
    }
}
