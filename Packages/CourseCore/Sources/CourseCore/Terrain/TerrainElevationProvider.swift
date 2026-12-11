import Foundation

/// Elevation from the terrain model for GPX files without usable elevation (D6 fallback).
/// Samples only the tiles the route touches, at a zoom of ~30 m pixels, so a 200 km course needs
/// tens of tiles rather than a full grid. Throws when a tile can't be loaded (e.g. offline): the
/// analyser then reports elevation as pending instead of inventing numbers.
public struct TerrainElevationProvider: ElevationProvider {
    public let loader: TerrainLoader
    public let zoom: Int

    public init(loader: TerrainLoader, zoom: Int = 12) {
        self.loader = loader
        self.zoom = zoom
    }

    private var level: Int {
        min(zoom, loader.providers.map(\.maximumZoom).max() ?? zoom)
    }

    /// The tiles `elevations(for:)` reads for these coordinates.
    public func tiles(for coordinates: [Coordinate]) -> Set<TileCoordinate> {
        Set(coordinates.map { TileCoordinate.containing(WebMercator.unit($0), zoom: level) })
    }

    public func elevations(for coordinates: [Coordinate]) async throws -> [Double?] {
        let level = level
        let units = coordinates.map(WebMercator.unit)
        let loaded = try await loader.load(Array(tiles(for: coordinates)))
        return units.map { unit in
            let tile = TileCoordinate.containing(unit, zoom: level)
            return loaded.grids[tile]?.elevation(at: tile.local(unit))
        }
    }
}
