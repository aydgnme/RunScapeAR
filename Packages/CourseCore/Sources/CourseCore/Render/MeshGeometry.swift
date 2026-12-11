import Foundation

/// Engine-neutral triangle mesh. Any renderer (SceneKit, RealityKit, Metal) uploads these arrays.
/// Model space: x east, y up, z south; the course is centred on the origin.
public struct MeshBuffers: Sendable, Equatable {
    public var positions: [SIMD3<Float>] = []
    public var normals: [SIMD3<Float>] = []
    public var textureCoordinates: [SIMD2<Float>] = []
    public var colors: [SIMD4<Float>] = []
    public var indices: [UInt32] = []

    public var vertexCount: Int {
        positions.count
    }

    public var triangleCount: Int {
        indices.count / 3
    }
}

/// Maps geography to model units. Vertical exaggeration is visual only and never reaches the
/// numbers (D6, E3). It is ×3 by default, reduced so the relief stays within `maximumReliefRatio`
/// of the model's footprint (open question 13 tracks the final formula).
public struct CourseFrame: Sendable, Equatable {
    public let extent: TerrainExtent
    /// Longest horizontal side of the model, in model units.
    public let modelSize: Float
    public let verticalExaggeration: Double
    /// Elevation (metres) that sits at the base level.
    public let baseElevation: Double
    /// Model units between y = 0 and the lowest terrain (room for the base slab).
    public let baseThickness: Float

    public init(
        extent: TerrainExtent,
        elevationRange: ClosedRange<Double>,
        modelSize: Float = 1,
        preferredExaggeration: Double = 3,
        maximumReliefRatio: Double = 0.35,
        baseThickness: Float = 0.02
    ) {
        self.extent = extent
        self.modelSize = modelSize
        self.baseThickness = baseThickness
        baseElevation = elevationRange.lowerBound
        let metresPerModelUnit = max(extent.widthMetres, extent.heightMetres) / Double(modelSize)
        let relief = elevationRange.upperBound - elevationRange.lowerBound
        let limit = relief > 0
            ? maximumReliefRatio * Double(modelSize) * metresPerModelUnit / relief
            : preferredExaggeration
        verticalExaggeration = min(preferredExaggeration, limit)
    }

    var metresPerModelUnit: Double {
        max(extent.widthMetres, extent.heightMetres) / Double(modelSize)
    }

    /// Horizontal model position (x, z) of a unit-space point, centred on the extent.
    public func horizontal(_ unit: SIMD2<Double>) -> SIMD2<Float> {
        let metres = (unit - (extent.minimum + extent.maximum) / 2) * extent.metresPerUnit
        return SIMD2<Float>(metres / metresPerModelUnit)
    }

    public func height(elevation: Double) -> Float {
        baseThickness + Float((elevation - baseElevation) / metresPerModelUnit * verticalExaggeration)
    }
}

/// The surface the route currently sits on (E3): flat until terrain arrives, then the terrain.
/// Markers and highlights must use the same lookup as the route.
public protocol HeightLookup: Sendable {
    func height(atUnit unit: SIMD2<Double>) -> Float
}

public struct FlatSurface: HeightLookup {
    public let level: Float

    public init(level: Float) {
        self.level = level
    }

    public func height(atUnit unit: SIMD2<Double>) -> Float {
        level
    }
}

public struct TerrainSurface: HeightLookup {
    public let field: TerrainHeightField
    public let frame: CourseFrame

    public init(field: TerrainHeightField, frame: CourseFrame) {
        self.field = field
        self.frame = frame
    }

    public func height(atUnit unit: SIMD2<Double>) -> Float {
        frame.height(elevation: field.elevation(atUnit: unit))
    }
}

/// Engine-neutral terrain mesh (named to avoid clashing with the prototype app's SceneKit
/// `TerrainMeshBuilder`, which this replaces in M2).
public struct TerrainGeometryBuilder: Sendable {
    public init() {}

