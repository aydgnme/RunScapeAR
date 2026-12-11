import Foundation
import simd

/// Everything a renderer needs for one course, as engine-neutral buffers (ADR 0001: SceneKit
/// adapter in Platform). Two stages: `flat` is instant and offline; `terrain` arrives later.
public struct PreparedCourseScene: Sendable {
    public let frame: CourseFrame
    /// Neutral slab under the route while terrain is missing.
    public let base: MeshBuffers
    /// Route lying on the flat base. Same topology as `terrain.routeDraped`.
    public let routeFlat: MeshBuffers
    public let terrain: PreparedTerrain?
}

public struct PreparedTerrain: Sendable {
    public let field: TerrainHeightField
    public let mesh: MeshBuffers
    public let texture: TerrainTexture
    /// Route draped on the terrain (E3): blend from `routeFlat` for the settle.
    public let routeDraped: MeshBuffers
    /// Tiles used, for offline retention (E8).
    public let tileKeys: Set<TileKey>
}

public struct CourseSceneBuilder: Sendable {
    public let ribbon: RouteRibbonBuilder
    public let textureRenderer: TerrainTextureRenderer

    public init(
        ribbon: RouteRibbonBuilder = RouteRibbonBuilder(),
        textureRenderer: TerrainTextureRenderer = TerrainTextureRenderer()
    ) {
        self.ribbon = ribbon
        self.textureRenderer = textureRenderer
    }

    /// Instant stage: no network, route on a neutral base. Nil only for a course with no valid points.
    public func flat(_ course: Course) -> PreparedCourseScene? {
        guard let extent = TerrainExtent(coordinates: course.samples.map(\.coordinate)) else { return nil }
        let range = course.profile.map { $0.minimum ... max($0.maximum, $0.minimum) } ?? 0 ... 0
        let frame = CourseFrame(extent: extent, elevationRange: range)
        return PreparedCourseScene(
            frame: frame,
            base: Self.base(frame),
            routeFlat: routeFlat(course, frame: frame),
            terrain: nil
        )
    }

    /// Terrain stage. The frame follows the terrain's range; horizontal positions are unchanged,
    /// so the flat route of this stage lines up exactly with the one already on screen.
    public func withTerrain(
        _ course: Course,
        field: TerrainHeightField,
        tileKeys: Set<TileKey>,
        imagery: (any TerrainImagery)? = nil
    ) -> PreparedCourseScene {
        let frame = CourseFrame(extent: field.extent, elevationRange: field.minimum ... field.maximum)
        let terrain = PreparedTerrain(
            field: field,
            mesh: TerrainGeometryBuilder().build(field, frame: frame),
            texture: textureRenderer.render(field, imagery: imagery),
            routeDraped: ribbon.build(
                line: course.renderLine, profile: course.profile, frame: frame,
                surface: TerrainSurface(field: field, frame: frame)
            ),
            tileKeys: tileKeys
        )
        return PreparedCourseScene(
            frame: frame, base: Self.base(frame), routeFlat: routeFlat(course, frame: frame), terrain: terrain
        )
    }

    private func routeFlat(_ course: Course, frame: CourseFrame) -> MeshBuffers {
        ribbon.build(
            line: course.renderLine, profile: course.profile, frame: frame,
            surface: FlatSurface(level: frame.baseThickness)
        )
    }

    /// A thin quad covering the extent at the base level.
    static func base(_ frame: CourseFrame) -> MeshBuffers {
        let low = frame.horizontal(frame.extent.minimum)
        let high = frame.horizontal(frame.extent.maximum)
        let level = frame.baseThickness
        var mesh = MeshBuffers()
        mesh.positions = [
            SIMD3(low.x, level, low.y), SIMD3(high.x, level, low.y),
            SIMD3(low.x, level, high.y), SIMD3(high.x, level, high.y)
        ]
        mesh.normals = Array(repeating: SIMD3(0, 1, 0), count: 4)
        mesh.textureCoordinates = [SIMD2(0, 0), SIMD2(1, 0), SIMD2(0, 1), SIMD2(1, 1)]
        mesh.colors = Array(repeating: SIMD4(0xE4 / 255, 0xE4 / 255, 0xDA / 255, 1), count: 4)
        mesh.indices = [0, 2, 1, 1, 2, 3]
        return mesh
    }
}

/// Plans, loads and builds the terrain for a course, off the main actor (E4).
public struct TerrainService: Sendable {
    public let loader: TerrainLoader
    public let planner: HeightFieldPlanner

