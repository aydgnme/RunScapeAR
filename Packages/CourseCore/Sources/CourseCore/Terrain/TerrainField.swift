import Foundation

/// The padded area of a course in Web Mercator units. Aspect ratio follows the course (E6).
/// Known limitation: courses crossing the antimeridian are not supported by tile coverage yet.
public struct TerrainExtent: Sendable, Equatable {
    public let minimum: SIMD2<Double>
    public let maximum: SIMD2<Double>

    public var size: SIMD2<Double> {
        maximum - minimum
    }

    public var centre: Coordinate {
        WebMercator.coordinate((minimum + maximum) / 2)
    }

    public var metresPerUnit: Double {
        WebMercator.metresPerUnit(atLatitude: centre.latitude)
    }

    public var widthMetres: Double {
        size.x * metresPerUnit
    }

    public var heightMetres: Double {
        size.y * metresPerUnit
    }

    /// Course bounding box, padded by `padding` of its size on each side, each side at least
    /// `minimumSideMetres` long.
    public init?(coordinates: [Coordinate], padding: Double = 0.125, minimumSideMetres: Double = 200) {
        let units = coordinates.filter(\.isValid).map(WebMercator.unit)
        guard let first = units.first else { return nil }
        var low = first
        var high = first
        for unit in units {
            low = pointwiseMin(low, unit)
            high = pointwiseMax(high, unit)
        }
        let centre = (low + high) / 2
        let metres = WebMercator.metresPerUnit(atLatitude: WebMercator.coordinate(centre).latitude)
        let minimumSide = minimumSideMetres / metres
        let half = pointwiseMax((high - low) * (0.5 + padding), SIMD2(repeating: minimumSide / 2))
        minimum = pointwiseMax(centre - half, SIMD2(repeating: 0))
        maximum = pointwiseMin(centre + half, SIMD2(repeating: 1))
    }

    init(minimum: SIMD2<Double>, maximum: SIMD2<Double>) {
        self.minimum = minimum
        self.maximum = maximum
    }

    /// 0…1 position inside the extent (x east, y south).
    func normalized(_ unit: SIMD2<Double>) -> SIMD2<Double> {
        (unit - minimum) / size
    }
}

/// Grid dimensions and tiles for one course, within a vertex budget.
public struct HeightFieldPlan: Sendable, Equatable {
    public let extent: TerrainExtent
    public let columns: Int
    public let rows: Int
    public let zoom: Int
    public let tiles: [TileCoordinate]
}

public struct HeightFieldPlanner: Sendable {
    public let vertexBudget: Int

    public init(vertexBudget: Int = 65000) {
        self.vertexBudget = max(4, vertexBudget)
    }

    /// Columns/rows follow the extent's aspect ratio; zoom is the lowest whose tile pixels are at
    /// least as dense as the grid, capped by the provider.
    public func plan(_ extent: TerrainExtent, maximumZoom: Int) -> HeightFieldPlan {
        let aspect = max(extent.size.x, .ulpOfOne) / max(extent.size.y, .ulpOfOne)
        var columns = max(2, Int((Double(vertexBudget) * aspect).squareRoot()))
        columns = min(columns, vertexBudget / 2)
        let rows = max(2, min(vertexBudget / columns, Int(Double(columns) / aspect) + 1))
        let needed = Double(max(columns, rows) - 1) / (max(extent.size.x, extent.size.y) * 256)
        let zoom = min(max(Int(ceil(log2(max(needed, 1e-12)))), 0), maximumZoom)
        let tiles = TileCoordinate.covering(minimum: extent.minimum, maximum: extent.maximum, zoom: zoom)
        return HeightFieldPlan(extent: extent, columns: columns, rows: rows, zoom: zoom, tiles: tiles)
    }
}

/// Regular grid of real elevations (metres) over an extent; row 0 is the north edge.
public struct TerrainHeightField: Sendable, Equatable {
    public let extent: TerrainExtent
    public let columns: Int
    public let rows: Int
    public let elevations: [Double]
    public let minimum: Double
    public let maximum: Double

    init?(extent: TerrainExtent, columns: Int, rows: Int, elevations: [Double]) {
        guard columns >= 2, rows >= 2, elevations.count == columns * rows, elevations.allSatisfy(\.isFinite)
        else { return nil }
        self.extent = extent
        self.columns = columns
        self.rows = rows
        self.elevations = elevations
        minimum = elevations.min() ?? 0
        maximum = elevations.max() ?? 0
    }

    /// Samples every grid node from decoded tiles. Nil if any needed tile is missing.
    public static func build(_ plan: HeightFieldPlan, grids: [TileCoordinate: TerrainHeightGrid])
        -> TerrainHeightField?
    {
        var elevations: [Double] = []
        elevations.reserveCapacity(plan.columns * plan.rows)
        for row in 0 ..< plan.rows {
            for column in 0 ..< plan.columns {
                let fraction = SIMD2(Double(column) / Double(plan.columns - 1), Double(row) / Double(plan.rows - 1))
                let unit = plan.extent.minimum + fraction * plan.extent.size
                let tile = TileCoordinate.containing(unit, zoom: plan.zoom)
                guard let grid = grids[tile] else { return nil }
                elevations.append(grid.elevation(at: tile.local(unit)))
            }
        }
        return TerrainHeightField(extent: plan.extent, columns: plan.columns, rows: plan.rows, elevations: elevations)
    }

    public func elevation(at coordinate: Coordinate) -> Double {
        elevation(atUnit: WebMercator.unit(coordinate))
    }

    /// Interpolates on the same triangle split the mesh uses (NW–NE–SW / NE–SW–SE), so a point on
    /// the route lies exactly on the rendered surface.
    public func elevation(atUnit unit: SIMD2<Double>) -> Double {
        let fraction = extent.normalized(unit)
        let x = min(max(fraction.x, 0), 1) * Double(columns - 1)
        let y = min(max(fraction.y, 0), 1) * Double(rows - 1)
        let column = min(Int(x), columns - 2)
        let row = min(Int(y), rows - 2)
        let dx = x - Double(column)
        let dy = y - Double(row)
        let northWest = elevations[row * columns + column]
        let northEast = elevations[row * columns + column + 1]
        let southWest = elevations[(row + 1) * columns + column]
        let southEast = elevations[(row + 1) * columns + column + 1]
        if dx + dy <= 1 {
            return northWest + dx * (northEast - northWest) + dy * (southWest - northWest)
        }
        return southEast + (1 - dx) * (southWest - southEast) + (1 - dy) * (northEast - southEast)
    }
}
