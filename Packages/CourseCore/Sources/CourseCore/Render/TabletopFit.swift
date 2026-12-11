import Foundation

/// Size of the course on a table in AR (D7): it lands about 40 cm across its longest side, and
/// pinching keeps it between 10 cm and 1.2 m so it can neither vanish nor swallow the room.
public struct TabletopFit: Sendable, Equatable {
    public static let defaultFootprint: Float = 0.4
    public static let minimumFootprint: Float = 0.1
    public static let maximumFootprint: Float = 1.2

    /// Longest horizontal side of the model, in model units (`CourseFrame.modelSize`).
    public let modelSize: Float

    public init(modelSize: Float = 1) {
        self.modelSize = max(modelSize, .ulpOfOne)
    }

    /// Scale that makes the model `defaultFootprint` metres across.
    public var initialScale: Float {
        Self.defaultFootprint / modelSize
    }

    public var scaleRange: ClosedRange<Float> {
        (Self.minimumFootprint / modelSize) ... (Self.maximumFootprint / modelSize)
    }

    public func clamped(_ scale: Float) -> Float {
        guard scale.isFinite else { return initialScale }
        return min(max(scale, scaleRange.lowerBound), scaleRange.upperBound)
    }

    /// Metres across the longest side at a scale, for the "52 cm wide" hint.
    public func footprint(atScale scale: Float) -> Float {
        modelSize * scale
    }
}
