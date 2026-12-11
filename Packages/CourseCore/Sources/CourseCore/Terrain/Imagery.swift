import CoreGraphics
import Foundation
import ImageIO

public extension TerrainProvider {
    /// Sentinel-2 cloudless 2016 by EOX (CC BY 4.0), 10 m per pixel. Optional 3D satellite layer.
    /// Before an App Store release, confirm with EOX that serving these tiles commercially needs
    /// no separate licence; swapping providers needs no other change.
    static let sentinelCloudless2016 = TerrainProvider(
        id: "eox-s2cloudless-2016",
        urlTemplate: "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless_3857/default/g/{z}/{y}/{x}.jpg",
        maximumZoom: 14,
        formatVersion: 1,
        attribution: "Sentinel-2 cloudless – https://s2maps.eu by EOX IT Services GmbH "
            + "(Contains modified Copernicus Sentinel data 2016)"
    )
}

/// Satellite colours composited from decoded tiles; sampled per texture pixel.
public struct ImageryRaster: TerrainImagery {
    public struct Tile: Sendable {
        let size: Int
        let rgb: [UInt8]
    }

    public let zoom: Int
    let tiles: [TileCoordinate: Tile]

    public func colour(atUnit unit: SIMD2<Double>) -> SIMD3<Double>? {
        let tile = TileCoordinate.containing(unit, zoom: zoom)
        guard let pixels = tiles[tile] else { return nil }
        let local = tile.local(unit)
        let column = min(max(Int(local.x * Double(pixels.size)), 0), pixels.size - 1)
        let row = min(max(Int(local.y * Double(pixels.size)), 0), pixels.size - 1)
        let index = (row * pixels.size + column) * 3
        return SIMD3(Double(pixels.rgb[index]), Double(pixels.rgb[index + 1]), Double(pixels.rgb[index + 2]))
    }

    /// Decodes a JPEG/PNG tile to RGB. Nil for unreadable or non-square images.
    public static func decode(_ data: Data) -> Tile? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == image.height, image.width > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let size = image.width
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard drawn else { return nil }
        var rgb = [UInt8](repeating: 0, count: size * size * 3)
        for pixel in 0 ..< size * size {
            rgb[pixel * 3] = rgba[pixel * 4]
            rgb[pixel * 3 + 1] = rgba[pixel * 4 + 1]
            rgb[pixel * 3 + 2] = rgba[pixel * 4 + 2]
        }
        return Tile(size: size, rgb: rgb)
    }
}

/// Loads satellite tiles for a course's terrain extent through the shared tile store, so they
/// can be kept offline with the course like elevation tiles.
public struct ImageryLoader: Sendable {
    public let provider: TerrainProvider
    public let store: TileStore
    private let fetcher: any TileFetcher

    public init(
        provider: TerrainProvider = .sentinelCloudless2016,
        store: TileStore,
        fetcher: any TileFetcher = URLSessionTileFetcher()
    ) {
        self.provider = provider
        self.store = store
        self.fetcher = fetcher
    }

    /// Zoom whose tiles give at least `pixels` across the extent's longer side.
    public func zoom(for extent: TerrainExtent, pixels: Int = 1024) -> Int {
        let side = max(extent.size.x, extent.size.y)
        let needed = Double(pixels) / 256 / max(side, 1e-12)
        return min(max(Int(ceil(log2(needed))), 0), provider.maximumZoom)
    }

    public func load(_ extent: TerrainExtent) async throws -> (raster: ImageryRaster, keys: Set<TileKey>) {
        let zoom = zoom(for: extent)
        let tiles = TileCoordinate.covering(minimum: extent.minimum, maximum: extent.maximum, zoom: zoom)
        var decoded: [TileCoordinate: ImageryRaster.Tile] = [:]
        var keys: Set<TileKey> = []
        for tile in tiles {
            try Task.checkCancellation()
            let key = TileKey(provider: provider, tile: tile)
            var data = await store.data(for: key)
            if data == nil, let url = provider.url(for: tile) {
                let fetched = try await fetcher.data(from: url)
                try? await store.insert(fetched, for: key)
                data = fetched
            }
            if let data, let pixels = ImageryRaster.decode(data) {
                decoded[tile] = pixels
                keys.insert(key)
            }
        }
        return (ImageryRaster(zoom: zoom, tiles: decoded), keys)
    }
}
