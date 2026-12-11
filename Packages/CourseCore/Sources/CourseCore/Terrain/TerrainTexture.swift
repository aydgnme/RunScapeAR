import Foundation
import simd

/// RGBA8 image, row 0 = north edge, ready to upload as a texture by any renderer.
public struct TerrainTexture: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let rgba: [UInt8]
    /// Metres between contour lines, or nil when the relief is too small to draw any.
    public let contourInterval: Double?
    /// Where to print elevations along index contours; the renderer draws the text.
    public let contourLabels: [ContourLabel]
    /// True when the base colour comes from satellite imagery rather than hillshade.
    public let usesImagery: Bool

    public init(
        width: Int,
        height: Int,
        rgba: [UInt8],
        contourInterval: Double?,
        contourLabels: [ContourLabel] = [],
        usesImagery: Bool = false
    ) {
        self.width = width
        self.height = height
        self.rgba = rgba
        self.contourInterval = contourInterval
        self.contourLabels = contourLabels
        self.usesImagery = usesImagery
    }
}

/// An elevation number placed on a contour line, in texture pixels (row 0 = north).
public struct ContourLabel: Sendable, Equatable {
    public let x: Double
    public let y: Double
    /// Metres (real, not exaggerated).
    public let elevation: Double
    /// Radians, along the line, kept between −π/2 and π/2 so the text is never upside down.
    public let angle: Double
}

/// Colour per unit-space point, e.g. composited satellite tiles. Nil where there is no imagery.
public protocol TerrainImagery: Sendable {
    func colour(atUnit unit: SIMD2<Double>) -> SIMD3<Double>?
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

    public func render(_ field: TerrainHeightField, imagery: (any TerrainImagery)? = nil) -> TerrainTexture {
        let (width, height) = dimensions(field.extent)
        let raster = Raster(values: sample(field, width: width, height: height), width: width, height: height)
        let interval = Self.contourInterval(relief: field.maximum - field.minimum)
        let metresPerPixel = field.extent.widthMetres / Double(width)
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        var imageryPixels = 0
        for row in 0 ..< height {
            for column in 0 ..< width {
                let index = row * width + column
                let shade = hillshade(raster, column: column, row: row, spacing: metresPerPixel)
                var colour = Self.shadow + (Self.light - Self.shadow) * shade
                if let imagery {
                    let fraction = SIMD2((Double(column) + 0.5) / Double(width), (Double(row) + 0.5) / Double(height))
                    if let photo = imagery.colour(atUnit: field.extent.minimum + fraction * field.extent.size) {
                        colour = photo
                        imageryPixels += 1
                    }
                }
                if let interval, isContour(raster, column: column, row: row, interval: interval) {
                    // Over imagery, contours are a light veil so the photo stays readable.
                    colour = imagery == nil ? Self.contour : colour * 0.55 + Self.light * 0.45
                }
                rgba[index * 4] = UInt8(colour.x.rounded())
                rgba[index * 4 + 1] = UInt8(colour.y.rounded())
                rgba[index * 4 + 2] = UInt8(colour.z.rounded())
            }
        }
        let labels = interval.map { contourLabels(raster, interval: $0, spacing: metresPerPixel) } ?? []
        return TerrainTexture(
            width: width, height: height, rgba: rgba, contourInterval: interval,
            contourLabels: labels, usesImagery: imageryPixels > width * height / 2
        )
    }

    /// Index contours (every second line) get a number where the lines are far enough apart to
    /// read it; labels keep `minimumGap` pixels from each other and from the edges.
    func contourLabels(_ raster: Raster, interval: Double, spacing: Double) -> [ContourLabel] {
        let indexInterval = interval * 2
        let minimumGap = Double(max(raster.width, raster.height)) / 6
        let margin = 24
        var labels: [ContourLabel] = []
        guard raster.width > margin * 2, raster.height > margin * 2 else { return [] }
        for row in stride(from: margin, to: raster.height - margin, by: 3) {
            for column in stride(from: margin, to: raster.width - margin, by: 3) {
                guard let level = indexCrossing(raster, column: column, row: row, interval: indexInterval)
                else { continue }
                let dzdx = (raster.value(column + 1, row) - raster.value(column - 1, row)) / 2
                let dzdy = (raster.value(column, row + 1) - raster.value(column, row - 1)) / 2
                let slope = (dzdx * dzdx + dzdy * dzdy).squareRoot()
                // Need ≥ 18 px between neighbouring contour lines for the digits to fit.
                guard slope > 0, interval / slope >= 18 else { continue }
                let point = SIMD2(Double(column), Double(row))
                guard labels.allSatisfy({ simd_distance(SIMD2($0.x, $0.y), point) >= minimumGap }) else { continue }
                var angle = atan2(dzdx, -dzdy) // along the line: perpendicular to the gradient
                if angle > .pi / 2 {
                    angle -= .pi
                } else if angle < -.pi / 2 {
                    angle += .pi
                }
                labels.append(ContourLabel(x: point.x, y: point.y, elevation: level, angle: angle))
                if labels.count == 24 {
                    return labels
                }
            }
        }
        return labels
    }

    /// The index-contour elevation crossed between a pixel and its east or south neighbour.
    private func indexCrossing(_ raster: Raster, column: Int, row: Int, interval: Double) -> Double? {
        let here = raster.value(column, row)
        for neighbour in [raster.value(column + 1, row), raster.value(column, row + 1)] {
            let low = min(here, neighbour)
            let high = max(here, neighbour)
            let level = (high / interval).rounded(.down) * interval
            if level > low, level <= high {
                return level
            }
        }
        return nil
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
    struct Raster {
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
