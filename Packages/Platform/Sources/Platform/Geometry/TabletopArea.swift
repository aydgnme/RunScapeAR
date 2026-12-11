import Foundation
import simd

/// A measured rectangle in an AR plane's local x/z coordinates, in metres.
public struct TabletopArea: Equatable, Sendable {
    public static let minimumSide: Float = 0.2
    public static let maximumSide: Float = 3

    public let firstCorner: SIMD2<Float>
    public let widthAxis: SIMD2<Float>
    public let depthAxis: SIMD2<Float>
    public let width: Float
    public let depth: Float
    private let signedDepth: Float

    public init?(firstCorner: SIMD2<Float>, edgeCorner: SIMD2<Float>, depthPoint: SIMD2<Float>) {
        guard [firstCorner, edgeCorner, depthPoint].allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            return nil
        }
        let edge = edgeCorner - firstCorner
        let width = simd_length(edge)
        guard (Self.minimumSide ... Self.maximumSide).contains(width) else { return nil }
        let axis = edge / width
        let perpendicular = SIMD2(-axis.y, axis.x)
        let signedDepth = simd_dot(depthPoint - firstCorner, perpendicular)
        let depth = abs(signedDepth)
        guard (Self.minimumSide ... Self.maximumSide).contains(depth) else { return nil }
        self.firstCorner = firstCorner
        widthAxis = axis
        depthAxis = perpendicular
        self.width = width
        self.depth = depth
        self.signedDepth = signedDepth
    }

    public var center: SIMD2<Float> {
        firstCorner + widthAxis * (width / 2) + depthAxis * (signedDepth / 2)
    }

    public var corners: [SIMD2<Float>] {
        let edge = firstCorner + widthAxis * width
        let offset = depthAxis * signedDepth
        return [firstCorner, edge, edge + offset, firstCorner + offset]
    }

    /// ARPlaneGeometry boundaries are convex. All four corners must fit the actual
    /// detected polygon, rather than just its rectangular extent.
    public func isContained(in boundary: [SIMD2<Float>], tolerance: Float = 0.005) -> Bool {
        guard boundary.count >= 3,
              boundary.allSatisfy({ $0.x.isFinite && $0.y.isFinite })
        else { return false }
        let edges = Array(zip(boundary, boundary.dropFirst() + [boundary[0]]))
        let area = edges.reduce(Float.zero) { $0 + cross($1.0, $1.1) }
        guard abs(area) > 0.0001 else { return false }
        let direction: Float = area > 0 ? 1 : -1
        return corners.allSatisfy { point in
            edges.allSatisfy { start, end in
                let edge = end - start
                return cross(edge, point - start) * direction >= -tolerance * simd_length(edge)
            }
        }
    }

    /// Uniformly fits the rendered geometry, including its height, inside the area.
    public func routeScale(width routeWidth: Float, depth routeDepth: Float, height routeHeight: Float) -> Float? {
        guard routeWidth.isFinite, routeDepth.isFinite, routeHeight.isFinite,
              routeWidth > 0, routeDepth > 0, routeHeight >= 0,
              let horizontalScale = SurfaceFitter().fit(
                  routeWidth: routeWidth, routeDepth: routeDepth,
                  surfaceWidth: width, surfaceDepth: depth
              )
        else { return nil }
        let maximumHeight = min(0.35, min(width, depth) * 0.75)
        let scale = routeHeight > 0 ? min(horizontalScale, maximumHeight / routeHeight) : horizontalScale
        return scale.isFinite && scale > 0 ? scale : nil
    }

    private func cross(_ lhs: SIMD2<Float>, _ rhs: SIMD2<Float>) -> Float {
        lhs.x * rhs.y - lhs.y * rhs.x
    }
}
