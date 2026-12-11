import CoreGraphics
@testable import CourseCore
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

// MARK: - Helpers

enum TerrainFixture {
    /// A 256×256 terrarium PNG of constant elevation (whole metres).
    static func png(elevation: Int) throws -> Data {
        let value = elevation + 32768
        let pixel: [UInt8] = [UInt8(value >> 8), UInt8(value & 0xFF), 0, 255]
        let pixels = Array((0 ..< 256 * 256).map { _ in pixel }.joined())
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let image = try #require(CGImage(
            width: 256, height: 256, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 1024, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    static func directories() -> TileStore.Directories {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        return TileStore.Directories(
            cache: root.appendingPathComponent("cache", isDirectory: true),
            retained: root.appendingPathComponent("retained", isDirectory: true)
        )
    }

    static func key(_ x: Int, provider: TerrainProvider = .awsTerrarium) -> TileKey {
        TileKey(provider: provider, tile: TileCoordinate(zoom: 12, x: x, y: 1))
    }

    static let fallback = TerrainProvider(
        id: "fallback", urlTemplate: "https://fallback.invalid/{z}/{x}/{y}.png", maximumZoom: 15,
        formatVersion: 1, attribution: "test"
    )
}

/// Serves terrarium tiles from memory; counts requests and peak concurrency.
actor StubTileFetcher: TileFetcher {
    private let elevation: Int
    private let failingHosts: Set<String>
    private(set) var requests: [URL] = []
    private(set) var peakConcurrent = 0
    private var running = 0

    init(elevation: Int = 500, failingHosts: Set<String> = []) {
        self.elevation = elevation
        self.failingHosts = failingHosts
    }

    func data(from url: URL) async throws -> Data {
        requests.append(url)
        running += 1
        peakConcurrent = max(peakConcurrent, running)
        defer { running -= 1 }
        try await Task.sleep(for: .milliseconds(5))
        if let host = url.host(), failingHosts.contains(host) {
            throw URLError(.notConnectedToInternet)
        }
        return try TerrainFixture.png(elevation: elevation)
    }
}

// MARK: - Tiles

struct TerrainTileTests {
    @Test func webMercatorRoundTripsAndCentresTheWorld() {
        #expect(WebMercator.unit(Coordinate(latitude: 0, longitude: 0)) == SIMD2(0.5, 0.5))
        let alps = Coordinate(latitude: 46.6, longitude: 12.3)
        let back = WebMercator.coordinate(WebMercator.unit(alps))
        #expect(abs(back.latitude - alps.latitude) < 1e-9)
        #expect(abs(back.longitude - alps.longitude) < 1e-9)
    }

    @Test func tileContainmentAndCoverage() {
        #expect(TileCoordinate.containing(SIMD2(0.5, 0.5), zoom: 1) == TileCoordinate(zoom: 1, x: 1, y: 1))
        #expect(TileCoordinate.containing(SIMD2(1, 1), zoom: 2) == TileCoordinate(zoom: 2, x: 3, y: 3))
        let covering = TileCoordinate.covering(minimum: SIMD2(0.24, 0.24), maximum: SIMD2(0.26, 0.26), zoom: 2)
        #expect(covering.count == 4)
    }

    @Test func providerURLAndCacheKeyNames() {
        let tile = TileCoordinate(zoom: 14, x: 8647, y: 5843)
        let url = TerrainProvider.awsTerrarium.url(for: tile)
        #expect(url?.absoluteString == "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/14/8647/5843.png")
        #expect(TileKey(provider: .awsTerrarium, tile: tile).fileName == "aws-terrarium-v1-14-8647-5843.png")
    }
}

// MARK: - Store

struct TileStoreTests {
    @Test func storesAndReadsTiles() async throws {
        let store = try TileStore(directories: TerrainFixture.directories())
        #expect(await store.data(for: TerrainFixture.key(1)) == nil)
        try await store.insert(Data([1, 2, 3]), for: TerrainFixture.key(1))
        #expect(await store.data(for: TerrainFixture.key(1)) == Data([1, 2, 3]))
    }

