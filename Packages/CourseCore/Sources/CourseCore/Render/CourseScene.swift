import Foundation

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
    public func withTerrain(_ course: Course, field: TerrainHeightField, tileKeys: Set<TileKey>)
        -> PreparedCourseScene
    {
        let frame = CourseFrame(extent: field.extent, elevationRange: field.minimum ... field.maximum)
        let terrain = PreparedTerrain(
            field: field,
            mesh: TerrainGeometryBuilder().build(field, frame: frame),
            texture: textureRenderer.render(field),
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

    public func field(for course: Course) async throws -> (field: TerrainHeightField, keys: Set<TileKey>) {
        guard let extent = TerrainExtent(coordinates: course.samples.map(\.coordinate)) else {
            throw ServiceError.noExtent
        }
        let maximumZoom = loader.providers.map(\.maximumZoom).max() ?? 15
        let plan = planner.plan(extent, maximumZoom: maximumZoom)
        let loaded = try await loader.load(plan.tiles)
        try Task.checkCancellation()
        guard let field = TerrainHeightField.build(plan, grids: loaded.grids) else {
            throw ServiceError.incompleteTiles
        }
        return (field, loaded.keys)
    }
}
