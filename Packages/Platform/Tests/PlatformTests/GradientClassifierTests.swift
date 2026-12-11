import Domain
@testable import Platform
import Testing

struct GradientClassifierTests {
    let classifier = GradientClassifier()

    private func point(
        altitude: Double,
        distance: Double
    ) -> TrackPoint {
        TrackPoint(
            latitude: 0,
            longitude: 0,
            altitude: altitude,
            distance: distance
        )
    }

    @Test func classifiesFlatTerrain() {
        let points = [
            point(altitude: 100, distance: 0),
            point(altitude: 100.5, distance: 100),
            point(altitude: 101, distance: 200)
        ]

        let classes = classifier.classify(points)

        #expect(classes.count == 2)
        #expect(classes[0] == .flat)
        #expect(classes[1] == .flat)
    }

    @Test func classifiesSteepClimb() {
        let points = [
            point(altitude: 100, distance: 0),
            point(altitude: 120, distance: 100)
        ]

        let classes = classifier.classify(points)

        #expect(classes.count == 1)
        #expect(classes[0] == .steepClimb)
    }

    @Test func classifiesModerateClimb() {
        let points = [
            point(altitude: 100, distance: 0),
            point(altitude: 105, distance: 100)
        ]

        let classes = classifier.classify(points)

        #expect(classes.count == 1)
        #expect(classes[0] == .moderateClimb)
    }

    @Test func classifiesDescent() {
        let points = [
            point(altitude: 100, distance: 0),
            point(altitude: 95, distance: 100)
        ]

        let classes = classifier.classify(points)

        #expect(classes.count == 1)
        #expect(classes[0] == .descent)
    }

    @Test func classifiesSteepDescent() {
        let points = [
            point(altitude: 100, distance: 0),
            point(altitude: 80, distance: 100)
        ]

        let classes = classifier.classify(points)

        #expect(classes.count == 1)
        #expect(classes[0] == .steepDescent)
    }

    @Test func returnsEmptyForSinglePoint() {
        let points = [point(altitude: 100, distance: 0)]

        let classes = classifier.classify(points)

        #expect(classes.isEmpty)
    }

    @Test func returnsEmptyForNoPoints() {
        let classes = classifier.classify([])

        #expect(classes.isEmpty)
    }

    @Test func handlesDuplicateDistanceAsFlat() {
        let points = [
            point(altitude: 100, distance: 50),
            point(altitude: 120, distance: 50)
        ]

        let classes = classifier.classify(points)

        #expect(classes.count == 1)
        #expect(classes[0] == .flat)
    }

    @Test func handlesVeryShortDistanceAsFlat() {
        let points = [
            point(altitude: 100, distance: 0),
            point(altitude: 200, distance: 0.3)
        ]

        let classes = classifier.classify(points)

        #expect(classes.count == 1)
        #expect(classes[0] == .flat)
    }

    @Test func smoothingReducesNoise() {
        let classifier = GradientClassifier(smoothingWindow: 5)

        let points = [
            point(altitude: 100, distance: 0),
            point(altitude: 130, distance: 10),
            point(altitude: 100, distance: 20),
            point(altitude: 100, distance: 30),
            point(altitude: 100, distance: 40),
            point(altitude: 100, distance: 50)
        ]

        let unsmoothed = GradientClassifier(
            smoothingWindow: 1
        ).gradients(points)
        let smoothed = classifier.gradients(points)

        let unsmoothedMax = unsmoothed
            .map { abs($0) }.max() ?? 0
        let smoothedMax = smoothed
            .map { abs($0) }.max() ?? 0

        #expect(smoothedMax < unsmoothedMax)
    }

    @Test func gradientsMatchesClassifyCount() {
        let points = [
            point(altitude: 100, distance: 0),
            point(altitude: 110, distance: 100),
            point(altitude: 105, distance: 200),
            point(altitude: 120, distance: 300)
        ]

        let gradients = classifier.gradients(points)
        let classes = classifier.classify(points)

        #expect(gradients.count == classes.count)
        #expect(gradients.count == points.count - 1)
    }

    @Test func classifiesMixedTerrain() {
        let points = [
            point(altitude: 100, distance: 0),
            point(altitude: 115, distance: 100),
            point(altitude: 116, distance: 200),
            point(altitude: 100, distance: 300)
        ]

        let classes = GradientClassifier(
            smoothingWindow: 1
        ).classify(points)

        #expect(classes.count == 3)
        #expect(classes[0] == .steepClimb)
        #expect(classes[1] == .flat)
        #expect(classes[2] == .steepDescent)
    }

    @Test func thresholdsMatchDocumentation() {
        #expect(
            GradientClassifier.steepDescentThreshold == -8.0
        )
        #expect(
            GradientClassifier.descentThreshold == -3.0
        )
        #expect(
            GradientClassifier.moderateClimbThreshold == 3.0
        )
        #expect(
            GradientClassifier.steepClimbThreshold == 8.0
        )
    }

    @Test func minimumSmoothingWindowIsOne() {
        let classifier = GradientClassifier(
            smoothingWindow: 0
        )
        #expect(classifier.smoothingWindow == 1)

        let negativeClassifier = GradientClassifier(
            smoothingWindow: -5
        )
        #expect(negativeClassifier.smoothingWindow == 1)
    }
}
