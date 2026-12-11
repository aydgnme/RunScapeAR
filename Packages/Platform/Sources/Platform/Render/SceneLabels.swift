import CoreGraphics
import CoreText
import CourseCore
import Foundation
import SceneKit

/// Text drawn with CoreText into images: elevation callouts on the route and contour numbers on
/// the terrain texture. Works on iOS and macOS (tests), no UIKit.
public enum SceneLabels {
    // DESIGN.md: ink #243E32, paper #FBFAF5.
    static let ink = CGColor(red: 0x24 / 255, green: 0x3E / 255, blue: 0x32 / 255, alpha: 1)
    static let paper = CGColor(red: 0xFB / 255, green: 0xFA / 255, blue: 0xF5 / 255, alpha: 0.94)
    static let contourInk = CGColor(red: 0x6E / 255, green: 0x58 / 255, blue: 0x3A / 255, alpha: 1)

    static func font(size: CGFloat, bold: Bool) -> CTFont {
        let base = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        // Tabular numbers keep elevations from jittering between labels.
        let feature: [CFString: Any] = [
            kCTFontFeatureTypeIdentifierKey: kNumberSpacingType,
            kCTFontFeatureSelectorIdentifierKey: kMonospacedNumbersSelector
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(
            [kCTFontFeatureSettingsAttribute: [feature]] as CFDictionary
        )
        return CTFontCreateCopyWithAttributes(base, size, nil, descriptor)
    }

    static func line(_ text: String, font: CTFont, colour: CGColor) -> CTLine {
        let attributes: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: colour]
        return CTLineCreateWithAttributedString(
            CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
        )
    }

    /// A rounded paper pill with one line of ink text, at `scale` pixels per point.
    public static func pill(_ text: String, emphasised: Bool, scale: CGFloat = 3) -> CGImage? {
        let font = font(size: 15 * scale, bold: emphasised)
        let textLine = line(text, font: font, colour: ink)
        let bounds = CTLineGetTypographicBounds(textLine, nil, nil, nil)
        let padding = 9 * scale
        let width = Int((CGFloat(bounds) + padding * 2).rounded(.up))
        let height = Int((26 * scale).rounded(.up))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let radius = CGFloat(height) / 2
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(paper)
        context.fillPath()
        context.textPosition = CGPoint(x: padding, y: (CGFloat(height) - CTFontGetCapHeight(font)) / 2)
        CTLineDraw(textLine, context)
        return context.makeImage()
    }

    /// The terrain texture with contour numbers printed along index contours.
    public static func labelledTexture(_ texture: TerrainTexture, format: (Double) -> String) -> CGImage? {
        guard let base = texture.cgImage() else { return nil }
        guard !texture.contourLabels.isEmpty, let context = CGContext(
            data: nil, width: texture.width, height: texture.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return base }
        context.draw(base, in: CGRect(x: 0, y: 0, width: texture.width, height: texture.height))
        let size = CGFloat(max(texture.width, texture.height)) / 64
        let font = font(size: size, bold: false)
        let colour = texture.usesImagery ? paper : contourInk
        for label in texture.contourLabels {
            let textLine = line(format(label.elevation), font: font, colour: colour)
            let width = CGFloat(CTLineGetTypographicBounds(textLine, nil, nil, nil))
            context.saveGState()
            // Texture rows run north → south; CoreGraphics y runs up.
            context.translateBy(x: label.x, y: CGFloat(texture.height) - label.y)
            context.rotate(by: -label.angle)
            context.textPosition = CGPoint(x: -width / 2, y: -CTFontGetCapHeight(font) / 2)
            CTLineDraw(textLine, context)
            context.restoreGState()
        }
        return context.makeImage()
    }
}

/// An elevation callout ready for the scene: what to say and where along the course.
public struct CalloutLabel: Sendable, Equatable {
    public let distance: Double
    public let text: String
    public let emphasised: Bool

    public init(distance: Double, text: String, emphasised: Bool) {
        self.distance = distance
        self.text = text
        self.emphasised = emphasised
    }
}

extension SceneKitBuffers {
    /// Billboard pill standing on a thin stem above `point`; height in model units.
    static func calloutNode(_ label: CalloutLabel, at point: SIMD3<Float>, height: Float) -> SCNNode {
        let node = SCNNode()
        node.name = "callout"
        node.simdPosition = point
        let stemLength = height * 1.6
        let stem = SCNCylinder(radius: CGFloat(height) * 0.04, height: CGFloat(stemLength))
        stem.materials = [material()]
        stem.firstMaterial?.diffuse.contents = SceneLabels.ink
        let stemNode = SCNNode(geometry: stem)
        stemNode.simdPosition = SIMD3(0, stemLength / 2, 0)
        node.addChildNode(stemNode)
        if let image = SceneLabels.pill(label.text, emphasised: label.emphasised) {
            let aspect = Float(image.width) / Float(image.height)
            let plane = SCNPlane(width: CGFloat(height * aspect), height: CGFloat(height))
            let face = material(texture: image)
            face.transparencyMode = .aOne
            face.readsFromDepthBuffer = false // always readable, never hidden by a ridge
            plane.materials = [face]
            let pill = SCNNode(geometry: plane)
            pill.simdPosition = SIMD3(0, stemLength + height / 2, 0)
            pill.renderingOrder = 10
            let billboard = SCNBillboardConstraint()
            billboard.freeAxes = .all
            pill.constraints = [billboard]
            node.addChildNode(pill)
        }
        return node
    }
}

public extension CourseSceneController {
    /// Re-renders the terrain texture (contour numbers on or off) without touching geometry.
    func refreshTerrainTexture() {
        guard let terrain = currentScene?.terrain, let geometry = terrainNode?.geometry else { return }
        geometry.materials = [terrainMaterial(terrain.texture)]
    }

    internal func terrainMaterial(_ texture: TerrainTexture) -> SCNMaterial {
        let image = contourFormat.flatMap { SceneLabels.labelledTexture(texture, format: $0) } ?? texture.cgImage()
        return SceneKitBuffers.material(texture: image)
    }
}
