import Platform
import SceneKit
import UIKit

@MainActor
enum TerrainSceneStyling {
    static let start = UIColor(red: 0.25, green: 0.52, blue: 0.37, alpha: 1)
    static let finish = UIColor(red: 0.75, green: 0.32, blue: 0.18, alpha: 1)
    static let chalk = UIColor(red: 0.98, green: 0.96, blue: 0.89, alpha: 1)

    static func stroke(_ segments: [RouteSegment], radius: Float, color: UIColor? = nil) -> SCNNode {
        let node = SceneKitRouteFactory(radius: radius).makeNode(from: segments)
        node.enumerateChildNodes { child, _ in
            child.renderingOrder = color == nil ? 2 : 1
            for material in child.geometry?.materials ?? [] {
                material.lightingModel = .constant
                if let color {
                    material.diffuse.contents = color
                }
            }
        }
        return node
    }

    static func marker(at point: LocalPoint3D, color: UIColor) -> SCNNode {
        let root = SCNNode()
        root.position = SCNVector3(point.x, point.y, point.z)
        let ring = SCNTorus(ringRadius: 0.007, pipeRadius: 0.0015)
        ring.firstMaterial?.diffuse.contents = chalk
        ring.firstMaterial?.lightingModel = .constant
        root.addChildNode(SCNNode(geometry: ring))
        let stem = SCNCylinder(radius: 0.0013, height: 0.019)
        stem.firstMaterial?.diffuse.contents = chalk
        stem.firstMaterial?.lightingModel = .constant
        let pole = SCNNode(geometry: stem)
        pole.position.y = 0.0095
        root.addChildNode(pole)
        let cap = SCNSphere(radius: 0.0055)
        cap.firstMaterial?.diffuse.contents = color
        cap.firstMaterial?.lightingModel = .constant
        let pin = SCNNode(geometry: cap)
        pin.position.y = 0.021
        root.addChildNode(pin)
        return root
    }

    static func addStudioLighting(to scene: SCNScene) {
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 400
        ambient.light?.color = UIColor(red: 0.91, green: 0.94, blue: 1, alpha: 1)
        scene.rootNode.addChildNode(ambient)
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 650
        key.light?.color = UIColor(red: 1, green: 0.96, blue: 0.86, alpha: 1)
        key.eulerAngles = SCNVector3(-Float.pi / 3, -Float.pi / 4, 0)
        scene.rootNode.addChildNode(key)
    }
}
