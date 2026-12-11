@testable import CourseCore
import Foundation
import Testing

struct SectionDetectorTests {
    let detector = SectionDetector(thresholds: .standard)

    private func climbs(_ elevations: [Double]) throws -> [CourseSection] {
        let profile = try #require(Fixture.profile(elevations))
        return detector.sections(.climb, in: profile, requiring: detector.climbRequirements)
    }

    private func descents(_ elevations: [Double]) throws -> [CourseSection] {
        let profile = try #require(Fixture.profile(elevations))
        return detector.sections(.descent, in: profile, requiring: detector.climbRequirements)
    }

    @Test func measuresASingleClimbFromWhereItStarts() throws {
        // 1 km flat, 1 km at 10 %, 1 km flat.
        let elevations = Fixture.flat(1000, count: 50) + Fixture.ramp(from: 1000, gradient: 10, count: 50)
            + Fixture.flat(1100, count: 50)
        let climb = try #require(try climbs(elevations).first)
        #expect(try climbs(elevations).count == 1)
        #expect(climb.number == 1)
        #expect(climb.startDistance == 980)
        #expect(climb.endDistance == 1980)
        #expect(abs(climb.elevationChange - 100) < 1e-9)
        #expect(abs(climb.averageGradient - 10) < 1e-9)
        #expect(abs(climb.maximumSustainedGradient - 10) < 1e-9)
        #expect(abs(climb.score - 1000) < 1e-6)
    }

    @Test func smallDipsInsideAClimbAreMerged() throws {
        let first = Fixture.ramp(from: 1000, gradient: 10, count: 25) // to 1050
        let dip = Fixture.ramp(from: 1050, gradient: -8, count: 5) // down 8 m
        let second = Fixture.ramp(from: 1042, gradient: 10, count: 25)
        let found = try climbs([1000] + first + dip + second)
        #expect(found.count == 1)
        #expect(found.first.map { abs($0.elevationChange - 92) < 1e-9 } == true)
    }

    @Test func aDeepDipSplitsTwoClimbsNumberedInRouteOrder() throws {
        let first = Fixture.ramp(from: 1000, gradient: 10, count: 25) // 1050
        let drop = Fixture.ramp(from: 1050, gradient: -10, count: 10) // 1030
        let second = Fixture.ramp(from: 1030, gradient: 12, count: 25) // 1090
        let found = try climbs([1000] + first + drop + second)
        #expect(found.map(\.number) == [1, 2])
        #expect(found[0].startDistance < found[1].startDistance)
    }

    @Test func belowThresholdRisesAreNotClimbs() throws {
        let tooSmall = [1000] + Fixture.ramp(from: 1000, gradient: 10, count: 12) // 24 m
        let tooGentle = [1000] + Fixture.ramp(from: 1000, gradient: 2.5, count: 100) // 50 m at 2.5 %
        #expect(try climbs(tooSmall).isEmpty)
        #expect(try climbs(tooGentle).isEmpty)
        #expect(try climbs(Fixture.flat(500, count: 200)).isEmpty)
    }

    @Test func descentsMirrorClimbsWithPositiveNumbers() throws {
        let elevations = Fixture.flat(1500, count: 10) + Fixture.ramp(from: 1500, gradient: -15, count: 40)
        let descent = try #require(try descents(elevations).first)
        #expect(descent.kind == .descent)
        #expect(abs(descent.elevationChange - 120) < 1e-9)
        #expect(abs(descent.averageGradient - 15) < 1e-9)
        #expect(try climbs(elevations).isEmpty)
    }

    @Test func sustainedMaximumFindsTheSteepWallInsideAGentleClimb() throws {
        let gentle = Fixture.ramp(from: 1000, gradient: 5, count: 50) // 1050
        let wall = Fixture.ramp(from: 1050, gradient: 20, count: 15) // 300 m at 20 %
        let after = Fixture.ramp(from: 1110, gradient: 5, count: 50)
        let climb = try #require(try climbs([1000] + gentle + wall + after).first)
        #expect(climb.maximumSustainedGradient > 19.9)
        #expect(climb.maximumSustainedGradient <= 20 + 1e-9)
        #expect(climb.averageGradient < climb.maximumSustainedGradient)
    }

    @Test func shortClimbUsesItsAverageAsSustainedMaximum() throws {
        let short = [1000] + Fixture.ramp(from: 1000, gradient: 25, count: 7) // 140 m, 35 m
        let climb = try #require(try climbs(short).first)
        #expect(abs(climb.maximumSustainedGradient - climb.averageGradient) < 1e-9)
    }
}
