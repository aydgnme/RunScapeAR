import Foundation

/// Network conditions the prefetch policy looks at; the app reads them from NWPathMonitor.
public struct NetworkConditions: Sendable, Equatable {
    public var isOnline: Bool
    /// Cellular or a personal hotspot.
    public var isExpensive: Bool
    /// Low Data Mode.
    public var isConstrained: Bool

    public init(isOnline: Bool, isExpensive: Bool, isConstrained: Bool) {
        self.isOnline = isOnline
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
    }

    public static let offline = NetworkConditions(isOnline: false, isExpensive: false, isConstrained: false)
}

/// When terrain downloads by itself after an import (E8): Wi-Fi only, never in Low Data Mode,
/// and only when the course needs at most `automaticLimitBytes`. Anything else waits for a tap.
public struct PrefetchPolicy: Sendable, Equatable {
    public var automaticLimitBytes: Int

    public init(automaticLimitBytes: Int = 20 * 1024 * 1024) {
        self.automaticLimitBytes = automaticLimitBytes
    }

    public func allowsAutomaticDownload(of bytes: Int, on network: NetworkConditions) -> Bool {
        network.isOnline && !network.isExpensive && !network.isConstrained && bytes <= automaticLimitBytes
    }
}

/// Keeps the terrain a saved course needs on the device until the course is deleted (E8).
/// A course is "available offline" only once every tile it needs is in retained storage.
public struct OfflineTerrain: Sendable {
    public let service: TerrainService
    public let policy: PrefetchPolicy

    public init(service: TerrainService, policy: PrefetchPolicy = PrefetchPolicy()) {
        self.service = service
        self.policy = policy
    }

    private var store: TileStore {
        service.loader.store
    }

    public func isAvailableOffline(_ courseID: String) async -> Bool {
        await store.isAvailableOffline(courseID: courseID)
    }

    /// Bytes still to fetch for this course, counting the elevation tiles a bare GPX needs.
    public func estimatedDownloadBytes(for course: Course) async -> Int {
        await service.estimatedDownloadBytes(for: course)
            + missingElevationTiles(for: course).count * TerrainService.estimatedTileBytes
    }

    /// Downloads (or reuses) every tile the course needs, then retains them for this course.
    /// Returns true when the course is now fully available offline.
    @discardableResult
    public func download(
        _ course: Course,
        progress: (@Sendable (_ fraction: Double) -> Void)? = nil
    ) async throws -> Bool {
        let elevationTiles = elevationTiles(for: course)
        let renderTiles = service.plan(for: course)?.tiles ?? []
        let total = Set(renderTiles).count + elevationTiles.count
        let loaded = try await service.loader.load(renderTiles + Array(elevationTiles)) { done, _ in
            progress?(Double(done) / Double(max(total, 1)))
        }
        try Task.checkCancellation()
        return try await store.retain(loaded.keys, for: course.id)
    }

    /// Keeps tiles the 3D view already loaded (opening a course online makes it offline-ready).
    @discardableResult
    public func keep(_ keys: Set<TileKey>, for course: Course) async throws -> Bool {
        guard !keys.isEmpty else { return false }
        let elevationKeys = await elevationTiles(for: course).asyncCompactMap { tile in
            await firstStoredKey(for: tile)
        }
        return try await store.retain(keys.union(elevationKeys), for: course.id)
    }

    /// Frees the course's offline terrain (tiles other courses use stay).
    public func remove(_ courseID: String) async throws {
        try await store.release(courseID: courseID)
    }

    public func offlineBytes(for courseID: String) async -> Int {
        await store.retainedByteCount(courseID: courseID)
    }

    public func totalOfflineBytes() async -> Int {
        await store.retainedByteCount()
    }

    public func temporaryBytes() async -> Int {
        await store.cacheByteCount()
    }

    public func clearTemporary() async {
        await store.clearCache()
    }

    // MARK: Elevation tiles

    /// A file without its own elevation gets numbers from terrain tiles at the provider's zoom;
    /// those are kept too so the course re-analyses offline.
    private func elevationTiles(for course: Course) -> Set<TileCoordinate> {
        guard course.elevationStatus != .available(.gpx) else { return [] }
        let provider = TerrainElevationProvider(loader: service.loader)
        return provider.tiles(for: course.samples.map(\.coordinate))
    }

    private func missingElevationTiles(for course: Course) async -> [TileCoordinate] {
        var missing: [TileCoordinate] = []
        for tile in elevationTiles(for: course) where await firstStoredKey(for: tile) == nil {
            missing.append(tile)
        }
        return missing
    }

    private func firstStoredKey(for tile: TileCoordinate) async -> TileKey? {
        for provider in service.loader.providers {
            let key = TileKey(provider: provider, tile: tile)
            if await store.contains(key) {
                return key
            }
        }
        return nil
    }
}

private extension Set {
    func asyncCompactMap<Result>(_ transform: (Element) async -> Result?) async -> Set<Result> {
        var results = Set<Result>()
        for element in self {
            if let value = await transform(element) {
                results.insert(value)
            }
        }
        return results
    }
}
