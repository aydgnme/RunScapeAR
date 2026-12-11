@testable import CourseCore
import Foundation
import Testing

struct OfflineTerrainTests {
    private let offline: Set<String> = ["s3.amazonaws.com"]

    private func course() async throws -> Course {
        let elevations = Fixture.flat(1000, count: 20) + Fixture.ramp(from: 1000, gradient: 10, count: 60)
        return try await CourseAnalyzer().analyze(Fixture.imported(elevations: elevations))
    }

    private func service(_ store: TileStore, fetcher: StubTileFetcher) -> TerrainService {
        TerrainService(
            loader: TerrainLoader(store: store, fetcher: fetcher),
            planner: HeightFieldPlanner(vertexBudget: 900)
        )
    }

    @Test func sizeEstimateCountsOnlyMissingTiles() async throws {
        let course = try await course()
        let store = try TileStore(directories: TerrainFixture.directories())
        let terrain = service(store, fetcher: StubTileFetcher(elevation: 700))
        let tiles = try #require(terrain.plan(for: course)).tiles.count
        #expect(await terrain.estimatedDownloadBytes(for: course) == tiles * TerrainService.estimatedTileBytes)
        _ = try await terrain.field(for: course)
        #expect(await terrain.estimatedDownloadBytes(for: course) == 0)
    }

    @Test func progressReportsEveryTile() async throws {
        let course = try await course()
        let store = try TileStore(directories: TerrainFixture.directories())
        let terrain = service(store, fetcher: StubTileFetcher(elevation: 700))
        let seen = ProgressLog()
        let (_, keys) = try await terrain.field(for: course) { loaded, total in
            seen.append(loaded, total)
        }
        #expect(seen.values == Array(1 ... keys.count))
        #expect(seen.totals.allSatisfy { $0 == keys.count })
    }

    @Test func retainedTerrainSurvivesAndIsCountedPerCourse() async throws {
        let course = try await course()
        let store = try TileStore(directories: TerrainFixture.directories())
        let (_, keys) = try await service(store, fetcher: StubTileFetcher(elevation: 700)).field(for: course)
        #expect(try await store.retain(keys, for: course.id))
        #expect(await store.retainedByteCount(courseID: course.id) > 0)
        await store.clearCache()
        #expect(await store.isAvailableOffline(courseID: course.id), "clearing the cache keeps offline terrain")
        // Offline now: the field still builds from retained tiles.
        let offlineTerrain = service(store, fetcher: StubTileFetcher(failingHosts: offline))
        _ = try await offlineTerrain.field(for: course)
    }

    @Test func bareGPXGetsElevationFromTerrainData() async throws {
        let store = try TileStore(directories: TerrainFixture.directories())
        let provider = TerrainElevationProvider(loader: TerrainLoader(
            store: store,
            fetcher: StubTileFetcher(elevation: 640)
        ))
        let bare = try Fixture.imported(elevations: Array(repeating: nil, count: 40))
        let course = await CourseAnalyzer(elevationProvider: provider).analyze(bare)
        #expect(course.elevationStatus == .available(.terrain))
        #expect(course.profile?.minimum == 640)
    }

    @Test func bareGPXOfflineIsPendingNotInvented() async throws {
        let store = try TileStore(directories: TerrainFixture.directories())
        let fetcher = StubTileFetcher(failingHosts: offline)
        let provider = TerrainElevationProvider(loader: TerrainLoader(store: store, fetcher: fetcher))
        let bare = try Fixture.imported(elevations: Array(repeating: nil, count: 40))
        let course = await CourseAnalyzer(elevationProvider: provider).analyze(bare)
        #expect(course.elevationStatus == .pending)
        #expect(course.profile == nil)
    }

    @Test func libraryFillsInPendingElevationOnceItIsKnown() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let tiles = TerrainFixture.directories()
        func analyzer(_ fetcher: StubTileFetcher) throws -> CourseAnalyzer {
            try CourseAnalyzer(elevationProvider: TerrainElevationProvider(
                loader: TerrainLoader(store: TileStore(directories: tiles), fetcher: fetcher)
            ))
        }
        let bare = Fixture.gpx(elevations: Array(repeating: nil, count: 40))
        let offlineLibrary = try CourseLibrary(
            directory: directory,
            analyzer: analyzer(StubTileFetcher(failingHosts: offline))
        )
        let entry = try await offlineLibrary.importFile(data: bare, fallbackName: "Bare").outcome.entry
        #expect(entry.gain == nil)

        let onlineLibrary = try CourseLibrary(directory: directory, analyzer: analyzer(StubTileFetcher(elevation: 640)))
        let course = try await onlineLibrary.course(id: entry.id)
        #expect(course.elevationStatus == .available(.terrain))
        #expect(await onlineLibrary.entries().first?.gain == 0)
    }
}

