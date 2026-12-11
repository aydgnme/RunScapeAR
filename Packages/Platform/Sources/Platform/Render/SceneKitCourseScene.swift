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

public extension SceneKitBuffers {
    /// A standalone copy of the course model (terrain or base, plus route) for another scene such
    /// as AR. Never shares nodes with the 3D view. Centred on x/z, standing on y = 0.
    static let terrainNodeName = "terrain"

    static func model(
        _ prepared: PreparedCourseScene,
        line: RenderLine? = nil,
        callouts: [CalloutLabel] = [],
        contourFormat: ((Double) -> String)? = nil
    ) -> SCNNode {
        let root = SCNNode()
        root.name = "course-model"
        let route: MeshBuffers
        if let terrain = prepared.terrain {
            let surface = geometry(terrain.mesh, colors: false)
            let image = contourFormat.flatMap { SceneLabels.labelledTexture(terrain.texture, format: $0) }
            surface.materials = [material(texture: image ?? terrain.texture.cgImage())]
            let surfaceNode = SCNNode(geometry: surface)
            surfaceNode.name = terrainNodeName
            root.addChildNode(surfaceNode)
            route = terrain.routeDraped
        } else {
            let base = geometry(prepared.base, colors: true)
            base.materials = [material()]
            root.addChildNode(SCNNode(geometry: base))
            route = prepared.routeFlat
        }
        let routeLine = line
        let line = geometry(route, colors: true)
        line.materials = [material()]
        root.addChildNode(SCNNode(geometry: line))
        if let route = routeLine {
            for label in callouts {
                let point = prepared.routePoint(on: route, atDistance: label.distance)
                root.addChildNode(calloutNode(label, at: point, height: CourseSceneController.calloutHeight))
            }
        }
        return root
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
    let highlightNode = SCNNode()
    let markerNode = SCNNode()
    /// Elevation callouts; outside `modelRoot` so they don't count against the route's draw budget.
    let calloutRoot = SCNNode()
    private(set) var terrainNode: SCNNode?
    private var callouts: [CalloutLabel] = []
    /// The fly-along in progress (FlyThrough.swift).
    var flight: Flight?
    /// Formats contour numbers on the terrain (units follow the app's setting); nil hides them.
    public var contourFormat: ((Double) -> String)?
    /// Callout height in model units (the course's longest side is 1).
    nonisolated static let calloutHeight: Float = 0.032
    private var prepared: PreparedCourseScene?
    private var line: RenderLine?
    private var selection: CourseSection?
    /// The view showing this scene, so programmatic framing can move SceneKit's orbit pivot too.
    weak var view: SCNView?
    /// Width ÷ height of the view. The field of view applies to the narrower side, so the course
    /// fits a portrait phone as well as landscape.
    var viewAspect: CGFloat = 0.5 {
        didSet {
            cameraNode.camera?.projectionDirection = viewAspect < 1 ? .horizontal : .vertical
        }
    }

    /// tan(half the vertical field of view), whichever side the field of view is applied to.
    private var verticalHalfTangent: Float {
        let tangent = Float(tan((cameraNode.camera?.fieldOfView ?? 45) * .pi / 180 / 2))
        return viewAspect < 1 ? tangent / Float(viewAspect) : tangent
    }

    /// tan(half the horizontal field of view).
    private var horizontalHalfTangent: Float {
        let tangent = Float(tan((cameraNode.camera?.fieldOfView ?? 45) * .pi / 180 / 2))
        return viewAspect < 1 ? tangent : tangent * Float(viewAspect)
    }

    /// Fraction of the view's height not covered by the panel (D15: frame above the panel).
    public private(set) var visibleFraction: CGFloat = 1

    public var hasTerrain: Bool {
        terrainNode != nil
    }

    /// What the view shows now (flat or with terrain), so AR can build the same model.
    public var currentScene: PreparedCourseScene? {
        prepared
    }

    /// Stops actions while another 3D view (AR) is on screen, so only one renders.
    public var isPaused: Bool {
        get { scene.isPaused }
        set { scene.isPaused = newValue }
    }

    public init() {
        scene.rootNode.addChildNode(modelRoot)
        modelRoot.addChildNode(baseNode)
        modelRoot.addChildNode(routeNode)
        modelRoot.addChildNode(highlightNode)
        let marker = SCNSphere(radius: 0.009)
        marker.segmentCount = 16
        let markerMaterial = SceneKitBuffers.material()
        markerMaterial.diffuse.contents = CGColor(red: 0x24 / 255, green: 0x3E / 255, blue: 0x32 / 255, alpha: 1)
        marker.materials = [markerMaterial]
        markerNode.geometry = marker
        markerNode.isHidden = true
        modelRoot.addChildNode(markerNode)
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.001
        cameraNode.camera?.zFar = 100
        cameraNode.camera?.fieldOfView = 45
        cameraNode.camera?.projectionDirection = .horizontal
        scene.rootNode.addChildNode(cameraNode)
        calloutRoot.name = "callouts"
        scene.rootNode.addChildNode(calloutRoot)
    }

    /// Summit, low point and key-climb tops above the route. Rebuilt when the surface changes.
    public func setCallouts(_ labels: [CalloutLabel]) {
        callouts = labels
        placeCallouts()
    }

    /// What the 3D view shows, for a standalone copy (AR).
    public var currentLine: RenderLine? {
        line
    }

    public var currentCallouts: [CalloutLabel] {
        callouts
    }

    public var calloutCount: Int {
        calloutRoot.childNodes.count
    }

    private func placeCallouts() {
        calloutRoot.childNodes.forEach { $0.removeFromParentNode() }
        guard let prepared, let line else { return }
        for label in callouts {
            let point = prepared.routePoint(on: line, atDistance: label.distance)
            calloutRoot.addChildNode(SceneKitBuffers.calloutNode(label, at: point, height: Self.calloutHeight))
        }
    }

    /// Geometry-bearing nodes under the model: the draw-call budget (≤ 3).
    var drawableNodeCount: Int {
        modelRoot.childNodes(passingTest: { node, _ in node.geometry != nil && !node.isHidden }).count
    }

    /// Instant stage: neutral base + route on it. `line` is the course's render line, used to
    /// place highlights and the scrub marker on the drawn route.
    public func show(_ flat: PreparedCourseScene, line: RenderLine? = nil) {
        cancelTransitions()
        terrainNode?.removeFromParentNode() // a new course starts without the previous terrain
        terrainNode = nil
        prepared = flat
        self.line = line
        select(nil, animated: false)
        setMarker(atDistance: nil)
        let base = SceneKitBuffers.geometry(flat.base, colors: true)
        base.materials = [SceneKitBuffers.material()]
        baseNode.geometry = base
        baseNode.isHidden = false
        baseNode.opacity = 1
        setRoute(flat.routeFlat)
        placeCallouts()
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
        geometry.materials = [terrainMaterial(terrain.texture)]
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

    /// Oblique default view framing the whole model (D5 reset camera). Clears the selection (D15).
    public func resetCamera(animated: Bool = false) {
        select(nil, animated: false)
        let size = prepared?.frame.modelSize ?? 1
        let target = SIMD3<Float>(0, 0.05 * size, 0)
        move(to: target + SIMD3(0, 0.75 * size, 1.05 * size), lookingAt: target, duration: animated ? 0.6 : 0)
    }

    /// One-time entrance (D8): from high above the whole course down to the default view.
    public func flyIn(duration: TimeInterval = 2) {
        let size = prepared?.frame.modelSize ?? 1
        let target = SIMD3<Float>(0, 0.05 * size, 0)
        move(to: target + SIMD3(0, 2.2 * size, 0.25 * size), lookingAt: target, duration: 0)
        move(to: target + SIMD3(0, 0.75 * size, 1.05 * size), lookingAt: target, duration: duration)
    }

    /// The panel covers the bottom of the view; framing keeps the selection above it (D15).
    public func setVisibleFraction(_ fraction: CGFloat, animated: Bool) {
        let clamped = min(max(fraction, 0.2), 1)
        guard abs(clamped - visibleFraction) > 0.01 else { return }
        visibleFraction = clamped
        if selection != nil {
            frameSelection(duration: animated ? 0.6 : 0)
        }
    }

    /// Highlights a climb or descent and frames the camera on it; nil clears the highlight.
    public func select(_ section: CourseSection?, animated: Bool) {
        selection = section
        refreshOverlays()
        if section != nil {
            frameSelection(duration: animated ? 0.6 : 0)
        }
    }

    /// The profile scrub marker; nil hides it.
    public func setMarker(atDistance distance: Double?) {
        guard let distance, let prepared, let line else {
            markerNode.isHidden = true
            return
        }
        markerNode.simdPosition = prepared.routePoint(on: line, atDistance: distance)
        markerNode.isHidden = false
    }

    /// A single brightening of the highlight (D8: draws the eye to the hardest climb once).
    public func pulseHighlight() {
        guard !highlightNode.isHidden else { return }
        highlightNode.runAction(.sequence([
            .fadeOpacity(to: 0.2, duration: 0.35), .fadeOpacity(to: 1, duration: 0.35)
        ]), forKey: "pulse")
    }

    /// Briefly shows one section without selecting or framing it (D8's pulse on the hardest climb).
    public func flash(_ section: CourseSection) {
        guard selection == nil, let prepared, let line else { return }
        highlightNode.geometry = Self.highlightGeometry(prepared.highlight(section, on: line))
        highlightNode.opacity = 0
        highlightNode.isHidden = false
        highlightNode.runAction(.sequence([
            .fadeIn(duration: 0.4), .wait(duration: 0.8), .fadeOut(duration: 0.5), .hide()
        ]), forKey: "pulse")
    }

    /// Slow continuous turn of the model (empty-library preview, D9). Off restores the heading.
    public func setTurntable(_ enabled: Bool) {
        if enabled {
            modelRoot.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 40)), forKey: "turn")
        } else {
            modelRoot.removeAction(forKey: "turn")
            modelRoot.eulerAngles = SCNVector3Zero
        }
    }

    nonisolated static func highlightGeometry(_ mesh: MeshBuffers) -> SCNGeometry {
        let geometry = SceneKitBuffers.geometry(mesh, colors: true)
        let material = SceneKitBuffers.material()
        material.transparencyMode = .aOne
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        geometry.materials = [material]
        return geometry
    }

    private func refreshOverlays() {
        highlightNode.removeAction(forKey: "pulse")
        highlightNode.opacity = 1
        if let selection, let prepared, let line {
            highlightNode.geometry = Self.highlightGeometry(prepared.highlight(selection, on: line))
            highlightNode.isHidden = false
        } else {
            highlightNode.geometry = nil
            highlightNode.isHidden = true
        }
    }

    static let minimumFrameHalfSize: Float = 0.1

    private func frameSelection(duration: TimeInterval) {
        guard let selection, let prepared, let line else { return }
        let bounds = prepared.bounds(of: selection, on: line)
        let fraction = Float(visibleFraction)
        // Fit the section in the uncovered height and in the full width. Short sections keep some
        // surrounding terrain (the model's longest side is 1 unit) so the camera never ends up
        // inside the route tube.
        let halfSize = max(bounds.extent() * 0.75, Self.minimumFrameHalfSize)
        let distance = max(halfSize / (verticalHalfTangent * fraction), halfSize / horizontalHalfTangent)
        var direction = -cameraNode.simdWorldFront
        direction.y = max(direction.y, 0.55)
        direction = simd_normalize(direction)
        let position = bounds.centre + direction * distance
        // Aim below the centre so the section sits in the middle of the area above the panel.
        let up = simd_normalize(simd_cross(simd_cross(-direction, SIMD3(0, 1, 0)), -direction))
        let shift = verticalHalfTangent * distance * (1 - fraction)
        move(to: position - up * shift, lookingAt: bounds.centre - up * shift, duration: duration)
    }

    private func move(to position: SIMD3<Float>, lookingAt target: SIMD3<Float>, duration: TimeInterval) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = duration
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cameraNode.simdPosition = position
        cameraNode.simdLook(at: target)
        SCNTransaction.commit()
        view?.defaultCameraController.target = SCNVector3(target.x, target.y, target.z)
    }

    private func finishTerrain(_ terrain: PreparedTerrain) {
        terrainNode?.opacity = 1
        baseNode.isHidden = true
        setRoute(terrain.routeDraped)
        refreshOverlays() // highlight and marker follow the new surface
        placeCallouts()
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
        private let interactive: Bool
        private let accessibilityLabel: String

        public init(
            controller: CourseSceneController,
            interactive: Bool = true,
            accessibilityLabel: String = "Course terrain. Use the climb list to explore."
        ) {
            self.controller = controller
            self.interactive = interactive
            self.accessibilityLabel = accessibilityLabel
        }

        public func makeUIView(context: Context) -> SCNView {
            let view = CourseSCNView()
            view.controller = controller
            controller.view = view
            view.scene = controller.scene
            view.pointOfView = controller.cameraNode
            view.allowsCameraControl = interactive
            view.defaultCameraController.interactionMode = .orbitTurntable
            view.defaultCameraController.maximumVerticalAngle = 85
            view.defaultCameraController.minimumVerticalAngle = 5
            view.antialiasingMode = .multisampling4X
            view.backgroundColor = UIColor { traits in // DESIGN.md canvas, light and dark
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x17 / 255, green: 0x21 / 255, blue: 0x1D / 255, alpha: 1)
                    : UIColor(red: 0xF5 / 255, green: 0xF3 / 255, blue: 0xEC / 255, alpha: 1)
            }
            view.isAccessibilityElement = true
            view.accessibilityLabel = accessibilityLabel
            return view
        }

        public func updateUIView(_ uiView: SCNView, context: Context) {}

        /// Keeps the controller told about the view's shape (portrait vs landscape framing).
        final class CourseSCNView: SCNView {
            weak var controller: CourseSceneController?

            override func layoutSubviews() {
                super.layoutSubviews()
                guard bounds.width > 0, bounds.height > 0 else { return }
                let aspect = bounds.width / bounds.height
                MainActor.assumeIsolated {
                    if abs((controller?.viewAspect ?? aspect) - aspect) > 0.001 {
                        controller?.viewAspect = aspect
                    }
                }
            }
        }

        public static func dismantleUIView(_ uiView: SCNView, coordinator: ()) {
            uiView.scene = nil
        }
    }
#endif
