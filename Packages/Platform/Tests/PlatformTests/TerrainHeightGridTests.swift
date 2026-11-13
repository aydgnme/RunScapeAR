import CoreGraphics
import Domain
import Foundation
import ImageIO
@testable import Platform
import Testing
import UniformTypeIdentifiers

@Test
func terrariumDecodesSeaLevelMountainsAndNegativeHeights() {
    #expect(TerrainHeightGrid.terrarium(red: 128, green: 0, blue: 0) == 0)
    #expect(TerrainHeightGrid.terrarium(red: 137, green: 219, blue: 68) == 2523.265625)
    #expect(TerrainHeightGrid.terrarium(red: 127, green: 255, blue: 0) == -1)
}

@Test
func terrainSamplingPreservesCornersAndInterpolatesRelief() throws {
    let grid = try #require(TerrainHeightGrid(size: 2, elevations: [0, 100, 200, 300]))
    #expect(grid.elevation(at: SIMD2(0, 0)) == 0)
    #expect(grid.elevation(at: SIMD2(1, 0)) == 100)
    #expect(grid.elevation(at: SIMD2(0, 1)) == 200)
    #expect(grid.elevation(at: SIMD2(1, 1)) == 300)
    #expect(grid.elevation(at: SIMD2(0.5, 0.5)) == 150)
    #expect(grid.elevation(at: SIMD2(-1, 2)) == 200)
    #expect(grid.minimum == 0)
    #expect(grid.maximum == 300)
}

@Test
func terrainRejectsMissingOrInvalidHeightSamples() {
    #expect(TerrainHeightGrid(size: 1, elevations: [0]) == nil)
    #expect(TerrainHeightGrid(size: 2, elevations: [0, 1]) == nil)
    #expect(TerrainHeightGrid(size: 2, elevations: [0, 1, 2, .nan]) == nil)
}

@Test
func terrainRouteSamplingMatchesMeshTriangleInsteadOfCuttingThroughSaddle() throws {
    let grid = try #require(TerrainHeightGrid(size: 2, elevations: [0, 0, 0, 100]))
    #expect(grid.elevation(at: SIMD2(0.5, 0.5)) == 0)
    #expect(grid.elevation(at: SIMD2(0.75, 0.75)) == 50)
}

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

@MainActor
@Test
func terrainPNGDecoderPreservesMetersAndNorthSouthRows() throws {
    let size = 256
    var pixels: [UInt8] = []
    for row in 0 ..< size {
        for _ in 0 ..< size {
            pixels += [128, row < size / 2 ? 10 : 100, 0, 255]
        }
    }
    let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let image = try #require(CGImage(
        width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    ))
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    let grid = try TerrainElevationLoader().decode(data as Data)
    #expect(grid.elevation(at: SIMD2(0.5, 0)) == 10)
    #expect(grid.elevation(at: SIMD2(0.5, 1)) == 100)
}