    @Test func cacheEvictsLeastRecentlyUsedOverBudget() async throws {
        let directories = TerrainFixture.directories()
        let store = try TileStore(directories: directories, cacheBudgetBytes: 250)
        let blob = Data(repeating: 7, count: 100)
        try await store.insert(blob, for: TerrainFixture.key(1))
        try await store.insert(blob, for: TerrainFixture.key(2))
        let old = Date(timeIntervalSinceNow: -100)
        try FileManager.default.setAttributes(
            [.modificationDate: old],
            ofItemAtPath: directories.cache.appendingPathComponent(TerrainFixture.key(1).fileName).path
        )
        try FileManager.default.setAttributes(
            [.modificationDate: old.addingTimeInterval(10)],
            ofItemAtPath: directories.cache.appendingPathComponent(TerrainFixture.key(2).fileName).path
        )
        _ = await store.data(for: TerrainFixture.key(1)) // touch: key 1 becomes most recent
        try await store.insert(blob, for: TerrainFixture.key(3))
        #expect(await store.data(for: TerrainFixture.key(2)) == nil)
        #expect(await store.data(for: TerrainFixture.key(1)) != nil)
        #expect(await store.data(for: TerrainFixture.key(3)) != nil)
    }

    @Test func retainedTilesAreNeverEvictedAndMarkCourseOffline() async throws {
        let tight = try TileStore(directories: TerrainFixture.directories(), cacheBudgetBytes: 0)
        try await tight.insert(Data([9]), for: TerrainFixture.key(1)) // evicted at once (budget 0)
        #expect(await tight.data(for: TerrainFixture.key(1)) == nil)

        let store = try TileStore(directories: TerrainFixture.directories())
        try await store.insert(Data([9]), for: TerrainFixture.key(1))
        #expect(try await store.retain([TerrainFixture.key(1)], for: "course"))
        #expect(await store.isAvailableOffline(courseID: "course"))
        #expect(await store.cacheByteCount() == 0)
        #expect(await store.retainedByteCount() == 1)
    }

    @Test func incompleteRetentionIsNotOfflineReady() async throws {
        let store = try TileStore(directories: TerrainFixture.directories())
        try await store.insert(Data([1]), for: TerrainFixture.key(1))
        let ready = try await store.retain([TerrainFixture.key(1), TerrainFixture.key(2)], for: "course")
        #expect(!ready)
        #expect(await !store.isAvailableOffline(courseID: "course"))
    }

    @Test func sharedTilesSurviveDeletingOneCourse() async throws {
        let store = try TileStore(directories: TerrainFixture.directories())
        try await store.insert(Data([1]), for: TerrainFixture.key(1))
        try await store.insert(Data([2]), for: TerrainFixture.key(2))
        try await store.retain([TerrainFixture.key(1), TerrainFixture.key(2)], for: "a")
        try await store.retain([TerrainFixture.key(1)], for: "b")
        try await store.release(courseID: "a")
        #expect(await store.isAvailableOffline(courseID: "b"))
        #expect(await store.retainedByteCount() == 1) // key 2 went back to the cache
        #expect(await store.data(for: TerrainFixture.key(2)) == Data([2]))
    }

    @Test func retentionPersistsAcrossLaunches() async throws {
        let directories = TerrainFixture.directories()
        let first = try TileStore(directories: directories)
        try await first.insert(Data([1]), for: TerrainFixture.key(1))
        try await first.retain([TerrainFixture.key(1)], for: "course")
        let second = try TileStore(directories: directories)
        #expect(await second.isAvailableOffline(courseID: "course"))
    }
}

// MARK: - Loader

struct TerrainLoaderTests {
    private let tiles = (0 ..< 6).map { TileCoordinate(zoom: 12, x: 2000 + $0, y: 1400) }

