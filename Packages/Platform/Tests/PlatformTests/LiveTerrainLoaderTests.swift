import Domain
import Foundation
@testable import Platform
import Testing

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["RUN_LIVE_TERRAIN_TEST"] == "1"))
func realAlpineTerrainLoadsFromPublicTiles() async throws {
    let geometry = try #require(RouteMapGeometry(points: [
        TrackPoint(latitude: 45.85, longitude: 6.86, altitude: 2000, distance: 0),
        TrackPoint(latitude: 45.88, longitude: 6.91, altitude: 3000, distance: 5000)
    ]))
    let grid = try await TerrainElevationLoader().load(geometry: geometry)
    #expect(grid.size == 65)
    #expect(grid.minimum > 0)
    #expect(grid.maximum < 9000)
    #expect(grid.maximum - grid.minimum > 500)
}
