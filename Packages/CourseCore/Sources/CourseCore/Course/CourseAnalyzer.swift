import Foundation

/// What the user can be told about a course's elevation.
public enum ElevationStatus: Sendable, Equatable {
    /// Elevation numbers are available from the given source.
    case available(ElevationSource)
    /// The file has no usable elevation and the terrain model could not be reached yet
    /// (offline, or no provider). Analysis runs once more when terrain data arrives.
    case pending
    /// Neither the file nor the terrain model has elevation for this course. Never invented.
    case unavailable
}

/// A fully analysed course. Value type, safe to build off the main actor and to cache.
public struct Course: Sendable, Equatable, Identifiable {
    /// Content hash of the imported file.
    public let id: String
    public let name: String
    /// `AnalysisThresholds.analysisVersion` at the time of analysis.
    public let analysisVersion: Int
    public let selectedKind: GPXPath.Kind
    public let candidateCount: Int
    /// Full-resolution samples, original elevations untouched.
    public let samples: [CourseSample]
    public let elevationStatus: ElevationStatus
    /// The one processed elevation series; nil unless elevation is available.
    public let profile: ElevationProfile?
    /// Climbs in route order ("Climb N").
    public let climbs: [CourseSection]
    /// Descents in route order.
    public let descents: [CourseSection]
    /// Only filled when the course has no qualifying climb.
    public let notableSections: [CourseSection]
    /// Up to `keyClimbCount` climbs by descending score; never padded.
    public let keyClimbs: [CourseSection]
    public let renderLine: RenderLine

    public var distance: Double {
        samples.last?.distance ?? 0
    }

    /// False when the analysis rules changed since this course was analysed (re-analyse it).
    public var isCurrent: Bool {
        analysisVersion == AnalysisThresholds.analysisVersion
    }
}

public struct CourseAnalyzer: Sendable {
    public let thresholds: AnalysisThresholds
    private let elevationProvider: (any ElevationProvider)?

    public init(thresholds: AnalysisThresholds = .standard, elevationProvider: (any ElevationProvider)? = nil) {
        self.thresholds = thresholds
        self.elevationProvider = elevationProvider
    }

    public func analyze(_ imported: ImportedCourse) async -> Course {
        let (status, profile) = await elevation(for: imported.samples)
        let detector = SectionDetector(thresholds: thresholds)
        let climbs = profile.map { detector.sections(.climb, in: $0, requiring: detector.climbRequirements) } ?? []
        let descents = profile.map { detector.sections(.descent, in: $0, requiring: detector.climbRequirements) } ?? []
        let notable = climbs.isEmpty ? profile.map { notableSections(in: $0, detector: detector) } ?? [] : []
        let keyClimbs = climbs
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.number < $1.number }
            .prefix(thresholds.keyClimbCount)
        return Course(
            id: imported.contentHash,
            name: imported.name,
            analysisVersion: AnalysisThresholds.analysisVersion,
            selectedKind: imported.selectedKind,
            candidateCount: imported.candidateCount,
            samples: imported.samples,
            elevationStatus: status,
            profile: profile,
            climbs: climbs,
            descents: descents,
            notableSections: notable,
            keyClimbs: Array(keyClimbs),
            renderLine: LineSimplifier(thresholds: thresholds).simplify(imported.samples)
        )
    }

    private func notableSections(in profile: ElevationProfile, detector: SectionDetector) -> [CourseSection] {
        let rules = detector.notableRequirements
        let rising = detector.sections(.notableClimb, in: profile, requiring: rules)
        let falling = detector.sections(.notableDescent, in: profile, requiring: rules)
        return (rising + falling).sorted { $0.startDistance < $1.startDistance }
    }

    /// GPX first; terrain model when the file's elevation is unusable; never invented (D6).
    private func elevation(for samples: [CourseSample]) async -> (ElevationStatus, ElevationProfile?) {
        let distances = samples.map(\.distance)
        let builder = ProfileBuilder(thresholds: thresholds)
        let validator = ElevationValidator(thresholds: thresholds)
        let cleaned = validator.clean(samples)
        if validator.isUsable(cleaned), let profile = builder.build(
            distances: distances,
            elevations: cleaned,
            source: .gpx
        ) {
            return (.available(.gpx), profile)
        }
        guard let elevationProvider else { return (.pending, nil) }
        let fallback: [Double?]
        do {
            fallback = try await elevationProvider.elevations(for: samples.map(\.coordinate))
        } catch {
            return (.pending, nil)
        }
        guard fallback.count == samples.count else { return (.unavailable, nil) }
        let ranged = fallback.map { value in value.flatMap { thresholds.elevationRange.contains($0) ? $0 : nil } }
        guard validator.isUsable(ranged),
              let profile = builder.build(distances: distances, elevations: ranged, source: .terrain)
        else { return (.unavailable, nil) }
        return (.available(.terrain), profile)
    }
}
