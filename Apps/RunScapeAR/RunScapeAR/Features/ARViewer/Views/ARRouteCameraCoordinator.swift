import ARKit
import Domain
import Platform
@preconcurrency import SceneKit
import SwiftUI

// swiftlint:disable type_body_length

@MainActor
final class ARRouteCameraCoordinator: NSObject {
    weak var scnView: ARSCNView?
    weak var coachingOverlay: ARCoachingOverlayView?
    private let routeTemplate: SCNNode
    private let routeSize: SIMD3<Float>
    private var instruction: Binding<String>
    private var isPlaced: Binding<Bool>
    private var surfaceReady: Binding<Bool>
    private var cornerCount: Binding<Int>
    private var areaDescription: Binding<String>
    private var canPlace: Binding<Bool>

    private var corners: [SIMD2<Float>] = []
    private var measurementAnchor: ARAnchor?
    private var selectedArea: TabletopArea?
    private var indicatorNode: SCNNode?
    private var scanTimer: Timer?
    private var routeAnchor: ARAnchor?
    private var pendingRouteNode: SCNNode?
    private var routeContentNode: SCNNode?
    private var fittedScale: Float = 1
    private var pinchBaseScale: Float = 1
    private var wasActive = true
    private var measurementMessageUntil: Date?

    var commandGate = MeasurementCommandGate(resetID: 0, markID: 0, placeID: 0, undoID: 0)
    private var commandTask: Task<Void, Never>?
    private var isTornDown = false

    func schedule(_ command: MeasurementCommandGate.Command) {
        commandTask?.cancel()
        commandTask = Task { @MainActor [weak self] in
            guard !Task.isCancelled, let self, !isTornDown, wasActive else { return }
            switch command {
            case .reset: handleReposition()
            case .mark: markCorner()
            case .place: placeSelectedArea()
            case .undo: undoCorner()
            }
        }
    }

    func tearDown() {
        isTornDown = true
        commandTask?.cancel()
        commandTask = nil
        stopAll()
        coachingOverlay?.setActive(false, animated: false)
    }

    init(
        points: [TrackPoint], mapScene: GeographicRouteScene? = nil, instruction: Binding<String>,
        isPlaced: Binding<Bool>,
        surfaceReady: Binding<Bool>, cornerCount: Binding<Int>,
        areaDescription: Binding<String>, canPlace: Binding<Bool>
    ) {
        self.instruction = instruction
        self.isPlaced = isPlaced
        self.surfaceReady = surfaceReady
        self.cornerCount = cornerCount
        self.areaDescription = areaDescription
        self.canPlace = canPlace
        let geometry = mapScene?.makeNode() ?? SceneKitRouteSceneBuilder().makeNode(from: points)
        let bounds = geometry.boundingBox
        routeSize = SIMD3(
            bounds.max.x - bounds.min.x,
            bounds.max.y - bounds.min.y,
            bounds.max.z - bounds.min.z
        )
        // Measure the real rendered bounds, including the stroke thickness.
        geometry.position = SCNVector3(
            -(bounds.min.x + bounds.max.x) / 2,
            -bounds.min.y,
            -(bounds.min.z + bounds.max.z) / 2
        )
        routeTemplate = SCNNode()
        routeTemplate.addChildNode(geometry)
    }

    // MARK: - Detection and measurement

