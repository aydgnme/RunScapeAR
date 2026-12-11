import CourseCore
import Foundation
@testable import Platform
@preconcurrency import SceneKit
import Testing

@MainActor
struct CourseSceneControllerTests {
    private func course(name: String = "Test") async throws -> Course {
        var xml = "<gpx><trk><name>\(name)</name><trkseg>"
        for index in 0 ..< 120 {
            let latitude = 46 + Double(index) * 20 / 111_195
            xml += "<trkpt lat=\"\(latitude)\" lon=\"10\"><ele>\(1000 + Double(index) * 2)</ele></trkpt>"
        }
        xml += "</trkseg></trk></gpx>"
        let imported = try CourseImporter().importCourse(data: Data(xml.utf8), fallbackName: name)
        return await CourseAnalyzer().analyze(imported)
    }

    private func stages(_ course: Course) throws -> (flat: PreparedCourseScene, terrain: PreparedCourseScene) {
        let builder = CourseSceneBuilder(textureRenderer: TerrainTextureRenderer(maximumSide: 64))
        let flat = try #require(builder.flat(course))
        let plan = HeightFieldPlanner(vertexBudget: 400).plan(flat.frame.extent, maximumZoom: 15)
        let slope = try #require(TerrainHeightGrid(size: 2, elevations: [900, 1400, 900, 1400]))
        let field = try #require(TerrainHeightField.build(
            plan, grids: Dictionary(uniqueKeysWithValues: plan.tiles.map { ($0, slope) })
        ))
        return (flat, builder.withTerrain(course, field: field, tileKeys: []))
    }

    @Test func tabletopModelIsAStandaloneCopyStandingOnTheTable() async throws {
        let (flat, terrain) = try await stages(course())
        let controller = CourseSceneController()
        controller.show(flat)
        controller.applyTerrain(terrain, animated: false)
        let scene = try #require(controller.currentScene)
        let model = SceneKitBuffers.model(scene)
        #expect(model.childNodes.count == 2, "terrain + route: two draw calls")
        #expect(model.childNodes.allSatisfy { node in
            controller.scene.rootNode.childNodes(passingTest: { candidate, _ in candidate === node }).isEmpty
        }, "AR never borrows the 3D view's nodes")
        let (minimum, maximum) = model.boundingBox
        #expect(abs(minimum.y) < 0.02, "stands on y = 0")
        #expect(abs((minimum.x + maximum.x) / 2) < 0.05 && abs((minimum.z + maximum.z) / 2) < 0.05, "centred")
        #expect(max(maximum.x - minimum.x, maximum.z - minimum.z) <= 1.05, "longest side ≈ model size")
    }

    @Test func flatModelUsesTheBaseUntilTerrainArrives() async throws {
        let (flat, _) = try await stages(course())
        #expect(SceneKitBuffers.model(flat).childNodes.count == 2)
    }

    @Test func calloutsFollowTheRouteAndTheSurface() async throws {
        let course = try await course()
        let (flat, terrain) = try stages(course)
        let controller = CourseSceneController()
        controller.show(flat, line: course.renderLine)
        controller.setCallouts([CalloutLabel(distance: 1000, text: "1,200 m", emphasised: true)])
        #expect(controller.calloutCount == 1)
        let before = try #require(controller.calloutRoot.childNodes.first).simdPosition
        #expect(before == flat.routePoint(on: course.renderLine, atDistance: 1000))
        controller.applyTerrain(terrain, animated: false)
        let after = try #require(controller.calloutRoot.childNodes.first).simdPosition
        #expect(after == terrain.routePoint(on: course.renderLine, atDistance: 1000), "re-placed on the terrain")
        #expect(controller.drawableNodeCount <= 3, "callouts stay out of the route's draw budget")
        controller.setCallouts([])
        #expect(controller.calloutCount == 0)
    }

    @Test func tabletopModelCarriesTheCallouts() async throws {
        let course = try await course()
        let (_, terrain) = try stages(course)
        let label = CalloutLabel(distance: 500, text: "1,050 m", emphasised: false)
        let model = SceneKitBuffers.model(
            terrain,
            line: course.renderLine,
            callouts: [label],
            contourFormat: { "\($0)" }
        )
        #expect(model.childNodes.count == 3, "terrain + route + one callout")
    }

    @Test func pillImagesHaveTextWidth() throws {
        let short = try #require(SceneLabels.pill("1 m", emphasised: false))
        let long = try #require(SceneLabels.pill("Summit 2,345 m", emphasised: true))
        #expect(long.width > short.width)
        #expect(long.height == short.height)
    }

    @Test func flyPathFollowsTheRouteFromBehindAndAbove() async throws {
        let course = try await course()
        let (_, terrain) = try stages(course)
        let path = try #require(FlyPath(scene: terrain, line: course.renderLine, from: 200, to: 2000, samples: 120))
        let first = path.pose(at: 0)
        let last = path.pose(at: 1)
        #expect(first.marker == terrain.routePoint(on: course.renderLine, atDistance: 200))
        #expect(last.marker == terrain.routePoint(on: course.renderLine, atDistance: 2000))
        #expect(first.camera.y > first.marker.y, "camera above the runner")
        // The test course runs north (−z): the camera trails behind, at larger z.
        #expect(path.pose(at: 0.5).camera.z > path.pose(at: 0.5).marker.z)
        #expect(path.distance(at: 0.5) == 1100)
        #expect(FlyPath(scene: terrain, line: course.renderLine, from: 500, to: 500) == nil)
    }

    @Test func flyingMovesTheMarkerAndStopsWhereItIs() async throws {
        let course = try await course()
        let (flat, _) = try stages(course)
        let controller = CourseSceneController()
        controller.show(flat, line: course.renderLine)
        let path = try #require(FlyPath(scene: flat, line: course.renderLine, from: 0, to: course.distance))
        controller.fly(path, from: 0.25, duration: 60, follow: true)
        #expect(!controller.markerNode.isHidden)
        #expect(controller.markerNode.action(forKey: "fly") != nil)
        #expect(controller.cameraNode.action(forKey: "fly") != nil)
        let reached = try #require(controller.stopFlying())
        #expect(reached >= 0.25 && reached < 0.3)
        #expect(controller.flightFraction == nil)
        #expect(controller.cameraNode.action(forKey: "fly") == nil)
        controller.fly(path, duration: 60, follow: false)
        #expect(controller.cameraNode.action(forKey: "fly") == nil, "Reduce Motion: the camera stays put")
        controller.stopFlying()
    }

    @Test func pausingStopsTheScene() {
        let controller = CourseSceneController()
        controller.isPaused = true
        #expect(controller.scene.isPaused)
        controller.isPaused = false
        #expect(!controller.scene.isPaused)
    }

    private func routeVertices(_ controller: CourseSceneController) -> Int {
        controller.routeNode.geometry?.sources(for: .vertex).first?.vectorCount ?? 0
    }

    @Test func flatStageDrawsBaseAndRouteOnly() async throws {
        let (flat, _) = try await stages(course())
        let controller = CourseSceneController()
        controller.show(flat)
        #expect(!controller.hasTerrain)
        #expect(controller.drawableNodeCount == 2)
        #expect(routeVertices(controller) == flat.routeFlat.vertexCount)
    }

    @Test func terrainWithoutAnimationReachesTheFinalStateAtOnce() async throws {
        let (flat, staged) = try await stages(course())
        let controller = CourseSceneController()
        controller.show(flat)
        controller.applyTerrain(staged, animated: false)
        #expect(controller.hasTerrain)
        #expect(controller.baseNode.isHidden)
        #expect(controller.drawableNodeCount == 2) // terrain + route: batched, never per segment
        #expect(controller.terrainNode?.opacity == 1)
        #expect(controller.routeNode.action(forKey: "settle") == nil)
    }

    @Test func cancellingAnAnimatedSettleJumpsToTheDrapedRoute() async throws {
        let (flat, staged) = try await stages(course())
        let controller = CourseSceneController()
        controller.show(flat)
        controller.applyTerrain(staged, animated: true)
        #expect(controller.routeNode.action(forKey: "settle") != nil)
        controller.cancelTransitions()
        #expect(controller.routeNode.action(forKey: "settle") == nil)
        #expect(controller.baseNode.isHidden)
        #expect(controller.terrainNode?.opacity == 1)
        #expect(routeVertices(controller) == staged.terrain?.routeDraped.vertexCount)
    }

    @Test func showingAnotherCourseDropsThePreviousTerrain() async throws {
        let (flat, staged) = try await stages(course())
        let controller = CourseSceneController()
        controller.show(flat)
        controller.applyTerrain(staged, animated: false)
        controller.show(flat)
        #expect(!controller.hasTerrain)
        #expect(!controller.baseNode.isHidden)
        #expect(controller.drawableNodeCount == 2)
    }

    @Test func blendInterpolatesPositionsOnly() async throws {
        let (_, staged) = try await stages(course())
        let terrain = try #require(staged.terrain)
        let start = CourseSceneController.blend(staged.routeFlat, terrain.routeDraped, 0)
        let end = CourseSceneController.blend(staged.routeFlat, terrain.routeDraped, 1)
        #expect(start.positions == staged.routeFlat.positions)
        #expect(end.positions == terrain.routeDraped.positions)
        #expect(start.indices == terrain.routeDraped.indices)
    }

    @Test func selectingAClimbHighlightsAndFramesIt() async throws {
        let course = try await course()
        let (flat, _) = try stages(course)
        let climb = try #require(course.climbs.first)
        let controller = CourseSceneController()
        controller.show(flat, line: course.renderLine)
        let before = controller.cameraNode.simdPosition
        controller.select(climb, animated: false)
        #expect(!controller.highlightNode.isHidden)
        #expect(controller.cameraNode.simdPosition != before)
        controller.resetCamera()
        #expect(controller.highlightNode.isHidden)
    }

    @Test func markerSitsOnTheRouteAndHides() async throws {
        let course = try await course()
        let (flat, _) = try stages(course)
        let controller = CourseSceneController()
        controller.show(flat, line: course.renderLine)
        controller.setMarker(atDistance: 1000)
        #expect(!controller.markerNode.isHidden)
        #expect(controller.markerNode.simdPosition == flat.routePoint(on: course.renderLine, atDistance: 1000))
        controller.setMarker(atDistance: nil)
        #expect(controller.markerNode.isHidden)
    }

    @Test func selectionSurvivesTheTerrainArriving() async throws {
        let course = try await course()
        let (flat, staged) = try stages(course)
        let climb = try #require(course.climbs.first)
        let controller = CourseSceneController()
        controller.show(flat, line: course.renderLine)
        controller.select(climb, animated: false)
        controller.applyTerrain(staged, animated: false)
        #expect(!controller.highlightNode.isHidden)
        #expect(controller.drawableNodeCount == 3) // terrain + route + highlight
    }
}