    public init(loader: TerrainLoader, planner: HeightFieldPlanner = HeightFieldPlanner()) {
        self.loader = loader
        self.planner = planner
    }

    public enum ServiceError: Error, Equatable {
        case noExtent
        case incompleteTiles
    }

    /// Rough size of one elevation tile, for "Download terrain · N MB" before downloading.
    public static let estimatedTileBytes = 90 * 1024

    /// The tiles a course's terrain needs (the same plan the 3D view uses).
    public func plan(for course: Course) -> HeightFieldPlan? {
        guard let extent = TerrainExtent(coordinates: course.samples.map(\.coordinate)) else { return nil }
        return planner.plan(extent, maximumZoom: loader.providers.map(\.maximumZoom).max() ?? 15)
    }

    /// Estimated bytes still to download for a course (tiles already on disk cost nothing).
    public func estimatedDownloadBytes(for course: Course) async -> Int {
        guard let plan = plan(for: course) else { return 0 }
        var missing = 0
        for tile in plan.tiles {
            var onDisk = false
            for provider in loader.providers where await loader.store.contains(TileKey(
                provider: provider,
                tile: tile
            )) {
                onDisk = true
            }
            if !onDisk {
                missing += 1
            }
        }
        return missing * Self.estimatedTileBytes
    }

    public func field(
        for course: Course,
        progress: (@Sendable (_ loaded: Int, _ total: Int) -> Void)? = nil
    ) async throws -> (field: TerrainHeightField, keys: Set<TileKey>) {
        guard let plan = plan(for: course) else { throw ServiceError.noExtent }
        let loaded = try await loader.load(plan.tiles, progress: progress)
        try Task.checkCancellation()
        guard let field = TerrainHeightField.build(plan, grids: loaded.grids) else {
            throw ServiceError.incompleteTiles
        }
        return (field, loaded.keys)
    }
}

/// Axis-aligned bounds in model units, for framing the camera on a section.
public struct ModelBounds: Sendable, Equatable {
    public var minimum: SIMD3<Float>
    public var maximum: SIMD3<Float>

    public var centre: SIMD3<Float> {
        (minimum + maximum) / 2
    }

    /// Longest side, at least `floor` so a tiny section still gets a sensible camera distance.
    public func extent(floor: Float = 0.05) -> Float {
        let size = maximum - minimum
        return max(size.x, size.y, size.z, floor)
    }
}

public extension PreparedCourseScene {
    /// The surface the route currently sits on (E3). Markers and highlights use the same lookup.
    var surface: any HeightLookup {
        if let terrain {
            return TerrainSurface(field: terrain.field, frame: frame)
        }
        return FlatSurface(level: frame.baseThickness)
    }

    /// Centre of the route tube at a course distance: where the profile scrub marker goes.
    func routePoint(
        on line: RenderLine,
        atDistance distance: Double,
        ribbon: RouteRibbonBuilder = RouteRibbonBuilder()
    ) -> SIMD3<Float> {
        let unit = WebMercator.unit(line.coordinate(atDistance: distance))
        let flat = frame.horizontal(unit)
        return SIMD3(flat.x, surface.height(atUnit: unit) + ribbon.lift + ribbon.radius, flat.y)
    }

    /// A translucent sleeve around one section of the route (selected climb or descent).
    func highlight(_ section: CourseSection, on line: RenderLine) -> MeshBuffers {
        let sleeve = RouteRibbonBuilder(radius: 0.009, sides: 8)
        var mesh = sleeve.build(
            line: line.slice(from: section.startDistance, to: section.endDistance),
            profile: nil, frame: frame, surface: surface
        )
        mesh.colors = Array(repeating: Self.highlightColor, count: mesh.positions.count)
        return mesh
    }

    /// Bounds of a section on the current surface, for the camera.
    func bounds(of section: CourseSection, on line: RenderLine) -> ModelBounds {
        let slice = line.slice(from: section.startDistance, to: section.endDistance)
        let points = slice.vertices.map { routePoint(on: line, atDistance: $0.distance) }
        guard var minimum = points.first else {
            return ModelBounds(minimum: .zero, maximum: .zero)
        }
        var maximum = minimum
        for point in points {
            minimum = simd_min(minimum, point)
            maximum = simd_max(maximum, point)
        }
        return ModelBounds(minimum: minimum, maximum: maximum)
    }

    /// DESIGN.md ink (#243E32) at partial opacity: reads as selection without hiding gradient colours.
    static let highlightColor = SIMD4<Float>(0x24 / 255, 0x3E / 255, 0x32 / 255, 0.45)
}
