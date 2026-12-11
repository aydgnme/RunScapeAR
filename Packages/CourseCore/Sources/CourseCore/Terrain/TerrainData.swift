import Foundation

// MARK: - Store

/// Two-tier on-disk tile storage (eng addendum E4/E8):
/// - **cache**: re-downloadable tiles in a purgeable directory, bounded by `cacheBudgetBytes`, LRU.
/// - **retained**: tiles referenced by saved courses, never auto-evicted. A tile shared by several
///   courses is stored once; deleting a course only releases tiles no other course references.
public actor TileStore {
    public struct Directories: Sendable {
        public let cache: URL
        public let retained: URL

        public init(cache: URL, retained: URL) {
            self.cache = cache
            self.retained = retained
        }

        /// `Caches/Terrain` (purgeable by iOS) and `Application Support/Terrain` (kept, not backed up).
        public static func standard(fileManager: FileManager = .default) throws -> Directories {
            let caches = try fileManager.url(
                for: .cachesDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let support = try fileManager.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            return Directories(
                cache: caches.appendingPathComponent("Terrain", isDirectory: true),
                retained: support.appendingPathComponent("Terrain", isDirectory: true)
            )
        }
    }

    private struct Manifest: Codable {
        var courses: [String: Set<TileKey>] = [:]
    }

    private let directories: Directories
    private let cacheBudgetBytes: Int
    private let manifestURL: URL
    private var manifest: Manifest
    private let fileManager = FileManager.default

    public init(directories: Directories, cacheBudgetBytes: Int = 200 * 1024 * 1024) throws {
        self.directories = directories
        self.cacheBudgetBytes = cacheBudgetBytes
        manifestURL = directories.retained.appendingPathComponent("manifest.json")
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directories.cache, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: directories.retained, withIntermediateDirectories: true)
        var retained = directories.retained
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? retained.setResourceValues(values)
        if let data = try? Data(contentsOf: manifestURL) {
            manifest = (try? JSONDecoder().decode(Manifest.self, from: data)) ?? Manifest()
        } else {
            manifest = Manifest()
        }
    }

    /// Retained copy first, then cache (which refreshes its LRU position).
    public func data(for key: TileKey) -> Data? {
        if let data = try? Data(contentsOf: retainedURL(key)) {
            return data
        }
        let url = cacheURL(key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }

    /// Stores a freshly downloaded tile in the cache, then trims the cache to its budget.
    public func insert(_ data: Data, for key: TileKey) throws {
        guard !fileManager.fileExists(atPath: retainedURL(key).path) else { return }
        try data.write(to: cacheURL(key), options: .atomic)
        evictCache()
    }

    /// Marks tiles as needed by a course and moves any cached ones into retained storage.
    /// Returns true when every tile is now on disk in retained storage ("available offline").
    @discardableResult
    public func retain(_ keys: Set<TileKey>, for courseID: String) throws -> Bool {
        manifest.courses[courseID, default: []].formUnion(keys)
        for key in keys where !fileManager.fileExists(atPath: retainedURL(key).path) {
            let cached = cacheURL(key)
            if fileManager.fileExists(atPath: cached.path) {
                try fileManager.moveItem(at: cached, to: retainedURL(key))
            }
        }
        try saveManifest()
        return isAvailableOffline(courseID: courseID)
    }

    /// True when the tile is on disk (retained or cached), so loading it needs no network.
    public func contains(_ key: TileKey) -> Bool {
        fileManager.fileExists(atPath: retainedURL(key).path) || fileManager.fileExists(atPath: cacheURL(key).path)
    }

    /// Bytes of retained tiles this course uses (shared tiles count for every course using them).
    public func retainedByteCount(courseID: String) -> Int {
        (manifest.courses[courseID] ?? []).reduce(0) { total, key in
            let attributes = try? fileManager.attributesOfItem(atPath: retainedURL(key).path)
            return total + ((attributes?[.size] as? Int) ?? 0)
        }
    }

    /// Empties the purgeable cache; retained (offline) tiles are untouched.
    public func clearCache() {
        let files = (try? fileManager.contentsOfDirectory(at: directories.cache, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            try? fileManager.removeItem(at: file)
        }
    }

    public func isAvailableOffline(courseID: String) -> Bool {
        guard let keys = manifest.courses[courseID], !keys.isEmpty else { return false }
        return keys.allSatisfy { fileManager.fileExists(atPath: retainedURL($0).path) }
    }

    /// Forgets a course. Tiles no other course needs go back to the purgeable cache.
    public func release(courseID: String) throws {
        guard let keys = manifest.courses.removeValue(forKey: courseID) else { return }
        let stillNeeded = manifest.courses.values.reduce(into: Set<TileKey>()) { $0.formUnion($1) }
        for key in keys.subtracting(stillNeeded) {
            let retained = retainedURL(key)
            guard fileManager.fileExists(atPath: retained.path) else { continue }
            try? fileManager.removeItem(at: cacheURL(key))
            try fileManager.moveItem(at: retained, to: cacheURL(key))
        }
        try saveManifest()
        evictCache()
    }

    public func retainedByteCount() -> Int {
        byteCount(in: directories.retained, excluding: manifestURL.lastPathComponent)
    }

    public func cacheByteCount() -> Int {
        byteCount(in: directories.cache, excluding: nil)
    }

    // MARK: Private

    private func cacheURL(_ key: TileKey) -> URL {
        directories.cache.appendingPathComponent(key.fileName)
    }

    private func retainedURL(_ key: TileKey) -> URL {
        directories.retained.appendingPathComponent(key.fileName)
    }

    private func saveManifest() throws {
        try JSONEncoder().encode(manifest).write(to: manifestURL, options: .atomic)
    }

    private struct CachedFile {
        let url: URL
        let size: Int
        let modified: Date
    }

    private func cacheFiles() -> [CachedFile] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? fileManager.contentsOfDirectory(at: directories.cache, includingPropertiesForKeys: keys)) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return CachedFile(
                url: url, size: values.fileSize ?? 0, modified: values.contentModificationDate ?? .distantPast
            )
        }
    }

    private func evictCache() {
        var files = cacheFiles().sorted { $0.modified < $1.modified }
        var total = files.reduce(0) { $0 + $1.size }
        while total > cacheBudgetBytes, !files.isEmpty {
            let oldest = files.removeFirst()
            try? fileManager.removeItem(at: oldest.url)
            total -= oldest.size
        }
    }

    private func byteCount(in directory: URL, excluding name: String?) -> Int {
        let urls = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ??
            []
        return urls.filter { $0.lastPathComponent != name }.reduce(0) { total, url in
            total + ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }
}