    @Test func fetchesOnceThenServesFromTheStore() async throws {
        let fetcher = StubTileFetcher()
        let store = try TileStore(directories: TerrainFixture.directories())
        let loader = TerrainLoader(store: store, fetcher: fetcher)
        let first = try await loader.load(tiles)
        #expect(first.grids.count == 6)
        #expect(first.grids.values.allSatisfy { $0.minimum == 500 && $0.maximum == 500 })
        #expect(await fetcher.requests.count == 6)
        _ = try await loader.load(tiles)
        #expect(await fetcher.requests.count == 6)
        #expect(await fetcher.peakConcurrent <= 4)
    }

    @Test func fallsBackToTheNextProvider() async throws {
        let fetcher = StubTileFetcher(failingHosts: ["s3.amazonaws.com"])
        let loader = try TerrainLoader(
            providers: [.awsTerrarium, TerrainFixture.fallback],
            store: TileStore(directories: TerrainFixture.directories()),
            fetcher: fetcher
        )
        let loaded = try await loader.load(Array(tiles.prefix(2)))
        #expect(loaded.grids.count == 2)
        #expect(loaded.keys.allSatisfy { $0.providerID == "fallback" })
    }

    @Test func reportsAnUnavailableTileWhenEveryProviderFails() async throws {
        let fetcher = StubTileFetcher(failingHosts: ["s3.amazonaws.com"])
        let loader = try TerrainLoader(store: TileStore(directories: TerrainFixture.directories()), fetcher: fetcher)
        await #expect(throws: TerrainLoadError.unavailable(tiles[0])) {
            try await loader.load([tiles[0]])
        }
    }
}

// MARK: - Height field

struct TerrainHeightFieldTests {
    private let course = [
        Coordinate(latitude: 46.50, longitude: 12.20),
        Coordinate(latitude: 46.52, longitude: 12.30)
    ]

    @Test func extentIsPaddedAndAtLeastTwoHundredMetres() throws {
        let extent = try #require(TerrainExtent(coordinates: course))
        #expect(extent.widthMetres > 7600 * 1.2) // ~7.7 km wide course, padded
        let tiny = try #require(TerrainExtent(coordinates: [course[0], course[0]]))
        #expect(tiny.widthMetres >= 199.9)
        #expect(tiny.heightMetres >= 199.9)
        #expect(TerrainExtent(coordinates: []) == nil)
    }

    @Test func planRespectsBudgetAspectAndZoomCap() throws {
        let extent = try #require(TerrainExtent(coordinates: course))
        let plan = HeightFieldPlanner().plan(extent, maximumZoom: 15)
        #expect(plan.columns * plan.rows <= 65000)
        let gridAspect = Double(plan.columns - 1) / Double(plan.rows - 1)
        let extentAspect = extent.size.x / extent.size.y
        #expect(abs(gridAspect - extentAspect) / extentAspect < 0.05)
        #expect((0 ... 15).contains(plan.zoom))
        #expect(!plan.tiles.isEmpty)
        #expect(HeightFieldPlanner().plan(extent, maximumZoom: 3).zoom == 3)
    }

    @Test func buildsFromTilesAndFailsWhenATileIsMissing() throws {
        let extent = try #require(TerrainExtent(coordinates: course))
        let plan = HeightFieldPlanner(vertexBudget: 400).plan(extent, maximumZoom: 15)
        let flat = try #require(TerrainHeightGrid(size: 2, elevations: [700, 700, 700, 700]))
        let grids = Dictionary(uniqueKeysWithValues: plan.tiles.map { ($0, flat) })
        let field = try #require(TerrainHeightField.build(plan, grids: grids))
        #expect(field.minimum == 700)
        #expect(field.maximum == 700)
        #expect(TerrainHeightField.build(plan, grids: grids.filter { $0.key != plan.tiles[0] }) == nil)
    }

    @Test func samplingFollowsTheMeshDiagonalThroughSaddles() throws {
        let extent = TerrainExtent(minimum: SIMD2(0.5, 0.5), maximum: SIMD2(0.6, 0.6))
        let field = try #require(TerrainHeightField(extent: extent, columns: 2, rows: 2, elevations: [0, 0, 0, 100]))
        #expect(abs(field.elevation(atUnit: SIMD2(0.55, 0.55))) < 1e-9) // on the diagonal: both triangles give 0
        #expect(abs(field.elevation(atUnit: SIMD2(0.575, 0.575)) - 50) < 1e-9)
    }
}

