import CoreGraphics
import CourseCore
import Foundation
@preconcurrency import SceneKit

/// SceneKit adapter over CourseCore's engine-neutral buffers (ADR 0001). One node per mesh, so
/// a course is drawn with three draw calls (base or terrain, route), never one per segment.
public enum SceneKitBuffers {
    public static func geometry(_ mesh: MeshBuffers, colors: Bool) -> SCNGeometry {
        var sources = [
            SCNGeometrySource(vertices: mesh.positions.map { SCNVector3($0.x, $0.y, $0.z) }),
            SCNGeometrySource(normals: mesh.normals.map { SCNVector3($0.x, $0.y, $0.z) }),
            SCNGeometrySource(textureCoordinates: mesh.textureCoordinates.map {
                CGPoint(x: CGFloat($0.x), y: CGFloat($0.y))
            })
        ]
        if colors {
            let data = mesh.colors.withUnsafeBufferPointer { Data(buffer: $0) }
            sources.append(SCNGeometrySource(
                data: data, semantic: .color, vectorCount: mesh.colors.count, usesFloatComponents: true,
                componentsPerVector: 4, bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
                dataStride: MemoryLayout<SIMD4<Float>>.stride
            ))
        }
        let element = SCNGeometryElement(indices: mesh.indices, primitiveType: .triangles)
        return SCNGeometry(sources: sources, elements: [element])
    }

    /// Constant-lit material: terrain shading is baked into the texture; route and base use vertex colours.
    static func material(texture: CGImage? = nil) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = texture ?? CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        material.isDoubleSided = true
        return material
    }
}

public extension TerrainTexture {
    /// RGBA8 image, row 0 = north. Matches the terrain mesh's texture coordinates in SceneKit.
    func cgImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}

/// Owns the SceneKit scene for one course. Stages: `show(flat)` immediately, then
/// `applyTerrain(_:animated:)` fades the terrain in while the route settles onto it (E3).
@MainActor
public final class CourseSceneController {
    public nonisolated static let settleDuration: TimeInterval = 0.5

    public let scene = SCNScene()
    public let cameraNode = SCNNode()
    let modelRoot = SCNNode()
    let baseNode = SCNNode()
    let routeNode = SCNNode()
    private(set) var terrainNode: SCNNode?
    private var prepared: PreparedCourseScene?

    public var hasTerrain: Bool {
        terrainNode != nil
    }

    public init() {
        scene.rootNode.addChildNode(modelRoot)
        modelRoot.addChildNode(baseNode)
        modelRoot.addChildNode(routeNode)
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.001
        cameraNode.camera?.zFar = 100
        cameraNode.camera?.fieldOfView = 45
        scene.rootNode.addChildNode(cameraNode)
    }

    /// Geometry-bearing nodes under the model: the draw-call budget (≤ 3).
    var drawableNodeCount: Int {
        modelRoot.childNodes(passingTest: { node, _ in node.geometry != nil && !node.isHidden }).count
    }

    /// Instant stage: neutral base + route on it.
    public func show(_ flat: PreparedCourseScene) {
        cancelTransitions()
        terrainNode?.removeFromParentNode() // a new course starts without the previous terrain
        terrainNode = nil
        prepared = flat
        let base = SceneKitBuffers.geometry(flat.base, colors: true)
        base.materials = [SceneKitBuffers.material()]
        baseNode.geometry = base
        baseNode.isHidden = false
        baseNode.opacity = 1
        setRoute(flat.routeFlat)
        resetCamera()
    }