// MARK: - Loader

public protocol TileFetcher: Sendable {
    func data(from url: URL) async throws -> Data
}

public struct URLSessionTileFetcher: TileFetcher {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(from url: URL) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

public enum TerrainLoadError: Error, Equatable {
    /// No provider could supply this tile (offline, missing, or undecodable everywhere).
    case unavailable(TileCoordinate)
}

/// Decoded tiles plus the exact cache keys used, so a course can retain them.
public struct LoadedTiles: Sendable {
    public let grids: [TileCoordinate: TerrainHeightGrid]
    public let keys: Set<TileKey>
}

/// Loads elevation tiles: store first, then each provider in order. Decoding runs in child tasks,
/// never on the main actor. Cancellation stops outstanding work.
public struct TerrainLoader: Sendable {
    public let providers: [TerrainProvider]
    public let store: TileStore
    private let fetcher: any TileFetcher
    private let maximumConcurrentRequests: Int

    public init(
        providers: [TerrainProvider] = [.awsTerrarium],
        store: TileStore,
        fetcher: any TileFetcher = URLSessionTileFetcher(),
        maximumConcurrentRequests: Int = 4
    ) {
        self.providers = providers
        self.store = store
        self.fetcher = fetcher
        self.maximumConcurrentRequests = max(1, maximumConcurrentRequests)
    }

    /// Loads every tile; `progress` receives (loaded, total) after each one.
    public func load(
        _ tiles: [TileCoordinate],
        progress: (@Sendable (_ loaded: Int, _ total: Int) -> Void)? = nil
    ) async throws -> LoadedTiles {
        var grids: [TileCoordinate: TerrainHeightGrid] = [:]
        var keys: Set<TileKey> = []
        let unique = Set(tiles).sorted()
        try await withThrowingTaskGroup(of: LoadedTile.self) { group in
            var pending = unique[...]
            func startNext() {
                guard let tile = pending.popFirst() else { return }
                group.addTask { try await loadOne(tile) }
            }
            for _ in 0 ..< maximumConcurrentRequests {
                startNext()
            }
            while let loaded = try await group.next() {
                grids[loaded.tile] = loaded.grid
                keys.insert(loaded.key)
                progress?(grids.count, unique.count)
                startNext()
            }
        }
        return LoadedTiles(grids: grids, keys: keys)
    }

    private struct LoadedTile: Sendable {
        let tile: TileCoordinate
        let grid: TerrainHeightGrid
        let key: TileKey
    }

    private func loadOne(_ tile: TileCoordinate) async throws -> LoadedTile {
        let decoder = TerrariumDecoder()
        for provider in providers {
            let key = TileKey(provider: provider, tile: tile)
            if let data = await store.data(for: key), let grid = try? decoder.decode(data) {
                return LoadedTile(tile: tile, grid: grid, key: key)
            }
        }
        for provider in providers where tile.zoom <= provider.maximumZoom {
            try Task.checkCancellation()
            guard let url = provider.url(for: tile) else { continue }
            let key = TileKey(provider: provider, tile: tile)
            do {
                let data = try await fetcher.data(from: url)
                let grid = try decoder.decode(data)
                try await store.insert(data, for: key)
                return LoadedTile(tile: tile, grid: grid, key: key)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue // next provider
            }
        }
        try Task.checkCancellation()
        throw TerrainLoadError.unavailable(tile)
    }
}