    func startScanning() {
        stopAll()
        if corners.isEmpty {
            coachingOverlay?.setActive(true, animated: true)
        }
        scanTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.performScan() }
        }
    }

    func stopAll() {
        scanTimer?.invalidate()
        scanTimer = nil
    }

    private struct SurfaceHit {
        let point: SIMD2<Float>
        let transform: simd_float4x4
        let detectedPlane: ARPlaneAnchor?
    }

    private func performScan() {
        guard !isTornDown, !isPlaced.wrappedValue, let scnView, let frame = scnView.session.currentFrame else { return }
        guard case .normal = frame.camera.trackingState else {
            surfaceReady.wrappedValue = false
            canPlace.wrappedValue = false
            instruction.wrappedValue = trackingInstruction(frame.camera.trackingState)
            return
        }
        if let until = measurementMessageUntil, Date() < until {
            return
        }
        if let area = selectedArea {
            updateConfirmedArea(area)
            return
        }
        guard let hit = hit(at: CGPoint(x: scnView.bounds.midX, y: scnView.bounds.midY)) else {
            surfaceReady.wrappedValue = false
            instruction.wrappedValue = measurementAnchor == nil
                ? "Aim down at a textured, well-lit floor or tabletop and move slowly side to side."
                : "Aim down at the selected surface. Move closer if the point is too far away."
            return
        }
        if coachingOverlay?.isActive == true {
            coachingOverlay?.setActive(false, animated: true)
        }
        surfaceReady.wrappedValue = true
        updateMeasurementPreview(hit)
        instruction.wrappedValue = measurementInstruction
    }

    private func trackingInstruction(_ state: ARCamera.TrackingState) -> String {
        switch state {
        case .limited(.insufficientFeatures):
            "Not enough visual detail. Include a textured edge or object and improve the lighting."
        case .limited(.excessiveMotion):
            "Move the phone more slowly."
        case .limited(.relocalizing):
            "Return to the selected surface and hold steady while tracking recovers."
        default:
            "Move slowly side to side while the camera initializes surface tracking."
        }
    }

    private var measurementInstruction: String {
        switch corners.count {
        case 0: "Surface found. Aim at the first corner of your area, then mark it."
        case 1: "Mark the next corner on the same flat surface (at least 20 cm away)."
        default: "Aim at the opposite edge to set the area's depth, then mark it."
        }
    }

    private func hit(at point: CGPoint) -> SurfaceHit? {
        guard let scnView, let frame = scnView.session.currentFrame,
              case .normal = frame.camera.trackingState
        else { return nil }
        if let transform = measurementTransform() {
            guard let ray = scnView.raycastQuery(from: point, allowing: .estimatedPlane, alignment: .horizontal),
                  let local = SurfaceRayProjector.localPoint(
                      origin: ray.origin, direction: ray.direction, surfaceTransform: transform
                  )
            else { return nil }
            return SurfaceHit(point: local, transform: transform, detectedPlane: nil)
        }
        // Estimated horizontal hits work before a full plane mesh exists; floors
        // are valid user-selected surfaces too. Fall back to detected planes.
        let camera = frame.camera.transform.columns.3
        for target: ARRaycastQuery.Target in [.estimatedPlane, .existingPlaneInfinite] {
            guard let query = scnView.raycastQuery(from: point, allowing: target, alignment: .horizontal)
            else { continue }
            for result in scnView.session.raycast(query) {
                let position = result.worldTransform.columns.3
                guard SurfaceRayProjector.isUsableInitialHit(
                    SIMD3(position.x, position.y, position.z), camera: SIMD3(camera.x, camera.y, camera.z)
                ) else { continue }
                var transform = matrix_identity_float4x4
                transform.columns.3 = SIMD4(position.x, position.y, position.z, 1)
                return SurfaceHit(point: .zero, transform: transform, detectedPlane: result.anchor as? ARPlaneAnchor)
            }
        }
        return nil
    }

    private func measurementTransform() -> simd_float4x4? {
        guard let measurementAnchor else { return nil }
        return scnView?.session.currentFrame?.anchors.first { $0.identifier == measurementAnchor.identifier }?.transform
            ?? measurementAnchor.transform
    }

    private func updateMeasurementPreview(_ hit: SurfaceHit) {
        if corners.isEmpty {
            if let plane = hit.detectedPlane, plane.geometry.boundaryVertices.count >= 3 {
                let points = plane.geometry.boundaryVertices.map { SIMD2($0.x, $0.z) }
                showOutline(points, closed: true, valid: true, transform: plane.transform, markCorners: false)
            } else {
                // The reticle shows the candidate. A corner sphere means a
                // deliberate button press, never merely detecting a surface.
                removeIndicator()
            }
        } else if corners.count == 2,
                  let area = TabletopArea(firstCorner: corners[0], edgeCorner: corners[1], depthPoint: hit.point)
        {
            showOutline(area.corners, closed: true, valid: true, transform: hit.transform, confirmedCornerCount: 2)
            areaDescription.wrappedValue = dimensions(area)
        } else {
            showOutline(
                corners + [hit.point],
                closed: false,
                valid: true,
                transform: hit.transform,
                confirmedCornerCount: corners.count
            )
            if corners.count == 1 {
                areaDescription.wrappedValue = String(
                    format: "Edge %.0f cm",
                    simd_distance(corners[0], hit.point) * 100
                )
            }
        }
    }

    func markCorner() {
        guard !isPlaced.wrappedValue, selectedArea == nil, let scnView else { return }
        guard let hit = hit(at: CGPoint(x: scnView.bounds.midX, y: scnView.bounds.midY)) else {
            showMeasurementError("Aim down at a visible flat surface and hold the phone steady, then try again.")
            return
        }
        acceptPoint(hit)
    }

    private func showMeasurementError(_ message: String) {
        measurementMessageUntil = Date().addingTimeInterval(2.5)
        instruction.wrappedValue = message
    }

    private func acceptPoint(_ hit: SurfaceHit) {
        let point = hit.point
        measurementMessageUntil = nil
        switch corners.count {
        case 0:
            let anchor = ARAnchor(transform: hit.transform)
            measurementAnchor = anchor
            scnView?.session.add(anchor: anchor)
            corners = [point]
        case 1:
            let length = simd_distance(corners[0], point)
            guard (TabletopArea.minimumSide ... TabletopArea.maximumSide).contains(length) else {
                showMeasurementError("Choose a table edge between 20 cm and 3 m.")
                return
            }
            corners.append(point)
        default:
            guard let area = TabletopArea(firstCorner: corners[0], edgeCorner: corners[1], depthPoint: point)
            else {
                showMeasurementError(
                    "Choose an area at least 20 cm deep. Keep all corners on the same flat surface."
                )
                return
            }
            corners.append(point)
            selectedArea = area
            updateConfirmedArea(area)
        }
        cornerCount.wrappedValue = corners.count
        if selectedArea == nil {
            instruction.wrappedValue = measurementInstruction
        }
    }

    private func updateConfirmedArea(_ area: TabletopArea) {
        guard let transform = measurementTransform() else {
            canPlace.wrappedValue = false
            removeIndicator()
            instruction.wrappedValue = "The selected surface was lost. Start a new measurement."
            return
        }
        showOutline(area.corners, closed: true, valid: true, transform: transform)
        areaDescription.wrappedValue = dimensions(area)
        let validGeometry = area.routeScale(width: routeSize.x, depth: routeSize.z, height: routeSize.y) != nil
        canPlace.wrappedValue = validGeometry
        instruction.wrappedValue = validGeometry
            ? "Check all four corners are on your surface, then place the route inside the outlined area."
            : "This route has no usable geometry. Go back and choose another route."
        surfaceReady.wrappedValue = true
    }

    private func dimensions(_ area: TabletopArea) -> String {
        String(format: "Selected area %.0f × %.0f cm", area.width * 100, area.depth * 100)
    }

    // MARK: - Explicit placement

    func placeSelectedArea() {
        guard !isPlaced.wrappedValue, let scnView, let area = selectedArea,
              let frame = scnView.session.currentFrame, case .normal = frame.camera.trackingState,
              let transform = measurementTransform(),
              let scale = area.routeScale(width: routeSize.x, depth: routeSize.z, height: routeSize.y)
        else {
            canPlace.wrappedValue = false
            instruction.wrappedValue = "Detect a flat surface and mark an area before placing the route."
            return
        }
        let localTransform = simd_float4x4(columns: (
            SIMD4(area.widthAxis.x, 0, area.widthAxis.y, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(area.depthAxis.x, 0, area.depthAxis.y, 0),
            SIMD4(area.center.x, 0.005, area.center.y, 1)
        ))
        let content = routeTemplate.clone()
        content.simdScale = SIMD3(repeating: scale)
        pendingRouteNode = content
        fittedScale = scale
        let anchor = ARAnchor(transform: transform * localTransform)
        routeAnchor = anchor
        scnView.session.add(anchor: anchor)
        stopAll()
        removeIndicator()
        isPlaced.wrappedValue = true
        surfaceReady.wrappedValue = false
        canPlace.wrappedValue = false
        instruction.wrappedValue = "Route fitted to your measured area. Pinch to make it smaller."
    }

    @objc
    func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard isPlaced.wrappedValue, let routeContentNode else { return }
        switch gesture.state {
        case .began:
            pinchBaseScale = routeContentNode.simdScale.x
        case .changed:
            let scale = min(max(pinchBaseScale * Float(gesture.scale), fittedScale * 0.2), fittedScale)
            routeContentNode.simdScale = SIMD3(repeating: scale)
        default: break
        }
    }

    func undoCorner() {
        guard !isPlaced.wrappedValue, !corners.isEmpty else { return }
        measurementMessageUntil = nil
        corners.removeLast()
        selectedArea = nil
        cornerCount.wrappedValue = corners.count
        canPlace.wrappedValue = false
        areaDescription.wrappedValue = ""
        if corners.isEmpty {
            if let measurementAnchor {
                scnView?.session.remove(anchor: measurementAnchor)
            }
            measurementAnchor = nil
        }
        instruction.wrappedValue = measurementInstruction
        removeIndicator()
    }

    func handleReposition() {
        if let routeAnchor {
            scnView?.session.remove(anchor: routeAnchor)
        }
        routeAnchor = nil
        routeContentNode?.removeFromParentNode()
        routeContentNode = nil
        pendingRouteNode = nil
        measurementMessageUntil = nil
        corners = []
        selectedArea = nil
        if let measurementAnchor {
            scnView?.session.remove(anchor: measurementAnchor)
        }
        measurementAnchor = nil
        cornerCount.wrappedValue = 0
        areaDescription.wrappedValue = ""
        isPlaced.wrappedValue = false
        canPlace.wrappedValue = false
        surfaceReady.wrappedValue = false
        instruction.wrappedValue = "Aim down at the floor or a tabletop and move slowly side to side."
        removeIndicator()
        startScanning()
    }

    func handleActiveChange(_ isActive: Bool, scnView: ARSCNView) {
        if !isActive, wasActive {
            commandTask?.cancel()
            stopAll()
            scnView.session.pause()
        } else if isActive, !wasActive {
            let configuration = ARWorldTrackingConfiguration()
            configuration.planeDetection = [.horizontal]
            scnView.session.run(configuration)
            if !isPlaced.wrappedValue {
                if corners.isEmpty {
                    schedule(.reset)
                } else {
                    startScanning()
                }
            }
        }
        wasActive = isActive
    }

    // MARK: - Rendering and anchor lifecycle

    private func showOutline(
        _ points: [SIMD2<Float>], closed: Bool, valid: Bool, transform: simd_float4x4, markCorners: Bool = true,
        confirmedCornerCount: Int? = nil
    ) {
        guard let scnView else { return }
        removeIndicator()
        let node = ARAreaRenderer.makeNode(
            points: points, closed: closed, valid: valid, markCorners: markCorners,
            confirmedCornerCount: confirmedCornerCount
        )
        node.simdTransform = transform
        scnView.scene.rootNode.addChildNode(node)
        indicatorNode = node
    }

    private func removeIndicator() {
        indicatorNode?.removeFromParentNode()
        indicatorNode = nil
    }

    private func handleAddedNode(_ node: SCNNode, anchor: ARAnchor) {
        guard !isTornDown, anchor.identifier == routeAnchor?.identifier, let content = pendingRouteNode else { return }
        node.addChildNode(content)
        routeContentNode = content
        pendingRouteNode = nil
    }

    private func handleRemovedAnchor(_ anchor: ARAnchor) {
        guard !isTornDown else { return }
        if anchor.identifier == routeAnchor?.identifier {
            routeAnchor = nil
            routeContentNode = nil
            pendingRouteNode = nil
            isPlaced.wrappedValue = false
            handleReposition()
        } else if anchor.identifier == measurementAnchor?.identifier, !isPlaced.wrappedValue {
            handleReposition()
            instruction.wrappedValue = "The selected surface was lost. Measure the area again."
        }
    }
}

extension ARRouteCameraCoordinator: ARSCNViewDelegate {
    nonisolated func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) {
        DispatchQueue.main.async { [weak self] in self?.handleAddedNode(node, anchor: anchor) }
    }

    nonisolated func renderer(_ renderer: SCNSceneRenderer, didRemove node: SCNNode, for anchor: ARAnchor) {
        DispatchQueue.main.async { [weak self] in self?.handleRemovedAnchor(anchor) }
    }
}

// swiftlint:enable type_body_length