    /// Top surface (textured, row 0 north) plus four skirt walls down to y = 0.
    public func build(_ field: TerrainHeightField, frame: CourseFrame) -> MeshBuffers {
        var mesh = MeshBuffers()
        let surface = TerrainSurface(field: field, frame: frame)
        for row in 0 ..< field.rows {
            for column in 0 ..< field.columns {
                let fraction = SIMD2(Double(column) / Double(field.columns - 1), Double(row) / Double(field.rows - 1))
                let unit = field.extent.minimum + fraction * field.extent.size
                let flat = frame.horizontal(unit)
                mesh.positions.append(SIMD3(flat.x, surface.height(atUnit: unit), flat.y))
                mesh.textureCoordinates.append(SIMD2<Float>(fraction))
                mesh.colors.append(SIMD4(1, 1, 1, 1))
            }
        }
        for row in 0 ..< field.rows - 1 {
            for column in 0 ..< field.columns - 1 {
                let northWest = UInt32(row * field.columns + column)
                let northEast = northWest + 1
                let southWest = northWest + UInt32(field.columns)
                let southEast = southWest + 1
                // Same diagonal as TerrainHeightField.elevation(atUnit:): NW–NE–SW and NE–SE–SW.
                mesh.indices += [northWest, southWest, northEast, northEast, southWest, southEast]
            }
        }
        mesh.normals = Self.vertexNormals(mesh)
        appendSkirt(to: &mesh, field: field)
        return mesh
    }

    private func appendSkirt(to mesh: inout MeshBuffers, field: TerrainHeightField) {
        let columns = field.columns
        let rows = field.rows
        let perimeter = Array(0 ..< columns) + (1 ..< rows).map { $0 * columns + columns - 1 }
            + (0 ..< columns - 1).reversed().map { (rows - 1) * columns + $0 }
            + (1 ..< rows - 1).reversed().map { $0 * columns }
        let wall = SIMD4<Float>(0x8C / 255, 0x9A / 255, 0x86 / 255, 1) // DESIGN.md terrain wall
        let start = UInt32(mesh.positions.count)
        for vertex in perimeter {
            let top = mesh.positions[vertex]
            mesh.positions += [top, SIMD3(top.x, 0, top.z)]
            mesh.textureCoordinates += [mesh.textureCoordinates[vertex], mesh.textureCoordinates[vertex]]
            mesh.colors += [wall, wall]
            let outward = normalizedOrZero(SIMD3(top.x, 0, top.z))
            mesh.normals += [outward, outward]
        }
        let count = UInt32(perimeter.count)
        for index in 0 ..< count {
            let current = start + index * 2
            let next = start + ((index + 1) % count) * 2
            mesh.indices += [current, next, current + 1, next, next + 1, current + 1]
        }
    }

    static func vertexNormals(_ mesh: MeshBuffers) -> [SIMD3<Float>] {
        var normals = [SIMD3<Float>](repeating: .zero, count: mesh.positions.count)
        for triangle in stride(from: 0, to: mesh.indices.count, by: 3) {
            let first = Int(mesh.indices[triangle])
            let second = Int(mesh.indices[triangle + 1])
            let third = Int(mesh.indices[triangle + 2])
            let edgeA = mesh.positions[second] - mesh.positions[first]
            let edgeB = mesh.positions[third] - mesh.positions[first]
            let face = crossProduct(edgeA, edgeB)
            normals[first] += face
            normals[second] += face
            normals[third] += face
        }
        return normals.map(normalizedOrZero)
    }
}

/// The five-step section scale from DESIGN.md (colour-blind aware, no red/green pair).
public enum GradientBand: Int, Sendable, CaseIterable {
    case steepDescent
    case descent
    case flat
    case climb
    case steepClimb

    /// Symmetric percent thresholds: |g| ≥ 10 steep, |g| ≥ 4 climb/descent (the climb minimum), else flat.
    public static func band(forGradient gradient: Double) -> GradientBand {
        if gradient >= 10 {
            return .steepClimb
        }
        if gradient >= 4 {
            return .climb
        }
        if gradient > -4 {
            return .flat
        }
        if gradient > -10 {
            return .descent
        }
        return .steepDescent
    }

    public var color: SIMD4<Float> {
        switch self {
        case .steepDescent: Self.rgb(0x1F, 0x5A, 0x8A)
        case .descent: Self.rgb(0x5B, 0xA3, 0xC6)
        case .flat: Self.rgb(0xC9, 0xBF, 0xA6)
        case .climb: Self.rgb(0xE3, 0xA3, 0x3B)
        case .steepClimb: Self.rgb(0x9C, 0x2A, 0x6E)
        }
    }

