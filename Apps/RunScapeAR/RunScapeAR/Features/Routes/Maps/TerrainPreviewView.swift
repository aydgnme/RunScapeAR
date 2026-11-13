import Domain
import Platform
import SceneKit
import SwiftUI

struct TerrainPreviewView: View {
    let points: [TrackPoint]
    let resetRequestID: Int
    @State private var scene: GeographicRouteScene?
    @State private var failed = false
    @State private var attempt = 0

    @State private var topDown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let scene {
                VStack(spacing: 0) {
                    TerrainSceneView(
                        terrain: scene,
                        resetRequestID: resetRequestID,
                        topDown: topDown,
                        reduceMotion: reduceMotion
                    )
                    .overlay(alignment: .topTrailing) {
                        Button { topDown.toggle() } label: {
                            Label(
                                topDown ? "Orbit view" : "Top view",
                                systemImage: topDown ? "cube" : "square.3.layers.3d.top.filled"
                            )
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(TrailCardButtonStyle())
                        .padding(12)
                    }
                    HStack(spacing: 14) {
                        endpoint("Start", color: Color(uiColor: TerrainSceneStyling.start))
                        endpoint("Finish", color: Color(uiColor: TerrainSceneStyling.finish))
                        Spacer(minLength: 4)
                        Menu {
                            Link("Satellite imagery © Apple", destination: URL(string: "https://maps.apple.com")!)
                            Link(
                                "Elevation: Mapzen & contributors",
                                destination:
                                URL(string: "https://github.com/tilezen/joerd/blob/master/docs/attribution.md")!
                            )
                        } label: {
                            Label("© Apple · Mapzen", systemImage: "info.circle")
                                .accessibilityLabel("Map sources")
                                .font(.caption2)
                                .frame(minHeight: 44)
                        }
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(TrailTheme.secondary)
                    .padding(.horizontal, 20)
                }
            } else {
                preparation
            }
        }
        .onChange(of: resetRequestID) { _, _ in topDown = false }
        .task(id: attempt) {
            failed = false
            do {
                scene = try await GeographicRouteScene.load(points: points)
            } catch {
                if !Task.isCancelled {
                    failed = true
                }
            }
        }
    }

    private var preparation: some View {
        ZStack {
            TrailContours(color: TrailTheme.secondary).opacity(0.3)
            VStack(spacing: 12) {
                Image(systemName: failed ? "wifi.exclamationmark" : "mountain.2")
                    .font(.system(size: 32, weight: .ultraLight))
                    .foregroundStyle(TrailTheme.accent)
                Text(failed ? "Terrain out of reach" : "Shaping your landscape")
                    .font(.system(.title3, design: .serif, weight: .medium))
                    .foregroundStyle(TrailTheme.ink)
                Text(failed ? "Check your connection and try again." : "Loading satellite imagery and real elevations.")
                    .font(.caption)
                    .foregroundStyle(TrailTheme.secondary)
                    .multilineTextAlignment(.center)
                if failed {
                    Button("Retry 3D terrain") { attempt += 1 }
                        .buttonStyle(TrailButtonStyle(secondary: true))
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    ProgressView().tint(TrailTheme.accent).padding(.top, 4)
                }
            }
            .padding(24)
        }
    }

    private func endpoint(_ title: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title)
        }
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private struct TerrainSceneView: UIViewRepresentable {
    let terrain: GeographicRouteScene
    let resetRequestID: Int
    let topDown: Bool
    let reduceMotion: Bool

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        let scene = SCNScene()
        let node = terrain.makeNode()
        scene.rootNode.addChildNode(node)
        TerrainSceneStyling.addStudioLighting(to: scene)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 45
        camera.camera?.projectionDirection = .horizontal
        camera.camera?.zNear = 0.001
        camera.camera?.zFar = 1000
        scene.rootNode.addChildNode(camera)
        view.scene = scene
        view.pointOfView = camera
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Interactive 3D terrain and route"
        view.accessibilityHint = "Drag to orbit and pinch to zoom. Use Top view for a north-up view."
        view.accessibilityIdentifier = "terrain-canvas"
        view.backgroundColor = UIColor(TrailTheme.surface)
        view.antialiasingMode = .multisampling4X
        resetCamera(view)
        context.coordinator.resetID = resetRequestID
        context.coordinator.topDown = topDown
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if context.coordinator.resetID != resetRequestID || context.coordinator.topDown != topDown {
            context.coordinator.resetID = resetRequestID
            context.coordinator.topDown = topDown
            SCNTransaction.begin()
            SCNTransaction.animationDuration = reduceMotion ? 0 : 0.35
            resetCamera(view)
            SCNTransaction.commit()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    private func resetCamera(_ view: SCNView) {
        let height = (terrain.heights.maximum - terrain.heights.minimum) * 0.7 / terrain.geometry.widthInMeters * 3
        let target = SCNVector3(0, height / 2, 0)
        let radius = sqrt(0.7 * 0.7 * 2 + height * height) / 2
        let distance = radius / sin(.pi / 8) * 1.25
        let direction = simd_normalize(SIMD3<Float>(0.8, 0.85, 0.95))
        view.defaultCameraController.stopInertia()
        if topDown {
            view.pointOfView?.position = SCNVector3(0, height / 2 + distance, 0)
            view.pointOfView?.look(at: target, up: SCNVector3(0, 0, -1), localFront: SCNVector3(0, 0, -1))
        } else {
            view.pointOfView?.simdPosition = SIMD3(0, Float(height / 2), 0) + direction * Float(distance)
            view.pointOfView?.look(at: target)
        }
        view.defaultCameraController.target = target
        view.defaultCameraController.pointOfView = view.pointOfView
    }

    final class Coordinator {
        var resetID = 0
        var topDown = false
    }
}
