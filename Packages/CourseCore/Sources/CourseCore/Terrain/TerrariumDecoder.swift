import CoreGraphics
import Foundation
import ImageIO

/// Decodes a 256×256 Mapzen/Tilezen "terrarium" PNG tile into metres.
/// Pure and thread-safe: safe to call off the main actor.
public struct TerrariumDecoder: Sendable {
    public enum DecodeError: Error, Equatable {
        case unreadableImage
        case unexpectedSize
        case invalidSamples
    }

    public static let tileSize = 256

    public init() {}

    public func decode(_ data: Data) throws -> TerrainHeightGrid {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw DecodeError.unreadableImage }
        guard image.width == Self.tileSize, image.height == Self.tileSize else {
            throw DecodeError.unexpectedSize
        }
        let pixels = try rgbaPixels(of: image)
        let heights = stride(from: 0, to: pixels.count, by: 4).map {
            TerrainHeightGrid.terrarium(red: pixels[$0], green: pixels[$0 + 1], blue: pixels[$0 + 2])
        }
        guard let grid = TerrainHeightGrid(size: image.width, elevations: heights) else {
            throw DecodeError.invalidSamples
        }
        return grid
    }

    private func rgbaPixels(of image: CGImage) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: buffer.baseAddress, width: image.width, height: image.height,
                      bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { throw DecodeError.unreadableImage }
        return pixels
    }
}