// MARK: - Texture

struct TerrainTextureTests {
    private func field(size: Int = 33, _ elevations: (Int, Int) -> Double) throws -> TerrainHeightField {
        let extent = TerrainExtent(minimum: SIMD2(0.53, 0.35), maximum: SIMD2(0.5302, 0.3501))
        let values = (0 ..< size).flatMap { row in (0 ..< size).map { elevations($0, row) } }
        return try #require(TerrainHeightField(extent: extent, columns: size, rows: size, elevations: values))
    }

    @Test func flatTerrainIsEvenlyLitWithoutContours() throws {
        let texture = try TerrainTextureRenderer(maximumSide: 64).render(field { _, _ in 1200 })
        #expect(texture.contourInterval == nil)
        #expect(texture.width == 64)
        #expect(texture.height == 32) // 2:1 extent
        #expect(Array(texture.rgba[0 ..< 4]) == [0xF3, 0xF1, 0xE8, 0xFF])
        #expect(stride(from: 0, to: texture.rgba.count, by: 4).allSatisfy { texture.rgba[$0] == 0xF3 })
    }

    @Test func slopesGetShadeAndRealElevationContours() throws {
        let texture = try TerrainTextureRenderer(maximumSide: 128).render(field { column, _ in Double(column) * 40 })
        #expect(texture.contourInterval == 100) // relief 1,280 m
        let contourPixels = stride(from: 0, to: texture.rgba.count, by: 4).filter { texture.rgba[$0] == 0xA8 }.count
        #expect(contourPixels > 0)
    }

    @Test func indexContoursGetReadableLabels() throws {
        // Gentle east-facing slope: 4 m per column, 128 m relief → 50 m contours, index every 100 m.
        let texture = try TerrainTextureRenderer(maximumSide: 512)
            .render(field { column, _ in 1000 + Double(column) * 4 })
        #expect(!texture.contourLabels.isEmpty)
        for label in texture.contourLabels {
            #expect(label.elevation.truncatingRemainder(dividingBy: 100) == 0, "only index contours are labelled")
            #expect(abs(label.angle) <= .pi / 2 + 1e-9, "never upside down")
        }
        #expect(try TerrainTextureRenderer(maximumSide: 64).render(field { _, _ in 1200 }).contourLabels.isEmpty)
    }

    @Test func imageryReplacesTheHillshadeWhereItCovers() throws {
        struct Solid: TerrainImagery {
            func colour(atUnit unit: SIMD2<Double>) -> SIMD3<Double>? {
                SIMD3(10, 120, 30)
            }
        }
        let texture = try TerrainTextureRenderer(maximumSide: 64).render(field { _, _ in 1200 }, imagery: Solid())
        #expect(texture.usesImagery)
        #expect(Array(texture.rgba[0 ..< 3]) == [10, 120, 30])
        let plain = try TerrainTextureRenderer(maximumSide: 64).render(field { _, _ in 1200 })
        #expect(!plain.usesImagery)
    }

    @Test func contourIntervalFollowsRelief() {
        #expect(TerrainTextureRenderer.contourInterval(relief: 30) == nil)
        #expect(TerrainTextureRenderer.contourInterval(relief: 600) == 50)
        #expect(TerrainTextureRenderer.contourInterval(relief: 2400) == 100)
    }
}

// MARK: - Mesh

struct MeshGeometryTests {
    private let extent = TerrainExtent(minimum: SIMD2(0.5340, 0.3600), maximum: SIMD2(0.5342, 0.3602))

    private func field(columns: Int = 9, rows: Int = 9, slope: Double = 10) throws -> TerrainHeightField {
        let values = (0 ..< rows).flatMap { _ in (0 ..< columns).map { 1000 + Double($0) * slope } }
        return try #require(TerrainHeightField(extent: extent, columns: columns, rows: rows, elevations: values))
    }

