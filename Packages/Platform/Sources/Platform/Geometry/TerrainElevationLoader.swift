import CoreGraphics
import Foundation
import ImageIO
import MapKit

/// Public Mapzen/AWS bare-earth DEM. No account or API secret is required.
@MainActor
public struct TerrainElevationLoader {
    public init() {}

    public func load(geometry: RouteMapGeometry) async throws -> TerrainHeightGrid {
        let rect = geometry.mapRect
        let zoom = min(14, max(0, Int(floor(log2(MKMapRect.world.width / rect.width)))))
        let count = 1 << zoom
        let tileSpan = MKMapRect.world.width / Double(count)
        var tiles: [String: TerrainHeightGrid] = [:]
        for row in Int(floor(rect.minY / tileSpan)) ... Int(floor(rect.maxY / tileSpan)) {
            for col in Int(floor(rect.minX / tileSpan)) ... Int(floor(rect.maxX / tileSpan)) {
                try Task.checkCancellation()
                let x = (col % count + count) % count
                let y = min(max(row, 0), count - 1)
                let key = "\(x)/\(y)"
                guard tiles[key] == nil else { continue }
                let url = URL(string: "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/\(zoom)/\(key).png")!
                let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 15)
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw TerrainError.unavailable }
                tiles[key] = try decode(data)
            }
        }
        let size = 65
        var heights: [Double] = []
        for row in 0 ..< size {
            for col in 0 ..< size {
                let worldX = rect.minX + Double(col) / Double(size - 1) * rect.width
                let worldY = min(
                    max(rect.minY + Double(row) / Double(size - 1) * rect.height, 0),
                    MKMapRect.world.height - 1
                )
                let rawX = Int(floor(worldX / tileSpan))
                let rawY = Int(floor(worldY / tileSpan))
                let x = (rawX % count + count) % count
                guard let tile = tiles["\(x)/\(rawY)"] else { throw TerrainError.unavailable }
                heights.append(tile.elevation(at: SIMD2(
                    worldX / tileSpan - Double(rawX), worldY / tileSpan - Double(rawY)
                )))
            }
        }
        guard let grid = TerrainHeightGrid(size: size, elevations: heights) else { throw TerrainError.unavailable }
        return grid
    }

    func decode(_ data: Data) throws -> TerrainHeightGrid {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == image.height,
              image.width == 256
        else { throw TerrainError.unavailable }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let decoded = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard decoded else { throw TerrainError.unavailable }
        let heights = stride(from: 0, to: pixels.count, by: 4).map {
            TerrainHeightGrid.terrarium(red: pixels[$0], green: pixels[$0 + 1], blue: pixels[$0 + 2])
        }
        guard let grid = TerrainHeightGrid(size: image.width, elevations: heights) else {
            throw TerrainError.unavailable
        }
        return grid
    }

    enum TerrainError: Error {
        case unavailable
    }
}
