import Foundation

/// North-to-south rows of real DEM elevations in meters.
public struct TerrainHeightGrid: Sendable {
    public let size: Int
    public let elevations: [Double]
    public let minimum: Double
    public let maximum: Double

    public init?(size: Int, elevations: [Double]) {
        guard size >= 2, elevations.count == size * size, elevations.allSatisfy(\.isFinite) else { return nil }
        self.size = size
        self.elevations = elevations
        minimum = elevations.min() ?? 0
        maximum = elevations.max() ?? 0
    }

    public static func terrarium(red: UInt8, green: UInt8, blue: UInt8) -> Double {
        Double(red) * 256 + Double(green) + Double(blue) / 256 - 32768
    }

    public func elevation(at point: SIMD2<Double>) -> Double {
        guard point.x.isFinite, point.y.isFinite else { return minimum }
        let x = min(max(point.x, 0), 1) * Double(size - 1)
        let y = min(max(point.y, 0), 1) * Double(size - 1)
        let col = min(Int(x), size - 2)
        let row = min(Int(y), size - 2)
        let dx = x - Double(col)
        let dy = y - Double(row)
        let northWest = elevations[row * size + col]
        let northEast = elevations[row * size + col + 1]
        let southWest = elevations[(row + 1) * size + col]
        let southEast = elevations[(row + 1) * size + col + 1]
        // Match the mesh's diagonal exactly, including saddle-shaped cells.
        if dx + dy <= 1 {
            return northWest + dx * (northEast - northWest) + dy * (southWest - northWest)
        }
        return southEast + (1 - dx) * (southWest - southEast) + (1 - dy) * (northEast - southEast)
    }
}
