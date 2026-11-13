import ARKit
import Domain
import Platform
import SceneKit
import SwiftUI

@MainActor
struct ARRouteCameraView: UIViewRepresentable {
    let points: [TrackPoint]
    var mapScene: GeographicRouteScene?
    let resetRequestID: Int
    let isActive: Bool
    let markRequestID: Int
    let placeRequestID: Int
    let undoRequestID: Int

    @Binding var instruction: String
    @Binding var isPlaced: Bool
    @Binding var surfaceReady: Bool
    @Binding var cornerCount: Int
    @Binding var areaDescription: String
    @Binding var canPlace: Bool

    func makeCoordinator() -> ARRouteCameraCoordinator {
        let coordinator = ARRouteCameraCoordinator(
            points: points,
            mapScene: mapScene,
            instruction: $instruction,
            isPlaced: $isPlaced,
            surfaceReady: $surfaceReady,
            cornerCount: $cornerCount,
            areaDescription: $areaDescription,
            canPlace: $canPlace
        )
        coordinator.commandGate = MeasurementCommandGate(
            resetID: resetRequestID, markID: markRequestID, placeID: placeRequestID, undoID: undoRequestID
        )
        return coordinator
    }

    func makeUIView(context: Context) -> ARSCNView {
        let scnView = ARSCNView(frame: .zero)
        scnView.automaticallyUpdatesLighting = true
        scnView.delegate = context.coordinator

        let configuration =
            ARWorldTrackingConfiguration()
        configuration.planeDetection = [.horizontal]

        scnView.session.run(
            configuration,
            options: [
                .resetTracking,
                .removeExistingAnchors
            ]
        )

        let coaching = ARCoachingOverlayView()
        coaching.session = scnView.session
        coaching.goal = .horizontalPlane
        // Our measurement can start on an estimated surface, before coaching's
        // full-plane goal completes. The coordinator dismisses it on a usable hit.
        coaching.activatesAutomatically = false
        coaching.autoresizingMask = [
            .flexibleWidth, .flexibleHeight
        ]
        scnView.addSubview(coaching)
        context.coordinator.coachingOverlay = coaching

        let pinch = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(
                ARRouteCameraCoordinator
                    .handlePinch(_:)
            )
        )
        scnView.addGestureRecognizer(pinch)

        context.coordinator.scnView = scnView
        context.coordinator.schedule(.reset)

        return scnView
    }

    func updateUIView(
        _ uiView: ARSCNView,
        context: Context
    ) {
        let coordinator = context.coordinator

        if let command = coordinator.commandGate.consume(
            reset: resetRequestID, mark: markRequestID, place: placeRequestID, undo: undoRequestID
        ) {
            coordinator.schedule(command)
        }

        coordinator.handleActiveChange(
            isActive, scnView: uiView
        )
    }

    static func dismantleUIView(
        _ uiView: ARSCNView,
        coordinator: ARRouteCameraCoordinator
    ) {
        coordinator.tearDown()
        uiView.session.pause()
    }
}

#Preview {
    ARRouteCameraView(
        points: PreviewData.trackPoints,
        resetRequestID: 0,
        isActive: true,
        markRequestID: 0,
        placeRequestID: 0,
        undoRequestID: 0,
        instruction: .constant("Route placed"),
        isPlaced: .constant(false),
        surfaceReady: .constant(false),
        cornerCount: .constant(0),
        areaDescription: .constant(""),
        canPlace: .constant(false)
    )
}
