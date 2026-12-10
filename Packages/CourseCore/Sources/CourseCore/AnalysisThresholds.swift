/// Every tunable number in course analysis lives here, in one place.
///
/// These are provisional defaults (eng-review addendum E10 / design doc §5). They are tuned only
/// against the corpus *tuning* split; the held-out split is never used for tuning.
///
/// Changing any value that alters analysis results **must** bump `analysisVersion`, so cached
/// courses are re-analysed and "a climb means the same thing on every route" (D10) stays true.
public struct AnalysisThresholds: Sendable, Equatable {
    /// Version of the analysis rules. Stored with every cached course.
    public static let analysisVersion = 1

    public static let standard = AnalysisThresholds()

    // MARK: Import limits

    /// Files above this size are rejected before parsing.
    public var maximumFileBytes = 20 * 1024 * 1024
    /// Files with more track/route points than this are rejected.
    public var maximumPoints = 300_000

    // MARK: Elevation validation

    /// Plausible terrestrial elevation range in metres; values outside are treated as missing.
    public var elevationRange: ClosedRange<Double> = -500 ... 9000
    /// Share of points that must carry a usable elevation for GPX elevation to be used at all.
    public var minimumUsableElevationShare = 0.9
    /// A sample-to-sample change steeper than this (percent) is a spike candidate…
    public var spikeGradient = 100.0
    /// …but only if it also jumps by at least this many metres.
    public var spikeMinimumJump = 10.0
    /// After this many consecutive rejected samples the validator re-anchors (a real step, not a spike).
    public var spikeReanchorCount = 5

    // MARK: Profile smoothing

    /// Distance between resampled profile points, in metres.
    public var resampleSpacing = 20.0
    /// Elevation gain/loss ignores changes smaller than this (hysteresis), in metres.
    public var gainDeadband = 3.0

    // MARK: Climbs and descents

    /// Minimum elevation change of a climb (or descent), in metres.
    public var climbMinimumGain = 30.0
    /// Minimum average gradient of a climb (or descent), in percent.
    public var climbMinimumAverageGradient = 4.0
    /// A dip (or bump) up to this size inside a climb (or descent) does not end it, in metres.
    public var dipMergeTolerance = 10.0
    /// Window for the "maximum sustained gradient" figure, in metres.
    public var sustainedGradientWindow = 200.0
    /// Number of ranked Key Climbs shown. Never padded.
    public var keyClimbCount = 3

    // MARK: Notable sections (only when a course has no qualifying climb)

    public var notableMinimumGain = 15.0
    public var notableMinimumAverageGradient = 10.0
    public var notableMinimumLength = 100.0

    // MARK: Render line

    /// Douglas–Peucker tolerance for the render line, in metres (doubled until the cap is met).
    public var renderTolerance = 5.0
    /// Upper bound on render-line vertices.
    public var maximumRenderPoints = 2000

    public init() {}
}
