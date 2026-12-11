import Foundation

/// Web Mercator in unit space: x and y in 0…1, x east, y south (tile convention).
public enum WebMercator {
    public static let maximumLatitude = 85.05112878

    public static func unit(_ coordinate: Coordinate) -> SIMD2<Double> {
        let latitude = min(max(coordinate.latitude, -maximumLatitude), maximumLatitude) * .pi / 180
        let x = (coordinate.longitude + 180) / 360
        let y = (1 - log(tan(latitude) + 1 / cos(latitude)) / .pi) / 2
        return SIMD2(x, y)
    }

    public static func coordinate(_ unit: SIMD2<Double>) -> Coordinate {
        let longitude = unit.x * 360 - 180
        let latitude = atan(sinh(.pi * (1 - 2 * unit.y))) * 180 / .pi
        return Coordinate(latitude: latitude, longitude: longitude)
    }

    /// Metres on the ground per unit of Web Mercator x at a latitude.
    public static func metresPerUnit(atLatitude latitude: Double) -> Double {
        2 * .pi * Geodesy.earthRadius * cos(latitude * .pi / 180)
    }
}

public struct TileCoordinate: Hashable, Sendable, Comparable {
    public let zoom: Int
    public let x: Int
    public let y: Int

    public init(zoom: Int, x: Int, y: Int) {
        self.zoom = zoom
        self.x = x
        self.y = y
    }

    public static func < (lhs: TileCoordinate, rhs: TileCoordinate) -> Bool {
        (lhs.zoom, lhs.y, lhs.x) < (rhs.zoom, rhs.y, rhs.x)
    }

    /// The tile containing a unit-space point (clamped to the world).
    public static func containing(_ unit: SIMD2<Double>, zoom: Int) -> TileCoordinate {
        let count = 1 << zoom
        let x = min(max(Int(floor(unit.x * Double(count))), 0), count - 1)
        let y = min(max(Int(floor(unit.y * Double(count))), 0), count - 1)
        return TileCoordinate(zoom: zoom, x: x, y: y)
    }

    /// All tiles covering a unit-space rectangle at a zoom, row by row.
    public static func covering(minimum: SIMD2<Double>, maximum: SIMD2<Double>, zoom: Int) -> [TileCoordinate] {
        let low = containing(minimum, zoom: zoom)
        let high = containing(maximum, zoom: zoom)
        return (low.y ... high.y).flatMap { row in
            (low.x ... high.x).map { TileCoordinate(zoom: zoom, x: $0, y: row) }
        }
    }

    /// Position of a unit-space point inside this tile, 0…1 on both axes.
    func local(_ unit: SIMD2<Double>) -> SIMD2<Double> {
        let count = Double(1 << zoom)
        return SIMD2(unit.x * count - Double(x), unit.y * count - Double(y))
    }
}

/// An elevation tile source. Providers are tried in order; the first is the primary.
/// Changing a provider's encoding requires a new `formatVersion` (cache keys include it).
public struct TerrainProvider: Sendable, Equatable {
    public let id: String
    /// URL with `{z}`, `{x}` and `{y}` placeholders.
    public let urlTemplate: String
    public let maximumZoom: Int
    public let formatVersion: Int
    /// Shown in the app's credits.
    public let attribution: String

    public init(id: String, urlTemplate: String, maximumZoom: Int, formatVersion: Int, attribution: String) {
        self.id = id
        self.urlTemplate = urlTemplate
        self.maximumZoom = maximumZoom
        self.formatVersion = formatVersion
        self.attribution = attribution
    }

    /// Public AWS Open Data terrarium tiles (Mapzen/Tilezen sources), no key required.
    /// A second, contracted provider is a tracked follow-up (eng addendum T11): add it after this
    /// one in `TerrainLoader.providers`; nothing else changes.
    public static let awsTerrarium = TerrainProvider(
        id: "aws-terrarium",
        urlTemplate: "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png",
        maximumZoom: 15,
        formatVersion: 1,
        attribution: "Elevation: Mapzen terrain tiles (Tilezen sources) via AWS Open Data"
    )

    public func url(for tile: TileCoordinate) -> URL? {
        URL(string: urlTemplate
            .replacingOccurrences(of: "{z}", with: String(tile.zoom))
            .replacingOccurrences(of: "{x}", with: String(tile.x))
            .replacingOccurrences(of: "{y}", with: String(tile.y)))
    }
}

/// Cache identity of one tile: provider + format version + z/x/y.
public struct TileKey: Hashable, Sendable, Codable, Comparable {
    public let providerID: String
    public let formatVersion: Int
    public let zoom: Int
    public let x: Int
    public let y: Int

    public init(provider: TerrainProvider, tile: TileCoordinate) {
        providerID = provider.id
        formatVersion = provider.formatVersion
        zoom = tile.zoom
        x = tile.x
        y = tile.y
    }

    public var tile: TileCoordinate {
        TileCoordinate(zoom: zoom, x: x, y: y)
    }

    /// Flat, filesystem-safe file name.
    var fileName: String {
        "\(providerID)-v\(formatVersion)-\(zoom)-\(x)-\(y).png"
    }

    public static func < (lhs: TileKey, rhs: TileKey) -> Bool {
        lhs.fileName < rhs.fileName
    }
}
