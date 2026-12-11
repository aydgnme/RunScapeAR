import Foundation

/// RGBA8 image, row 0 = north edge, ready to upload as a texture by any renderer.
public struct TerrainTexture: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let rgba: [UInt8]
    /// Metres between contour lines, or nil when the relief is too small to draw any.
    public let contourInterval: Double?
}

/// Procedural topographic texture (eng addendum E7, DESIGN.md §1 Terrain): hillshade lit from the
/// north-west plus contour lines from *real* elevations. No imagery, no licensing, works offline.
public struct TerrainTextureRenderer: Sendable {
    public let maximumSide: Int

    // DESIGN.md: hillshade light #F3F1E8 → shadow #9FA893, contours #A88F6A.
    static let light = SIMD3<Double>(0xF3, 0xF1, 0xE8)
    static let shadow = SIMD3<Double>(0x9F, 0xA8, 0x93)
    static let contour = SIMD3<Double>(0xA8, 0x8F, 0x6A)

    public init(maximumSide: Int = 1024) {
        self.maximumSide = max(2, maximumSide)
    }

    /// 50 m contours, 100 m once the relief exceeds 1,000 m; none when the relief is under 50 m.
    public static func contourInterval(relief: Double) -> Double? {
        if relief < 50 {
            return nil
        }
        return relief > 1000 ? 100 : 50
    }

    public func render(_ field: TerrainHeightField) -> TerrainTexture {
        let (width, height) = dimensions(field.extent)
        let raster = Raster(values: sample(field, width: width, height: height), width: width, height: height)
        let interval = Self.contourInterval(relief: field.maximum - field.minimum)
        let metresPerPixel = field.extent.widthMetres / Double(width)
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for row in 0 ..< height {
            for column in 0 ..< width {
                let index = row * width + column
                let shade = hillshade(raster, column: column, row: row, spacing: metresPerPixel)
                var colour = Self.shadow + (Self.light - Self.shadow) * shade
                if let interval, isContour(raster, column: column, row: row, interval: interval) {
                    colour = Self.contour
                }
                rgba[index * 4] = UInt8(colour.x.rounded())
                rgba[index * 4 + 1] = UInt8(colour.y.rounded())
                rgba[index * 4 + 2] = UInt8(colour.z.rounded())
            }
        }
        return TerrainTexture(width: width, height: height, rgba: rgba, contourInterval: interval)
    }

    private func dimensions(_ extent: TerrainExtent) -> (Int, Int) {
        let aspect = extent.widthMetres / max(extent.heightMetres, .ulpOfOne)
        if aspect >= 1 {
            return (maximumSide, max(2, Int((Double(maximumSide) / aspect).rounded())))
        }
        return (max(2, Int((Double(maximumSide) * aspect).rounded())), maximumSide)
    }

    private func sample(_ field: TerrainHeightField, width: Int, height: Int) -> [Double] {
        var values: [Double] = []
        values.reserveCapacity(width * height)
        for row in 0 ..< height {
            for column in 0 ..< width {
                let fraction = SIMD2((Double(column) + 0.5) / Double(width), (Double(row) + 0.5) / Double(height))
                values.append(field.elevation(atUnit: field.extent.minimum + fraction * field.extent.size))
            }
        }
        return values
    }

    /// Elevations sampled at texture pixel centres, row 0 = north.
    private struct Raster {
        let values: [Double]
        let width: Int
        let height: Int

        /// Clamped to the edges.
        func value(_ column: Int, _ row: Int) -> Double {
            values[min(max(row, 0), height - 1) * width + min(max(column, 0), width - 1)]
        }
    }

    /// Lambertian shade (0…1) with light from azimuth 315°, altitude 45°.
    private func hillshade(_ raster: Raster, column: Int, row: Int, spacing: Double) -> Double {
        let dzdx = (raster.value(column + 1, row) - raster.value(column - 1, row)) / (2 * spacing)
        let dzdy = (raster.value(column, row + 1) - raster.value(column, row - 1)) / (2 * spacing) // +y = south
        // Surface normal with x east, y north, z up.
        let normal = SIMD3(-dzdx, dzdy, 1) / (dzdx * dzdx + dzdy * dzdy + 1).squareRoot()
        let altitude = Double.pi / 4
        let azimuth = 315 * Double.pi / 180 // clockwise from north
        let light = SIMD3(sin(azimuth) * cos(altitude), cos(azimuth) * cos(altitude), sin(altitude))
        let lambert = max(0, (normal * light).sum())
        return min(1, lambert / sin(altitude)) // flat ground = fully lit
    }

    /// A pixel is on a contour when a contour level lies between it and its east or south neighbour.
    private func isContour(_ raster: Raster, column: Int, row: Int, interval: Double) -> Bool {
        let level = { (value: Double) in (value / interval).rounded(.down) }
        let here = level(raster.value(column, row))
        if column + 1 < raster.width, level(raster.value(column + 1, row)) != here {
            return true
        }
        if row + 1 < raster.height, level(raster.value(column, row + 1)) != here {
            return true
        }
        return false
    }
}
