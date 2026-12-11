@testable import CourseCore
import Foundation
import Testing

/// Benchmark harness for the eng-review acceptance set (500 / 3k / 15k points, ~200 km).
/// Off by default; run with `RUN_COURSE_BENCHMARKS=1 swift test --package-path Packages/CourseCore`.
/// Work runs in a detached task, i.e. never on the main actor. Numbers are printed, not asserted:
/// simulator/Mac timings are only a guide; device numbers are recorded per milestone.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["RUN_COURSE_BENCHMARKS"] == "1"))
struct CourseBenchmarks {
    @Test(arguments: [(500, 20.0), (3000, 20.0), (15000, 5.0), (40000, 5.0)])
    func importAndAnalyse(points: Int, spacing: Double) async throws {
        let data = Self.hillyGPX(points: points, spacing: spacing)
        let clock = ContinuousClock()
        let (course, elapsed) = try await Task.detached(priority: .userInitiated) {
            var result: Course?
            let duration = try await clock.measure {
                let imported = try CourseImporter().importCourse(data: data, fallbackName: "bench")
                result = await CourseAnalyzer().analyze(imported)
            }
            return (result, duration)
        }.value
        let analysed = try #require(course)
        print(
            "BENCH points=\(points) km=\(Int(analysed.distance / 1000)) "
                + "bytes=\(data.count) time=\(elapsed) climbs=\(analysed.climbs.count) "
                + "renderVertices=\(analysed.renderLine.vertices.count)"
        )
        #expect(analysed.renderLine.vertices.count <= AnalysisThresholds.standard.maximumRenderPoints)
    }

    /// Full-size terrain path (65k-vertex field, 1024 px texture, mesh) from synthetic tiles.
    @Test func terrainFieldTextureAndMesh() async throws {
        let course = [Coordinate(latitude: 46.5, longitude: 12.1), Coordinate(latitude: 46.7, longitude: 12.4)]
        let extent = try #require(TerrainExtent(coordinates: course))
        let plan = HeightFieldPlanner().plan(extent, maximumZoom: 15)
        let relief = try #require(TerrainHeightGrid(size: 2, elevations: [1200, 2400, 1800, 3000]))
        let grids = Dictionary(uniqueKeysWithValues: plan.tiles.map { ($0, relief) })
        let clock = ContinuousClock()
        let result = await Task.detached(priority: .userInitiated) {
            var field: TerrainHeightField?
            let fieldTime = clock.measure { field = TerrainHeightField.build(plan, grids: grids) }
            guard let field else { return "missing tiles" }
            var vertices = 0
            let textureTime = clock.measure { _ = TerrainTextureRenderer().render(field) }
            let meshTime = clock.measure {
                let frame = CourseFrame(extent: extent, elevationRange: field.minimum ... field.maximum)
                vertices = TerrainGeometryBuilder().build(field, frame: frame).vertexCount
            }
            return "grid=\(plan.columns)x\(plan.rows) tiles=\(plan.tiles.count) zoom=\(plan.zoom) "
                + "field=\(fieldTime) texture=\(textureTime) mesh=\(meshTime) vertices=\(vertices)"
        }.value
        print("BENCH terrain \(result)")
    }

    /// Rolling mountain profile with GPS-like noise, winding slightly east and west.
    static func hillyGPX(points: Int, spacing: Double) -> Data {
        var xml = "<gpx><trk><name>Bench</name><trkseg>"
        xml.reserveCapacity(points * 90)
        for index in 0 ..< points {
            let metres = Double(index) * spacing
            let latitude = 46 + metres / Fixture.metresPerDegreeLatitude
            let longitude = 10 + sin(metres / 900) * 0.01
            let noise = Double((index * 7919) % 7) - 3
            let elevation = 1200 + 400 * sin(metres / 4000) + 80 * sin(metres / 700) + noise
            xml += "<trkpt lat=\"\(latitude)\" lon=\"\(longitude)\"><ele>\(elevation)</ele></trkpt>"
        }
        xml += "</trkseg></trk></gpx>"
        return Data(xml.utf8)
    }
}
