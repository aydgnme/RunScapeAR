//
//  RouteSceneBuilder.swift
//  Platform
//
//  Created by Mert Ioan Aydogan on 16/10/2026.
//

import Domain
import RealityKit

public struct RouteSceneBuilder: Sendable {
    private let projector: TrackPointProjector
    private let normalizer: RouteNormalizer
    private let segmentBuilder: RouteSegmentBuilder
    private let gradientClassifier: GradientClassifier
    private let routeFactory: RealityKitRouteFactory

    public init(
        projector: TrackPointProjector = TrackPointProjector(),
        normalizer: RouteNormalizer = RouteNormalizer(),
        segmentBuilder: RouteSegmentBuilder = RouteSegmentBuilder(),
        gradientClassifier: GradientClassifier = GradientClassifier(),
        routeFactory: RealityKitRouteFactory = RealityKitRouteFactory()
    ) {
        self.projector = projector
        self.normalizer = normalizer
        self.segmentBuilder = segmentBuilder
        self.gradientClassifier = gradientClassifier
        self.routeFactory = routeFactory
    }

    @MainActor
    public func makeEntity(
        from points: [TrackPoint]
    ) -> Entity {
        let projectedPoints = projector.project(
            points
        )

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

        return routeFactory.makeEntity(
            from: coloredSegments
        )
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