    /// Route colour while elevation is pending (DESIGN.md secondary #647166).
    public static let pendingColor = rgb(0x64, 0x71, 0x66)

    private static func rgb(_ red: Int, _ green: Int, _ blue: Int) -> SIMD4<Float> {
        SIMD4(Float(red) / 255, Float(green) / 255, Float(blue) / 255, 1)
    }
}

/// Builds the route as a tube following the render line. Topology depends only on the line, so
/// the flat and terrain versions differ in positions alone: the D4/E3 settle is a position blend.
public struct RouteRibbonBuilder: Sendable {
    public let radius: Float
    public let sides: Int
    /// Lift above the surface against z-fighting, model units.
    public let lift: Float

    public init(radius: Float = 0.004, sides: Int = 6, lift: Float = 0.003) {
        self.radius = radius
        self.sides = max(3, sides)
        self.lift = lift
    }

    public func build(line: RenderLine, profile: ElevationProfile?, frame: CourseFrame, surface: any HeightLookup)
        -> MeshBuffers
    {
        let centres = line.vertices.map { vertex -> SIMD3<Float> in
            let unit = WebMercator.unit(vertex.coordinate)
            let flat = frame.horizontal(unit)
            return SIMD3(flat.x, surface.height(atUnit: unit) + lift + radius, flat.y)
        }
        let colours = line.vertices.indices.map { color(at: $0, line: line, profile: profile) }
        var mesh = MeshBuffers()
        for index in centres.indices {
            let tangent = tangent(at: index, centres: centres)
            let side = normalizedOrZero(crossProduct(tangent, SIMD3(0, 1, 0)))
            let up = crossProduct(side, tangent)
            for step in 0 ..< sides {
                let angle = Float(step) / Float(sides) * 2 * .pi
                let offset = side * cos(angle) + up * sin(angle)
                mesh.positions.append(centres[index] + offset * radius)
                mesh.normals.append(offset)
                mesh.textureCoordinates.append(SIMD2(Float(step) / Float(sides), Float(index)))
                mesh.colors.append(colours[index])
            }
        }
        for ring in 0 ..< max(centres.count - 1, 0) {
            for step in 0 ..< sides {
                let current = UInt32(ring * sides + step)
                let next = UInt32(ring * sides + (step + 1) % sides)
                let ahead = UInt32(sides)
                mesh.indices += [current, current + ahead, next, next, current + ahead, next + ahead]
            }
        }
        return mesh
    }

    private func tangent(at index: Int, centres: [SIMD3<Float>]) -> SIMD3<Float> {
        let previous = centres[max(index - 1, 0)]
        let next = centres[min(index + 1, centres.count - 1)]
        var direction = next - previous
        direction.y = 0 // keep rings upright on steep climbs
        let normalized = normalizedOrZero(direction)
        return normalized == .zero ? SIMD3(0, 0, -1) : normalized
    }

    /// Gradient band of the profile around a vertex (between its neighbours along the course).
    private func color(at index: Int, line: RenderLine, profile: ElevationProfile?) -> SIMD4<Float> {
        guard let profile else { return GradientBand.pendingColor }
        let before = line.vertices[max(index - 1, 0)].distance
        let after = line.vertices[min(index + 1, line.vertices.count - 1)].distance
        let spacing = profile.distances.count > 1 ? profile.distances[1] : 1
        let span = max(after - before, spacing)
        let start = max(0, (before + after) / 2 - span / 2)
        let end = min(profile.length, start + span)
        guard end > start else { return GradientBand.flat.color }
        let rise = profile.elevation(atDistance: end) - profile.elevation(atDistance: start)
        return GradientBand.band(forGradient: rise / (end - start) * 100).color
    }
}

func normalizedOrZero(_ vector: SIMD3<Float>) -> SIMD3<Float> {
    let length = (vector * vector).sum().squareRoot()
    return length > .ulpOfOne ? vector / length : .zero
}

func crossProduct(_ lhs: SIMD3<Float>, _ rhs: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(lhs.y * rhs.z - lhs.z * rhs.y, lhs.z * rhs.x - lhs.x * rhs.z, lhs.x * rhs.y - lhs.y * rhs.x)
}
