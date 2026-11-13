import Domain

public enum GradientClass: Int, Sendable, Equatable, CaseIterable {
    case steepDescent
    case descent
    case flat
    case moderateClimb
    case steepClimb
}

public struct GradientClassifier: Sendable {
    public let smoothingWindow: Int

    public static let steepDescentThreshold = -8.0
    public static let descentThreshold = -3.0
    public static let moderateClimbThreshold = 3.0
    public static let steepClimbThreshold = 8.0

    public init(smoothingWindow: Int = 3) {
        self.smoothingWindow = max(1, smoothingWindow)
    }

    public func classify(
        _ points: [TrackPoint]
    ) -> [GradientClass] {
        gradients(points).map(classifyGradient)
    }

    public func gradients(
        _ points: [TrackPoint]
    ) -> [Double] {
        guard points.count >= 2 else { return [] }

        let smoothed = smoothAltitudes(points)

        return zip(
            points,
            points.dropFirst()
        ).enumerated().map { index, pair in
            let (current, next) = pair
            let horizontalDistance = next.distance - current.distance
            guard horizontalDistance > 0.5 else { return 0 }

            let altitudeChange = smoothed[index + 1] - smoothed[index]
            return (altitudeChange / horizontalDistance) * 100
        }
    }

    private func smoothAltitudes(
        _ points: [TrackPoint]
    ) -> [Double] {
        let altitudes = points.map(\.altitude)
        guard smoothingWindow > 1,
              altitudes.count > smoothingWindow
        else { return altitudes }

        let half = smoothingWindow / 2
        return altitudes.indices.map { index in
            let lower = max(0, index - half)
            let upper = min(altitudes.count - 1, index + half)
            let window = altitudes[lower ... upper]
            return window.reduce(0, +) / Double(window.count)
        }
    }

    private func classifyGradient(
        _ gradient: Double
    ) -> GradientClass {
        switch gradient {
        case ..<Self.steepDescentThreshold:
            .steepDescent
        case ..<Self.descentThreshold:
            .descent
        case ..<Self.moderateClimbThreshold:
            .flat
        case ..<Self.steepClimbThreshold:
            .moderateClimb
        default:
            .steepClimb
        }
    }
}