    @Test func terrainMeshHasSurfaceAndSkirtWithValidIndices() throws {
        let field = try field()
        let frame = CourseFrame(extent: extent, elevationRange: field.minimum ... field.maximum)
        let mesh = TerrainGeometryBuilder().build(field, frame: frame)
        let perimeter = 2 * (field.columns + field.rows) - 4
        #expect(mesh.vertexCount == field.columns * field.rows + perimeter * 2)
        #expect(mesh.indices.allSatisfy { Int($0) < mesh.vertexCount })
        #expect(mesh.normals.count == mesh.vertexCount)
        #expect(mesh.normals.prefix(field.columns * field.rows).allSatisfy { $0.y > 0 })
        #expect(mesh.positions.prefix(field.columns * field.rows).allSatisfy { $0.y >= frame.baseThickness })
    }

    @Test func exaggerationIsThreeUnlessReliefWouldDominateTheModel() {
        let gentle = CourseFrame(extent: extent, elevationRange: 1000 ... 1010)
        #expect(gentle.verticalExaggeration == 3)
        let alpine = CourseFrame(extent: extent, elevationRange: 0 ... 3000)
        #expect(alpine.verticalExaggeration < 3)
        let relief = Float(3000 / alpine.metresPerModelUnit * alpine.verticalExaggeration)
        #expect(relief <= 0.35 * alpine.modelSize + 1e-5)
    }

    @Test func routeTopologyIsTheSameOnFlatAndTerrainSoSettleIsABlend() throws {
        let field = try field(slope: 5)
        let frame = CourseFrame(extent: extent, elevationRange: field.minimum ... field.maximum)
        let centre = extent.centre
        let line = RenderLine(vertices: (0 ..< 5).map { index in
            RenderLine.Vertex(
                coordinate: Coordinate(
                    latitude: centre.latitude,
                    longitude: centre.longitude + Double(index) * 0.00005
                ),
                distance: Double(index) * 4
            )
        })
        let builder = RouteRibbonBuilder()
        let flat = builder.build(
            line: line, profile: nil, frame: frame, surface: FlatSurface(level: frame.baseThickness)
        )
        let draped = builder.build(
            line: line, profile: nil, frame: frame, surface: TerrainSurface(field: field, frame: frame)
        )
        #expect(flat.indices == draped.indices)
        #expect(flat.vertexCount == draped.vertexCount)
        #expect(flat.vertexCount == 5 * builder.sides)
        #expect(flat.positions != draped.positions)
        #expect(flat.colors.allSatisfy { $0 == GradientBand.pendingColor })
    }

    @Test func routeColoursFollowTheProfileGradient() throws {
        let profile = try #require(Fixture.profile([1000] + Fixture.ramp(from: 1000, gradient: 12, count: 20)))
        let field = try field()
        let frame = CourseFrame(extent: extent, elevationRange: field.minimum ... field.maximum)
        let line = RenderLine(vertices: [0, 200, 400].map { distance in
            RenderLine.Vertex(coordinate: frame.extent.centre, distance: distance)
        })
        let mesh = RouteRibbonBuilder().build(
            line: line, profile: profile, frame: frame, surface: FlatSurface(level: 0)
        )
        #expect(mesh.colors.allSatisfy { $0 == GradientBand.steepClimb.color })
    }

    @Test func gradientBandsMatchTheClimbThresholds() {
        #expect(GradientBand.band(forGradient: 12) == .steepClimb)
        #expect(GradientBand.band(forGradient: 4) == .climb)
        #expect(GradientBand.band(forGradient: 3.9) == .flat)
        #expect(GradientBand.band(forGradient: -4) == .descent)
        #expect(GradientBand.band(forGradient: -9.9) == .descent)
        #expect(GradientBand.band(forGradient: -10) == .steepDescent)
        #expect(GradientBand.band(forGradient: 10) == .steepClimb)
    }
}
