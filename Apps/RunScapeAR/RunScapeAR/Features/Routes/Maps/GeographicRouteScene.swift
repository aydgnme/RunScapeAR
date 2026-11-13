import Domain
import MapKit
import Platform
import SceneKit
import UIKit

/// Real DEM relief with a geographic texture and a terrain-following route.
@MainActor
struct GeographicRouteScene {
    let snapshot: MKMapSnapshotter.Snapshot
    let geometry: RouteMapGeometry
    let heights: TerrainHeightGrid

    static func load(points: [TrackPoint]) async throws -> GeographicRouteScene {
        guard let geometry = RouteMapGeometry(points: points) else { throw MapError.invalidCoordinates }
        async let heights = TerrainElevationLoader().load(geometry: geometry)
        let options = MKMapSnapshotter.Options()
        options.mapRect = geometry.mapRect
        options.size = CGSize(width: 1024, height: 1024)
        options.scale = 1
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
        let snapshotter = MKMapSnapshotter(options: options)
        let timeout = Task {
            try? await Task.sleep(for: .seconds(25))
            if !Task.isCancelled {
                snapshotter.cancel()
            }
        }
        defer { timeout.cancel() }
        let snapshot = try await withTaskCancellationHandler {
            try await snapshotter.start()
        } onCancel: {
            snapshotter.cancel()
        }
        try Task.checkCancellation()
        return try await GeographicRouteScene(snapshot: snapshot, geometry: geometry, heights: heights)
    }

    func makeNode() -> SCNNode {
        let root = SCNNode()
        let terrain = TerrainMeshBuilder(heights: heights, map: geometry, snapshot: snapshot)
        root.addChildNode(terrain.makeNode())
        let gradients = GradientClassifier().classify(geometry.points)
        var segments: [RouteSegment] = []
        // Densify each GPS segment so it follows the relief between recorded points.
        for index in 0 ..< geometry.points.count - 1 {
            let start = geometry.unitPoint(for: geometry.points[index])
            let end = geometry.unitPoint(for: geometry.points[index + 1])
            let steps = min(256, max(1, Int(ceil(simd_length(end - start) * 256))))
            var previous = routePoint(start, terrain: terrain)
            for step in 1 ... steps {
                let unit = start + (end - start) * (Double(step) / Double(steps))
                let next = routePoint(unit, terrain: terrain)
                segments.append(RouteSegment(
                    start: previous,
                    end: next,
                    gradientClass: index < gradients.count ? gradients[index] : nil
                ))
                previous = next
            }
        }
        let outline = TerrainSceneStyling.stroke(segments, radius: 0.0035, color: TerrainSceneStyling.chalk)
        outline.position.y = -0.002
        root.addChildNode(outline)
        let trail = TerrainSceneStyling.stroke(segments, radius: 0.0025)
        trail.position.y = 0.003
        root.addChildNode(trail)
        if let first = geometry.points.first, let last = geometry.points.last {
            root.addChildNode(TerrainSceneStyling.marker(
                at: routePoint(geometry.unitPoint(for: first), terrain: terrain), color: TerrainSceneStyling.start
            ))
            root.addChildNode(TerrainSceneStyling.marker(
                at: routePoint(geometry.unitPoint(for: last), terrain: terrain), color: TerrainSceneStyling.finish
            ))
        }
        return root
    }

    private func routePoint(_ unit: SIMD2<Double>, terrain: TerrainMeshBuilder) -> LocalPoint3D {
        let point = terrain.position(at: unit)
        return LocalPoint3D(x: Double(point.x), y: Double(point.y) + 0.004, z: Double(point.z))
    }

    enum MapError: Error {
        case invalidCoordinates
    }
}
