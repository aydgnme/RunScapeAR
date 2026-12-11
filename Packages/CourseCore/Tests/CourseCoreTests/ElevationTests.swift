@testable import CourseCore
import Foundation
import Testing

struct ElevationValidatorTests {
    let validator = ElevationValidator(thresholds: .standard)

    private func samples(_ elevations: [Double?], spacing: Double = 20) -> [CourseSample] {
        elevations.enumerated().map { index, elevation in
            CourseSample(
                coordinate: Coordinate(latitude: 46, longitude: 10),
                elevation: elevation,
                distance: Double(index) * spacing
            )
        }
    }

    @Test func removesAnIsolatedSpikeButKeepsItsNeighbours() {
        let cleaned = validator.clean(samples([1000, 1001, 1200, 1002, 1003]))
        #expect(cleaned == [1000, 1001, nil, 1002, 1003])
    }

    @Test func aFirstPointSpikeIsRemovedToo() {
        let cleaned = validator.clean(samples([1500, 1000, 1001, 1002, 1003, 1004]))
        #expect(cleaned.first == .some(nil))
        #expect(cleaned.dropFirst().allSatisfy { $0 != nil })
    }

    @Test func aConsistentStepIsARealStepNotASpike() {
        let input: [Double?] = [1000, 1000, 1000, 1060, 1060, 1060, 1060, 1060, 1060]
        let cleaned = validator.clean(samples(input))
        #expect(cleaned == input)
    }

    @Test func outOfRangeAndMissingValuesBecomeNilNeverInvented() {
        let cleaned = validator.clean(samples([1000, nil, 99999, -9000, 1001]))
        #expect(cleaned == [1000, nil, nil, nil, 1001])
    }

    @Test func usableOnlyWhenNinetyPercentOfSamplesHaveElevation() {
        let mostly = [Double?](repeating: 1000, count: 9) + [nil]
        let half = [Double?](repeating: 1000, count: 5) + [Double?](repeating: nil, count: 5)
        #expect(validator.isUsable(mostly))
        #expect(!validator.isUsable(half))
        #expect(!validator.isUsable([]))
    }
}

struct ElevationProfileTests {
    @Test func resamplesEveryTwentyMetresAndEndsAtCourseLength() throws {
        let profile = try #require(ProfileBuilder(thresholds: .standard).build(
            distances: [0, 35, 70, 101],
            elevations: [100, 110, 120, 130],
            source: .gpx
        ))
        #expect(profile.distances == [0, 20, 40, 60, 80, 100, 101])
        #expect(profile.length == 101)
        #expect(abs(profile.elevation(atDistance: 35) - 110) < 1e-9)
    }

    @Test func bridgesGapsByInterpolationAndExtendsTheEnds() throws {
        let profile = try #require(ProfileBuilder(thresholds: .standard).build(
            distances: [0, 20, 40, 60, 80],
            elevations: [nil, 100, nil, 120, nil],
            source: .gpx
        ))
        #expect(profile.elevations == [100, 100, 110, 120, 120])
    }

    @Test func gpsNoiseOnFlatGroundAddsNoGain() throws {
        let noisy = (0 ..< 500).map { 1000 + ($0.isMultiple(of: 2) ? 1.2 : -1.2) }
        let profile = try #require(Fixture.profile(noisy))
        #expect(profile.gain == 0)
        #expect(profile.loss == 0)
    }

    @Test func realClimbGainSurvivesTheDeadband() throws {
        let elevations = Fixture.flat(1000, count: 10) + Fixture.ramp(from: 1000, gradient: 10, count: 100)
        let profile = try #require(Fixture.profile(elevations))
        #expect(abs(profile.gain - 200) < 3)
        #expect(profile.minimum == 1000)
        #expect(abs(profile.maximum - 1200) < 1e-9)
    }

    @Test func needsAtLeastTwoKnownElevations() {
        let builder = ProfileBuilder(thresholds: .standard)
        #expect(builder.build(distances: [0, 20], elevations: [nil, 5], source: .gpx) == nil)
        #expect(builder.build(distances: [0, 0], elevations: [1, 2], source: .gpx) == nil)
    }
}
