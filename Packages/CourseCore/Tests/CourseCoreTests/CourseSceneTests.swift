@testable import CourseCore
import Foundation
import simd
import Testing

struct CourseSceneTests {
    private func course() async throws -> Course {
        let elevations = Fixture.flat(1000, count: 20) + Fixture.ramp(from: 1000, gradient: 10, count: 60)
        return try await CourseAnalyzer().analyze(Fixture.imported(elevations: elevations))
    }

    private func field(for course: Course) throws -> TerrainHeightField {
        let extent = try #require(TerrainExtent(coordinates: course.samples.map(\.coordinate)))
        let plan = HeightFieldPlanner(vertexBudget: 900).plan(extent, maximumZoom: 15)
        let slope = try #require(TerrainHeightGrid(size: 2, elevations: [900, 1300, 900, 1300]))
        return try #require(TerrainHeightField.build(plan, grids: Dictionary(uniqueKeysWithValues: plan.tiles.map {
            ($0, slope)
        })))
    }

    @Test func flatStageNeedsNoTerrainAndLiesOnTheBase() async throws {
        let course = try await course()
        let flat = try #require(CourseSceneBuilder().flat(course))
        #expect(flat.terrain == nil)
        #expect(flat.base.vertexCount == 4)
        #expect(flat.routeFlat.vertexCount == course.renderLine.vertices.count * RouteRibbonBuilder().sides)
        let builder = RouteRibbonBuilder()
        let lowest = flat.routeFlat.positions.map(\.y).min() ?? 0
        // A 6-sided tube's lowest vertex is 0.87 × radius below its centre: it rests just above base + lift.
        let floor = flat.frame.baseThickness + builder.lift
        #expect(lowest >= floor - 1e-5)
        #expect(lowest <= floor + builder.radius)
    }

    @Test func terrainStageKeepsHorizontalPositionsAndTopology() async throws {
        let course = try await course()
        let flat = try #require(CourseSceneBuilder().flat(course))
        let field = try field(for: course)
        let staged = CourseSceneBuilder().withTerrain(course, field: field, tileKeys: [])
        let terrain = try #require(staged.terrain)
        #expect(terrain.routeDraped.indices == staged.routeFlat.indices)
        // The route on screen (flat stage) and the terrain stage's flat route line up exactly in x/z.
        for (onScreen, staged) in zip(flat.routeFlat.positions, staged.routeFlat.positions) {
            #expect(abs(onScreen.x - staged.x) < 1e-5)
            #expect(abs(onScreen.z - staged.z) < 1e-5)
        }
        #expect(terrain.mesh.vertexCount > 0)
        #expect(terrain.texture.width > 0)
    }

    @Test func terrainServiceLoadsTilesAndBuildsTheField() async throws {
        let course = try await course()
        let store = try TileStore(directories: TerrainFixture.directories())
        let service = TerrainService(
            loader: TerrainLoader(store: store, fetcher: StubTileFetcher(elevation: 640)),
            planner: HeightFieldPlanner(vertexBudget: 900)
        )
        let (field, keys) = try await service.field(for: course)
        #expect(field.minimum == 640)
        #expect(field.maximum == 640)
        #expect(!keys.isEmpty)
    }

    @Test func terrainServiceReportsOffline() async throws {
        let course = try await course()
        let service = try TerrainService(loader: TerrainLoader(
            store: TileStore(directories: TerrainFixture.directories()),
            fetcher: StubTileFetcher(failingHosts: ["s3.amazonaws.com"])
        ))
        await #expect(throws: TerrainLoadError.self) {
            _ = try await service.field(for: course)
        }
    }
}

struct SectionGeometryTests {
    private func course() async throws -> Course {
        let elevations = Fixture.flat(1000, count: 20) + Fixture.ramp(from: 1000, gradient: 10, count: 60)
            + Fixture.flat(1118, count: 20)
        return try await CourseAnalyzer().analyze(Fixture.imported(elevations: elevations))
    }

    @Test func sliceKeepsExactEndsOnTheDrawnLine() async throws {
        let line = try await course().renderLine
        let slice = line.slice(from: 500, to: 900)
        #expect(slice.vertices.first?.distance == 500)
        #expect(slice.vertices.last?.distance == 900)
        #expect(slice.vertices.first?.coordinate == line.coordinate(atDistance: 500))
        #expect(slice.vertices.map(\.distance) == slice.vertices.map(\.distance).sorted())
    }

    @Test func highlightAndBoundsCoverTheClimb() async throws {
        let course = try await course()
        let climb = try #require(course.climbs.first)
        let scene = try #require(CourseSceneBuilder().flat(course))
        let sleeve = scene.highlight(climb, on: course.renderLine)
        #expect(sleeve.vertexCount > 0)
        #expect(Set(sleeve.colors) == [PreparedCourseScene.highlightColor])
        let bounds = scene.bounds(of: climb, on: course.renderLine)
        let start = scene.routePoint(on: course.renderLine, atDistance: climb.startDistance)
        let end = scene.routePoint(on: course.renderLine, atDistance: climb.endDistance)
        for point in [start, end] {
            #expect(all(point .>= bounds.minimum - 1e-5))
            #expect(all(point .<= bounds.maximum + 1e-5))
        }
        #expect(bounds.extent() >= 0.05)
    }
}
