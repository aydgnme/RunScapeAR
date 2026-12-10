@testable import CourseCore
import Foundation
import Testing

struct CourseAnalyzerTests {
    private let climbCourse = Fixture.flat(1000, count: 50) + Fixture.ramp(from: 1000, gradient: 10, count: 50)
        + Fixture.flat(1100, count: 50)

    @Test func gpxElevationDrivesStatsAndClimbs() async throws {
        let course = try await CourseAnalyzer().analyze(Fixture.imported(elevations: climbCourse))
        #expect(course.elevationStatus == .available(.gpx))
        #expect(course.profile?.source == .gpx)
        #expect(course.climbs.count == 1)
        #expect(course.keyClimbs.map(\.id) == course.climbs.map(\.id))
        #expect(course.notableSections.isEmpty)
        #expect(course.isCurrent)
        #expect(course.analysisVersion == AnalysisThresholds.analysisVersion)
        #expect(abs((course.profile?.gain ?? 0) - 100) < 3)
    }

    @Test func missingElevationWithoutProviderIsPendingAndNeverInvented() async throws {
        let imported = try Fixture.imported(elevations: [Double?](repeating: nil, count: 100))
        let course = await CourseAnalyzer().analyze(imported)
        #expect(course.elevationStatus == .pending)
        #expect(course.profile == nil)
        #expect(course.climbs.isEmpty)
        #expect(course.keyClimbs.isEmpty)
        #expect(course.renderLine.vertices.count >= 2)
        #expect(course.samples.allSatisfy { $0.elevation == nil })
    }

    @Test func unusableGPXElevationFallsBackToTerrainProvider() async throws {
        let half = [Double?](repeating: 1000, count: 50) + [Double?](repeating: nil, count: 50)
        let analyzer = CourseAnalyzer(elevationProvider: StubElevationProvider(behaviour: .constant(500)))
        let course = try await analyzer.analyze(Fixture.imported(elevations: half))
        #expect(course.elevationStatus == .available(.terrain))
        #expect(course.profile?.source == .terrain)
        #expect(course.climbs.count == 1) // +1 m per 20 m = 5 % over ~2 km
    }

    @Test func providerFailureKeepsElevationPending() async throws {
        let analyzer = CourseAnalyzer(elevationProvider: StubElevationProvider(behaviour: .failing))
        let course = try await analyzer.analyze(Fixture.imported(elevations: [Double?](repeating: nil, count: 20)))
        #expect(course.elevationStatus == .pending)
    }

    @Test func providerWithoutCoverageMakesElevationUnavailable() async throws {
        let analyzer = CourseAnalyzer(elevationProvider: StubElevationProvider(behaviour: .uncovered))
        let course = try await analyzer.analyze(Fixture.imported(elevations: [Double?](repeating: nil, count: 20)))
        #expect(course.elevationStatus == .unavailable)
        #expect(course.profile == nil)
    }

    @Test func notableSectionsOnlyWhenNoClimbQualifies() async throws {
        let short = Fixture.flat(200, count: 50) + Fixture.ramp(from: 200, gradient: 15, count: 7)
            + Fixture.flat(221, count: 50)
        let course = try await CourseAnalyzer().analyze(Fixture.imported(elevations: short))
        #expect(course.climbs.isEmpty)
        #expect(course.notableSections.map(\.kind) == [.notableClimb])

        let withClimb = try await CourseAnalyzer().analyze(Fixture.imported(elevations: climbCourse))
        #expect(withClimb.notableSections.isEmpty)
    }

    @Test func keyClimbsAreRankedByScoreAndNeverPadded() async throws {
        // (gradient %, points): scores ≈ 500, 864, 200, 900, 384.
        let specs: [(Double, Int)] = [(10, 25), (12, 30), (5, 40), (15, 20), (8, 30)]
        var elevations: [Double] = [1000]
        for (gradient, count) in specs {
            elevations += Fixture.ramp(from: elevations[elevations.count - 1], gradient: gradient, count: count)
            elevations += Fixture.ramp(from: elevations[elevations.count - 1], gradient: -15, count: 10)
        }
        let course = try await CourseAnalyzer().analyze(Fixture.imported(elevations: elevations))
        #expect(course.climbs.map(\.number) == [1, 2, 3, 4, 5])
        #expect(course.keyClimbs.map(\.number) == [4, 2, 1])

        let twoClimbs = Array(elevations.prefix(1 + 25 + 10 + 30 + 10))
        let shorter = try await CourseAnalyzer().analyze(Fixture.imported(elevations: twoClimbs))
        #expect(shorter.keyClimbs.count == 2)
    }
}

struct RenderLineTests {
    @Test func straightTrackSimplifiesToItsEndsAndMapsDistancesExactly() throws {
        let imported = try Fixture.imported(elevations: Fixture.flat(1000, count: 101))
        let line = LineSimplifier(thresholds: .standard).simplify(imported.samples)
        #expect(line.vertices.count == 2)
        #expect(line.vertices.first?.coordinate == imported.samples.first?.coordinate)
        #expect(line.vertices.last?.coordinate == imported.samples.last?.coordinate)
        let middle = imported.samples[50]
        let mapped = line.coordinate(atDistance: middle.distance)
        #expect(Geodesy.distance(mapped, middle.coordinate) < 0.5)
    }

    @Test func denseWigglyTrackRespectsTheVertexCapAndKeepsEnds() {
        var samples: [CourseSample] = []
        var distance = 0.0
        var previous: Coordinate?
        for index in 0 ..< 15000 {
            let coordinate = Coordinate(
                latitude: 46 + Double(index) * 0.00005,
                longitude: 10 + sin(Double(index) / 3) * 0.002
            )
            if let previous {
                distance += Geodesy.distance(previous, coordinate)
            }
            previous = coordinate
            samples.append(CourseSample(coordinate: coordinate, elevation: 1000, distance: distance))
        }
        let line = LineSimplifier(thresholds: .standard).simplify(samples)
        #expect(line.vertices.count <= AnalysisThresholds.standard.maximumRenderPoints)
        #expect(line.vertices.count > 2)
        #expect(line.vertices.first?.distance == 0)
        #expect(line.vertices.last?.distance == distance)
        #expect(line.vertices.map(\.distance) == line.vertices.map(\.distance).sorted())
    }

    @Test func segmentLookupClampsToTheLine() throws {
        let imported = try Fixture.imported(elevations: Fixture.flat(1000, count: 10))
        let line = LineSimplifier(thresholds: .standard).simplify(imported.samples)
        #expect(line.segmentIndex(atDistance: -50) == 0)
        #expect(line.segmentIndex(atDistance: 1e9) == line.vertices.count - 2)
        #expect(line.coordinate(atDistance: -1) == imported.samples.first?.coordinate)
    }
}