    /// Terrain stage. Animated: terrain fades in and the route settles over 0.5 s. Not animated
    /// (Reduce Motion, cached terrain): final state at once. Horizontal positions never move.
    public func applyTerrain(_ scene: PreparedCourseScene, animated: Bool) {
        guard let terrain = scene.terrain else { return }
        cancelTransitions()
        prepared = scene
        let node = terrainNode ?? SCNNode()
        let geometry = SceneKitBuffers.geometry(terrain.mesh, colors: false)
        geometry.materials = [SceneKitBuffers.material(texture: terrain.texture.cgImage())]
        node.geometry = geometry
        if node.parent == nil {
            modelRoot.insertChildNode(node, at: 0)
        }
        terrainNode = node
        guard animated else {
            finishTerrain(terrain)
            return
        }
        node.opacity = 0
        node.runAction(.fadeIn(duration: Self.settleDuration), forKey: "fade")
        baseNode.runAction(.sequence([.fadeOut(duration: Self.settleDuration), .hide()]), forKey: "fade")
        setRoute(scene.routeFlat)
        routeNode.runAction(Self.settleAction(from: scene.routeFlat, to: terrain.routeDraped), forKey: "settle")
    }

    /// Built outside the main actor on purpose: SceneKit runs actions on its render thread, so the
    /// closure must not inherit MainActor isolation (Swift 6 would trap). Captures only Sendable buffers.
    nonisolated static func settleAction(from: MeshBuffers, to target: MeshBuffers) -> SCNAction {
        let duration = settleDuration
        return SCNAction.customAction(duration: duration) { node, elapsed in
            let fraction = Float(min(1, elapsed / CGFloat(duration)))
            let geometry = SceneKitBuffers.geometry(blend(from, target, fraction), colors: true)
            geometry.materials = [SceneKitBuffers.material()]
            node.geometry = geometry
        }
    }

    /// Stops any running transition and jumps to its end state (navigation, course change, AR).
    public func cancelTransitions() {
        let wasAnimating = routeNode.action(forKey: "settle") != nil || terrainNode?.action(forKey: "fade") != nil
        routeNode.removeAction(forKey: "settle")
        terrainNode?.removeAction(forKey: "fade")
        baseNode.removeAction(forKey: "fade")
        if wasAnimating, let terrain = prepared?.terrain {
            finishTerrain(terrain)
        }
    }

    /// Oblique default view framing the whole model (D5 reset camera).
    public func resetCamera() {
        let size = prepared?.frame.modelSize ?? 1
        cameraNode.simdPosition = SIMD3(0, 0.75 * size, 1.05 * size)
        cameraNode.look(at: SCNVector3(0, 0.05 * size, 0))
    }

    private func finishTerrain(_ terrain: PreparedTerrain) {
        terrainNode?.opacity = 1
        baseNode.isHidden = true
        setRoute(terrain.routeDraped)
    }

    private func setRoute(_ mesh: MeshBuffers) {
        let geometry = SceneKitBuffers.geometry(mesh, colors: true)
        geometry.materials = routeNode.geometry?.materials ?? [SceneKitBuffers.material()]
        routeNode.geometry = geometry
    }

    /// Same topology, positions lerped (the flat → terrain settle).
    nonisolated static func blend(_ from: MeshBuffers, _ target: MeshBuffers, _ fraction: Float) -> MeshBuffers {
        var result = target
        result.positions = zip(from.positions, target.positions).map { $0 + ($1 - $0) * fraction }
        return result
    }
}

#if canImport(UIKit)
    import SwiftUI
    import UIKit

    /// The course's 3D view: orbit, zoom and pan via SceneKit's camera controls.
    public struct CourseSceneView: UIViewRepresentable {
        private let controller: CourseSceneController

        public init(controller: CourseSceneController) {
            self.controller = controller
        }

        public func makeUIView(context: Context) -> SCNView {
            let view = SCNView()
            view.scene = controller.scene
            view.pointOfView = controller.cameraNode
            view.allowsCameraControl = true
            view.antialiasingMode = .multisampling4X
            view.backgroundColor = UIColor(red: 0xF5 / 255, green: 0xF3 / 255, blue: 0xEC / 255, alpha: 1)
            view.isAccessibilityElement = true
            view.accessibilityLabel = "Course terrain. Use the climb list to explore."
            return view
        }

        public func updateUIView(_ uiView: SCNView, context: Context) {}

        public static func dismantleUIView(_ uiView: SCNView, coordinator: ()) {
            uiView.scene = nil
        }
    }
#endif
