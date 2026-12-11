#if os(iOS) && canImport(ARKit)
    import ARKit
    import CourseCore
    import Observation
    @preconcurrency import SceneKit
    import SwiftUI
    import UIKit

    /// Where the tabletop flow is (D7, D13): the app turns each state into one line of guidance.
    public enum TabletopState: Equatable, Sendable {
        /// Camera starting; ARKit's coaching overlay asks to move the iPhone.
        case starting
        /// Tracking works but there's no table under the centre of the screen.
        case searching
        /// A surface is under the ring: tap to place.
        case ready
        case placed(footprintMetres: Float)
        case limited(TrackingLimit)
        /// Another app took the camera, or the app went to the background.
        case interrupted
        case failed(TabletopFailure)
    }

    public enum TrackingLimit: Equatable, Sendable {
        case initializing, excessiveMotion, insufficientFeatures, relocalizing
    }

    public enum TabletopFailure: Equatable, Sendable {
        case cameraDenied, unsupported, other
    }

    /// Tabletop AR over SceneKit (ADR 0001): one tap on a detected horizontal surface places the
    /// course about 40 cm across under an ARKit anchor; pinch scales (10 cm – 1.2 m), twist rotates
    /// about the vertical axis, one-finger drag moves it along the surface by raycasting.
    @Observable
    @MainActor
    public final class TabletopController: NSObject {
        public static var isSupported: Bool {
            ARWorldTrackingConfiguration.isSupported
        }

        public private(set) var state: TabletopState = .starting
        public var isPlaced: Bool {
            anchor != nil
        }

        @ObservationIgnored private let fit: TabletopFit
        @ObservationIgnored private let model: SCNNode
        @ObservationIgnored private let reticle = SCNNode()
        /// Handed to ARKit for our anchor; the model hangs under it so it stays put in the room.
        @ObservationIgnored private nonisolated(unsafe) let anchorContainer = SCNNode()
        @ObservationIgnored private var anchor: ARAnchor?
        @ObservationIgnored private weak var view: ARSCNView?
        @ObservationIgnored private var surfaceUnderCentre: simd_float4x4?
        @ObservationIgnored private var tracking: ARCamera.TrackingState = .notAvailable
        @ObservationIgnored private var frameCount = 0
        @ObservationIgnored private var pinchStart: Float = 1
        @ObservationIgnored private var dragOffset: SIMD3<Float>?
        @ObservationIgnored private let placedFeedback = UIImpactFeedbackGenerator(style: .medium)
        /// The runner during a fly-along: a dot on the route with a short pole so it reads at table scale.
        @ObservationIgnored let markerNode = SCNNode()
        @ObservationIgnored private var flight: Flight?
        /// The course card standing on the table beside the model (an image the app renders).
        @ObservationIgnored let cardNode = SCNNode()
        /// Called when the person taps the card in the room.
        @ObservationIgnored public var onCardTap: (() -> Void)?

        nonisolated static let anchorName = "runscape.course"

        public init(
            scene: PreparedCourseScene,
            line: RenderLine? = nil,
            callouts: [CalloutLabel] = [],
            contourFormat: ((Double) -> String)? = nil
        ) {
            fit = TabletopFit(modelSize: scene.frame.modelSize)
            model = SceneKitBuffers.model(scene, line: line, callouts: callouts, contourFormat: contourFormat)
            super.init()
            model.simdScale = SIMD3(repeating: fit.initialScale)
            anchorContainer.addChildNode(model)
            let ring = SCNTorus(ringRadius: 0.07, pipeRadius: 0.0025)
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = UIColor.white.withAlphaComponent(0.9)
            ring.materials = [material]
            reticle.geometry = ring
            reticle.isHidden = true
            Self.buildMarker(markerNode)
            model.addChildNode(markerNode)
            cardNode.isHidden = true
            cardNode.name = "course-card"
            // Turns to face the person as they walk around, but stays upright like a sign.
            let facing = SCNBillboardConstraint()
            facing.freeAxes = .Y
            cardNode.constraints = [facing]
            model.addChildNode(cardNode)
        }

        private static func buildMarker(_ node: SCNNode) {
            let forest = UIColor(red: 0x24 / 255, green: 0x3E / 255, blue: 0x32 / 255, alpha: 1)
            let dot = SCNSphere(radius: 0.012)
            dot.segmentCount = 16
            let dotMaterial = SCNMaterial()
            dotMaterial.lightingModel = .constant
            dotMaterial.diffuse.contents = forest
            dot.materials = [dotMaterial]
            node.geometry = dot
            let pole = SCNCylinder(radius: 0.0025, height: 0.05)
            let poleMaterial = SCNMaterial()
            poleMaterial.lightingModel = .constant
            poleMaterial.diffuse.contents = UIColor(red: 0xB8 / 255, green: 0x4C / 255, blue: 0x2B / 255, alpha: 1)
            pole.materials = [poleMaterial]
            let poleNode = SCNNode(geometry: pole)
            poleNode.simdPosition = SIMD3(0, 0.025, 0)
            node.addChildNode(poleNode)
            node.isHidden = true
        }

        // MARK: Fly-along

        /// Moves the runner marker along `path`; `follow` is ignored because the phone is the camera.
        public func fly(_ path: FlyPath, from fraction: Double, duration: TimeInterval, follow _: Bool) {
            stopFlying()
            let start = min(max(fraction, 0), 1)
            let remaining = max(duration * (1 - start), 0.01)
            flight = Flight(path: path, startFraction: start, duration: remaining, began: CACurrentMediaTime())
            markerNode.simdPosition = path.pose(at: start).marker
            markerNode.isHidden = false
            markerNode.runAction(
                CourseSceneController.flyAction(path, from: start, duration: remaining, part: .marker),
                forKey: "fly"
            )
        }

        /// Stops where it is and leaves the marker there; returns the fraction reached.
        @discardableResult
        public func stopFlying() -> Double? {
            guard let flight else { return nil }
            let reached = flight.fraction(now: CACurrentMediaTime())
            markerNode.removeAction(forKey: "fly")
            markerNode.simdPosition = flight.path.pose(at: reached).marker
            self.flight = nil
            return reached
        }

        public var flightFraction: Double? {
            flight?.fraction(now: CACurrentMediaTime())
        }

        // MARK: View lifecycle

        func makeView() -> ARSCNView {
            let view = ARSCNView()
            view.delegate = self
            view.session.delegate = self
            view.automaticallyUpdatesLighting = false
            view.antialiasingMode = .multisampling4X
            view.scene.rootNode.addChildNode(reticle)
            let coaching = ARCoachingOverlayView()
            coaching.session = view.session
            coaching.goal = .horizontalPlane
            coaching.activatesAutomatically = true
            coaching.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(coaching)
            NSLayoutConstraint.activate([
                coaching.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                coaching.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                coaching.topAnchor.constraint(equalTo: view.topAnchor),
                coaching.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            installGestures(on: view)
            self.view = view
            run(reset: true)
            return view
        }

        func stop() {
            view?.session.pause()
            anchor = nil
            anchorContainer.removeFromParentNode()
            view?.scene.rootNode.childNodes.forEach { $0.removeFromParentNode() }
            view = nil
        }

        /// Takes the course off the table and starts looking for a surface again.
        public func reposition() {
            if let anchor {
                view?.session.remove(anchor: anchor)
            }
            anchor = nil
            anchorContainer.removeFromParentNode()
            model.simdPosition = .zero
            model.simdOrientation = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
            model.simdScale = SIMD3(repeating: fit.initialScale)
            updateState()
        }

        private func run(reset: Bool) {
            guard Self.isSupported else {
                state = .failed(.unsupported)
                return
            }
            let configuration = ARWorldTrackingConfiguration()
            configuration.planeDetection = [.horizontal]
            view?.session.run(configuration, options: reset ? [.resetTracking, .removeExistingAnchors] : [])
        }

        // MARK: Placement

        private func place(at transform: simd_float4x4) {
            guard let view, anchor == nil else { return }
            let anchor = ARAnchor(name: Self.anchorName, transform: Self.levelled(transform))
            self.anchor = anchor
            view.session.add(anchor: anchor)
            reticle.isHidden = true
            placedFeedback.impactOccurred()
            updateState()
        }

        /// Keeps only the hit's position and its heading about the vertical, so the model stands
        /// upright even on a slightly tilted estimate.
        nonisolated static func levelled(_ transform: simd_float4x4) -> simd_float4x4 {
            var result = matrix_identity_float4x4
            result.columns.3 = transform.columns.3
            return result
        }

        private func surfaceHit(at point: CGPoint) -> simd_float4x4? {
            guard let view,
                  let query = view.raycastQuery(from: point, allowing: .estimatedPlane, alignment: .horizontal)
            else { return nil }
            return view.session.raycast(query).first?.worldTransform
        }

        private func refreshReticle() {
            guard let view, anchor == nil else {
                reticle.isHidden = true
                return
            }
            let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            if case .normal = tracking, let hit = surfaceHit(at: centre) {
                surfaceUnderCentre = hit
                reticle.simdTransform = Self.levelled(hit)
                reticle.isHidden = false
            } else {
                surfaceUnderCentre = nil
                reticle.isHidden = true
            }
            updateState()
        }

        private func updateState() {
            if case .failed = state {
                return
            }
            if case .interrupted = state {
                return
            }
            if anchor != nil {
                state = .placed(footprintMetres: fit.footprint(atScale: model.simdScale.x))
                return
            }
            switch tracking {
            case .notAvailable:
                state = .starting
            case let .limited(reason):
                state = .limited(Self.limit(reason))
            case .normal:
                state = surfaceUnderCentre == nil ? .searching : .ready
            }
        }

        private static func limit(_ reason: ARCamera.TrackingState.Reason) -> TrackingLimit {
            switch reason {
            case .excessiveMotion: .excessiveMotion
            case .insufficientFeatures: .insufficientFeatures
            case .relocalizing: .relocalizing
            default: .initializing
            }
        }

        // MARK: Gestures

        private func installGestures(on view: ARSCNView) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
            let twist = UIRotationGestureRecognizer(target: self, action: #selector(twisted(_:)))
            let drag = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
            drag.maximumNumberOfTouches = 1
            for recognizer in [tap, pinch, twist, drag] as [UIGestureRecognizer] {
                recognizer.delegate = self
                view.addGestureRecognizer(recognizer)
            }
        }

        @objc private func tapped(_ gesture: UITapGestureRecognizer) {
            guard let view else { return }
            if anchor != nil {
                let hits = view.hitTest(
                    gesture.location(in: view),
                    options: [.searchMode: SCNHitTestSearchMode.all.rawValue]
                )
                if !cardNode.isHidden, hits.contains(where: { $0.node === cardNode }) {
                    onCardTap?()
                }
                return
            }
            guard case .normal = tracking else { return }
            if let hit = surfaceHit(at: gesture.location(in: view)) ?? surfaceUnderCentre {
                place(at: hit)
            }
        }

        @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
            guard anchor != nil else { return }
            if gesture.state == .began {
                pinchStart = model.simdScale.x
            }
            model.simdScale = SIMD3(repeating: fit.clamped(pinchStart * Float(gesture.scale)))
            updateState()
        }

        @objc private func twisted(_ gesture: UIRotationGestureRecognizer) {
            guard anchor != nil, gesture.state == .changed else { return }
            model.simdOrientation = simd_quatf(angle: -Float(gesture.rotation), axis: SIMD3(0, 1, 0))
                * model.simdOrientation
            gesture.rotation = 0
        }

        @objc private func dragged(_ gesture: UIPanGestureRecognizer) {
            guard let view, anchor != nil, let hit = surfaceHit(at: gesture.location(in: view)) else { return }
            let point = anchorContainer.simdConvertPosition(Self.position(hit), from: nil)
            switch gesture.state {
            case .began:
                dragOffset = model.simdPosition - point
            case .changed:
                var position = point + (dragOffset ?? .zero)
                position.y = 0 // stays on the anchored surface
                model.simdPosition = position
            default:
                dragOffset = nil
            }
        }

        nonisolated static func position(_ transform: simd_float4x4) -> SIMD3<Float> {
            SIMD3(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        }
    }

    public extension TabletopController {
        // MARK: Terrain imagery

        /// Swaps the terrain's look (satellite or topographic) without rebuilding the model: same
        /// DEM, same mesh, only the texture differs. Returns false when the model has no terrain.
        @discardableResult
        func setTerrainTexture(from scene: PreparedCourseScene, contourFormat: ((Double) -> String)?) -> Bool {
            guard let terrain = scene.terrain,
                  let node = model.childNode(withName: SceneKitBuffers.terrainNodeName, recursively: false)
            else { return false }
            let image = contourFormat.flatMap { SceneLabels.labelledTexture(terrain.texture, format: $0) }
                ?? terrain.texture.cgImage()
            node.geometry?.materials = [SceneKitBuffers.material(texture: image)]
            return true
        }

        // MARK: Course card

        /// Shows `image` as a card standing on the table to the right of the model, half the
        /// model's width; nil hides it. Pinch, twist and drag carry it along with the model.
        func setCard(_ image: CGImage?) {
            guard let image, image.width > 0 else {
                cardNode.isHidden = true
                return
            }
            let (low, high) = model.boundingBox
            let span = max(high.x - low.x, high.z - low.z, 0.01)
            let width = CGFloat(span) * 0.5
            let height = width * CGFloat(image.height) / CGFloat(image.width)
            let plane = (cardNode.geometry as? SCNPlane) ?? Self.cardPlane()
            plane.width = width
            plane.height = height
            plane.firstMaterial?.diffuse.contents = image
            cardNode.geometry = plane
            // Bottom edge just above the table, left edge a little clear of the model.
            cardNode.simdPosition = SIMD3(
                high.x + Float(width) / 2 + span * 0.05,
                low.y + Float(height) / 2 + span * 0.02,
                (low.z + high.z) / 2
            )
            cardNode.isHidden = false
        }

        private static func cardPlane() -> SCNPlane {
            let plane = SCNPlane(width: 1, height: 1)
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.isDoubleSided = true
            material.blendMode = .alpha
            plane.materials = [material]
            return plane
        }
    }

    extension TabletopController: CourseFlying {}

    extension TabletopController: ARSCNViewDelegate, ARSessionDelegate, UIGestureRecognizerDelegate {
        public nonisolated func renderer(_ renderer: any SCNSceneRenderer, nodeFor anchor: ARAnchor) -> SCNNode? {
            anchor.name == Self.anchorName ? anchorContainer : nil
        }

        public nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
            MainActor.assumeIsolated {
                frameCount += 1
                if frameCount % 4 == 0 {
                    refreshReticle()
                }
            }
        }

        public nonisolated func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
            let tracking = camera.trackingState
            MainActor.assumeIsolated {
                self.tracking = tracking
                updateState()
            }
        }

        public nonisolated func sessionWasInterrupted(_ session: ARSession) {
            MainActor.assumeIsolated { state = .interrupted }
        }

        public nonisolated func sessionInterruptionEnded(_ session: ARSession) {
            MainActor.assumeIsolated {
                state = .starting
                reposition()
                run(reset: true)
            }
        }

        public nonisolated func session(_ session: ARSession, didFailWithError error: any Error) {
            let denied = (error as? ARError)?.code == .cameraUnauthorized
            MainActor.assumeIsolated {
                state = .failed(denied ? .cameraDenied : .other)
            }
        }

        public nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Pinch and twist together; a one-finger drag stays on its own.
            !(gestureRecognizer is UIPanGestureRecognizer || otherGestureRecognizer is UIPanGestureRecognizer)
        }
    }

    /// The camera view for tabletop AR. Pauses the session when it leaves the screen.
    public struct TabletopView: UIViewRepresentable {
        let controller: TabletopController

        public init(controller: TabletopController) {
            self.controller = controller
        }

        public func makeUIView(context: Context) -> ARSCNView {
            controller.makeView()
        }

        public func updateUIView(_ uiView: ARSCNView, context: Context) {}

        public static func dismantleUIView(_ uiView: ARSCNView, coordinator: ()) {
            MainActor.assumeIsolated {
                (uiView.delegate as? TabletopController)?.stop()
            }
        }
    }
#endif
