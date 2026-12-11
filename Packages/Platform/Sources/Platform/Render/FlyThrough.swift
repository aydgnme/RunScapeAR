import CourseCore
import Foundation
import QuartzCore
import SceneKit

/// A chase-camera path along the course (or one section): where the camera sits, what it looks
/// at and where the runner marker is, sampled evenly by distance and smoothed so the camera
/// glides through switchbacks instead of snapping. Built once per flight; Sendable for the
/// render thread.
public struct FlyPath: Sendable, Equatable {
    public let startDistance: Double
    public let endDistance: Double
    let markers: [SIMD3<Float>]
    let cameras: [SIMD3<Float>]
    let targets: [SIMD3<Float>]

    /// Camera distance behind the marker and height above it, in model units (course = 1).
    static let back: Float = 0.14
    static let height: Float = 0.085

    @MainActor
    public init?(
        scene: PreparedCourseScene,
        line: RenderLine,
        from start: Double,
        to end: Double,
        samples: Int = 360
    ) {
        guard end > start, samples >= 2 else { return nil }
        startDistance = start
        endDistance = end
        let step = (end - start) / Double(samples - 1)
        let points = (0 ..< samples).map { scene.routePoint(on: line, atDistance: start + Double($0) * step) }
        markers = points
        // Heading from a window ~10 % of the path wide: follows the route, ignores wiggles.
        let window = max(samples / 20, 2)
        var cameras: [SIMD3<Float>] = []
        var targets: [SIMD3<Float>] = []
        for index in points.indices {
            let ahead = points[min(index + window, points.count - 1)]
            let behind = points[max(index - window, 0)]
            var heading = SIMD3(ahead.x - behind.x, 0, ahead.z - behind.z)
            if simd_length(heading) < 1e-5 {
                heading = SIMD3(0, 0, -1)
            }
            heading = simd_normalize(heading)
            let target = points[index] + heading * Self.back * 0.35
            targets.append(target)
            cameras.append(points[index] - heading * Self.back + SIMD3(0, Self.height, 0))
        }
        self.cameras = Self.smooth(cameras, radius: window)
        self.targets = Self.smooth(targets, radius: window / 2)
    }

    public struct Pose: Sendable, Equatable {
        public let camera: SIMD3<Float>
        public let target: SIMD3<Float>
        public let marker: SIMD3<Float>
    }

    /// Pose at `fraction` (0…1) of the path.
    public func pose(at fraction: Double) -> Pose {
        let position = min(max(fraction, 0), 1) * Double(markers.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(lower + 1, markers.count - 1)
        let blend = Float(position - Double(lower))
        func lerp(_ values: [SIMD3<Float>]) -> SIMD3<Float> {
            values[lower] + (values[upper] - values[lower]) * blend
        }
        return Pose(camera: lerp(cameras), target: lerp(targets), marker: lerp(markers))
    }

    public func distance(at fraction: Double) -> Double {
        startDistance + (endDistance - startDistance) * min(max(fraction, 0), 1)
    }

    static func smooth(_ values: [SIMD3<Float>], radius: Int) -> [SIMD3<Float>] {
        guard radius > 0 else { return values }
        return values.indices.map { index in
            let range = max(index - radius, 0) ... min(index + radius, values.count - 1)
            return values[range].reduce(.zero, +) / Float(range.count)
        }
    }
}

/// Anything that can play a fly-along: the 3D course view (camera follows) and the tabletop AR
/// model (only the runner marker moves; the person's phone is the camera).
@MainActor
public protocol CourseFlying: AnyObject {
    func fly(_ path: FlyPath, from fraction: Double, duration: TimeInterval, follow: Bool)
    @discardableResult func stopFlying() -> Double?
    var flightFraction: Double? { get }
}

extension CourseSceneController: CourseFlying {}

public extension CourseSceneController {
    /// Flies the camera along `path` from `fraction` to the end over `duration` seconds, moving the
    /// marker with it. `follow` false (Reduce Motion) moves only the marker. Stop with `stopFlying()`.
    func fly(_ path: FlyPath, from fraction: Double = 0, duration: TimeInterval, follow: Bool) {
        stopFlying()
        let start = min(max(fraction, 0), 1)
        let remaining = max(duration * (1 - start), 0.01)
        flight = Flight(path: path, startFraction: start, duration: remaining, began: CACurrentMediaTime())
        markerNode.isHidden = false
        let pose = path.pose(at: start)
        markerNode.simdPosition = pose.marker
        markerNode.runAction(Self.flyAction(path, from: start, duration: remaining, part: .marker), forKey: "fly")
        if follow {
            cameraNode.runAction(Self.flyAction(path, from: start, duration: remaining, part: .camera), forKey: "fly")
        }
    }

    /// Stops where it is; returns the fraction reached (nil when not flying).
    @discardableResult
    func stopFlying() -> Double? {
        guard let flight else { return nil }
        let reached = flight.fraction(now: CACurrentMediaTime())
        markerNode.removeAction(forKey: "fly")
        cameraNode.removeAction(forKey: "fly")
        // Orbiting resumes around where the flight stopped.
        let target = flight.path.pose(at: reached).target
        view?.defaultCameraController.target = SCNVector3(target.x, target.y, target.z)
        self.flight = nil
        return reached
    }

    /// 0…1 along the current flight, or nil when not flying.
    var flightFraction: Double? {
        flight?.fraction(now: CACurrentMediaTime())
    }

    internal enum FlyPart {
        case camera, marker
    }

    /// Runs on SceneKit's render thread: captures only the Sendable path (see `settleAction`).
    internal nonisolated static func flyAction(
        _ path: FlyPath,
        from start: Double,
        duration: TimeInterval,
        part: FlyPart
    ) -> SCNAction {
        let action = SCNAction.customAction(duration: duration) { node, elapsed in
            let fraction = start + (1 - start) * min(Double(elapsed) / duration, 1)
            let pose = path.pose(at: fraction)
            switch part {
            case .marker:
                node.simdPosition = pose.marker
            case .camera:
                node.simdPosition = pose.camera
                node.simdLook(at: pose.target)
            }
        }
        action.timingMode = .linear
        return action
    }
}

/// Bookkeeping for one flight, kept on the controller.
struct Flight {
    let path: FlyPath
    let startFraction: Double
    let duration: TimeInterval
    let began: CFTimeInterval

    func fraction(now: CFTimeInterval) -> Double {
        min(startFraction + (1 - startFraction) * (now - began) / duration, 1)
    }
}