struct PrefetchPolicyTests {
    private let wifi = NetworkConditions(isOnline: true, isExpensive: false, isConstrained: false)
    private let policy = PrefetchPolicy()

    @Test func wifiUnderTheCapDownloads() {
        #expect(policy.allowsAutomaticDownload(of: 5 * 1024 * 1024, on: wifi))
        #expect(policy.allowsAutomaticDownload(of: policy.automaticLimitBytes, on: wifi))
    }

    @Test func overTheCapWaitsForATap() {
        #expect(!policy.allowsAutomaticDownload(of: policy.automaticLimitBytes + 1, on: wifi))
    }

    @Test func cellularLowDataAndOfflineNeverDownload() {
        var cellular = wifi
        cellular.isExpensive = true
        var lowData = wifi
        lowData.isConstrained = true
        #expect(!policy.allowsAutomaticDownload(of: 1, on: cellular))
        #expect(!policy.allowsAutomaticDownload(of: 1, on: lowData))
        #expect(!policy.allowsAutomaticDownload(of: 1, on: .offline))
    }
}

struct OfflineTerrainRetentionTests {
    private func course(elevations: [Double?]? = nil) async throws -> Course {
        let values = elevations ?? (Fixture.flat(1000, count: 20) + Fixture.ramp(from: 1000, gradient: 10, count: 60))
        return try await CourseAnalyzer().analyze(Fixture.imported(elevations: values))
    }

    private func offline(_ store: TileStore, _ fetcher: StubTileFetcher) -> OfflineTerrain {
        OfflineTerrain(service: TerrainService(
            loader: TerrainLoader(store: store, fetcher: fetcher),
            planner: HeightFieldPlanner(vertexBudget: 900)
        ))
    }

    @Test func downloadMakesTheCourseAvailableOffline() async throws {
        let course = try await course()
        let store = try TileStore(directories: TerrainFixture.directories())
        let terrain = offline(store, StubTileFetcher(elevation: 700))
        #expect(await !terrain.isAvailableOffline(course.id))
        let fractions = ProgressLog()
        #expect(try await terrain.download(course) { fractions.append(Int($0 * 100), 100) })
        #expect(await terrain.isAvailableOffline(course.id))
        #expect(fractions.values.last == 100)
        #expect(await terrain.estimatedDownloadBytes(for: course) == 0)
    }

    @Test func failedDownloadIsNeverMarkedOffline() async throws {
        let course = try await course()
        let store = try TileStore(directories: TerrainFixture.directories())
        let terrain = offline(store, StubTileFetcher(failingHosts: ["s3.amazonaws.com"]))
        await #expect(throws: TerrainLoadError.self) { try await terrain.download(course) }
        #expect(await !terrain.isAvailableOffline(course.id))
    }

    @Test func sharedTilesSurviveDeletingTheOtherCourse() async throws {
        let first = try await course()
        let second = try await course(elevations: Fixture.flat(1000, count: 20) + Fixture.ramp(
            from: 1000,
            gradient: 8,
            count: 60
        ))
        let store = try TileStore(directories: TerrainFixture.directories())
        let terrain = offline(store, StubTileFetcher(elevation: 700))
        try await terrain.download(first)
        let (_, keys) = try await terrain.service.field(for: second)
        #expect(try await terrain.keep(keys, for: second))
        try await terrain.remove(first.id)
        #expect(await !terrain.isAvailableOffline(first.id))
        #expect(await terrain.isAvailableOffline(second.id), "tiles the other course needs stay retained")
    }

    @Test func bareGPXKeepsItsElevationTilesToo() async throws {
        let store = try TileStore(directories: TerrainFixture.directories())
        let fetcher = StubTileFetcher(elevation: 640)
        let provider = TerrainElevationProvider(loader: TerrainLoader(store: store, fetcher: fetcher))
        let bare = try Fixture.imported(elevations: Array(repeating: nil, count: 40))
        let course = await CourseAnalyzer(elevationProvider: provider).analyze(bare)
        let terrain = offline(store, fetcher)
        try await terrain.download(course)
        await store.clearCache()
        // Offline afterwards: analysis still finds terrain elevation in retained storage.
        let offlineProvider = TerrainElevationProvider(loader: TerrainLoader(
            store: store,
            fetcher: StubTileFetcher(failingHosts: ["s3.amazonaws.com"])
        ))
        let reopened = await CourseAnalyzer(elevationProvider: offlineProvider).analyze(bare)
        #expect(reopened.elevationStatus == .available(.terrain))
    }
}

private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var loaded: [Int] = []
    private var total: [Int] = []

    func append(_ value: Int, _ of: Int) {
        lock.withLock {
            loaded.append(value)
            total.append(of)
        }
    }

    var values: [Int] {
        lock.withLock { loaded }
    }

    var totals: [Int] {
        lock.withLock { total }
    }
}
