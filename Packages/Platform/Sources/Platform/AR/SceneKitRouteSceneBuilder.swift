import Domain
import SceneKit

public struct SceneKitRouteSceneBuilder: Sendable {
    private let projector: TrackPointProjector
    private let normalizer: RouteNormalizer
    private let segmentBuilder: RouteSegmentBuilder
    private let gradientClassifier: GradientClassifier
    private let routeFactory: SceneKitRouteFactory

    public init(
        projector: TrackPointProjector = TrackPointProjector(),
        normalizer: RouteNormalizer = RouteNormalizer(),
        segmentBuilder: RouteSegmentBuilder = RouteSegmentBuilder(),
        gradientClassifier: GradientClassifier = GradientClassifier(),
        routeFactory: SceneKitRouteFactory = SceneKitRouteFactory()
    ) {
        self.projector = projector
        self.normalizer = normalizer
        self.segmentBuilder = segmentBuilder
        self.gradientClassifier = gradientClassifier
        self.routeFactory = routeFactory
    }

    @MainActor
    public func makeNode(
        from points: [TrackPoint]
    ) -> SCNNode {
        let projectedPoints = projector.project(points)
        let normalizedPoints = normalizer.normalize(
            projectedPoints
        )
        let segments = segmentBuilder.build(
            from: normalizedPoints
        )

        let gradients = gradientClassifier.classify(
            points
        )

        let coloredSegments = applyGradients(
            segments: segments,
            gradients: gradients
        )

        return routeFactory.makeNode(from: coloredSegments)
    }

    private func applyGradients(
        segments: [RouteSegment],
        gradients: [GradientClass]
    ) -> [RouteSegment] {
        segments.enumerated().map { index, segment in
            RouteSegment(
                start: segment.start,
                end: segment.end,
                gradientClass: index < gradients.count
                    ? gradients[index] : nil
            )
        }
    }
}
