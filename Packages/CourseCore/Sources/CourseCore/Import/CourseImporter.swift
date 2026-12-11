import CryptoKit
import Foundation

public enum CourseImportError: Error, Equatable {
    case fileTooLarge(bytes: Int)
    case tooManyPoints(count: Int)
    case malformed(line: Int)
    /// The file has no `<trk>` or `<rte>` at all.
    case noRoute
    /// Tracks/routes exist, but none has two valid points a non-zero distance apart.
    case tooFewPoints
}

/// The result of importing a GPX file: validated full-resolution samples, before any analysis.
public struct ImportedCourse: Sendable, Equatable {
    /// Hex SHA-256 of the file bytes. Identifies duplicates.
    public let contentHash: String
    public let name: String
    /// Which kind of path was used when the file had several.
    public let selectedKind: GPXPath.Kind
    /// How many usable tracks and routes the file contained (the UI explains a choice when > 1).
    public let candidateCount: Int
    public let samples: [CourseSample]

    public var distance: Double {
        samples.last?.distance ?? 0
    }
}

public struct CourseImporter: Sendable {
    public let thresholds: AnalysisThresholds

    public init(thresholds: AnalysisThresholds = .standard) {
        self.thresholds = thresholds
    }

    /// Validates and selects the course. Rule: the longest `<trk>` by distance; if the file has
    /// no usable track, the longest `<rte>`.
    public func importCourse(data: Data, fallbackName: String) throws -> ImportedCourse {
        guard data.count <= thresholds.maximumFileBytes else {
            throw CourseImportError.fileTooLarge(bytes: data.count)
        }
        let document: GPXDocument
        do {
            document = try GPXParser().parse(data)
        } catch let error as GPXParser.MalformedError {
            throw CourseImportError.malformed(line: error.line)
        }
        guard document.pointCount <= thresholds.maximumPoints else {
            throw CourseImportError.tooManyPoints(count: document.pointCount)
        }
        guard !document.paths.isEmpty else { throw CourseImportError.noRoute }

        let candidates = document.paths.compactMap(Candidate.init)
        let tracks = candidates.filter { $0.path.kind == .track }
        let pool = tracks.isEmpty ? candidates : tracks
        guard let chosen = pool.max(by: { $0.distance < $1.distance }) else {
            throw CourseImportError.tooFewPoints
        }
        return ImportedCourse(
            contentHash: Self.hash(data),
            name: Self.name(path: chosen.path, document: document, fallback: fallbackName),
            selectedKind: chosen.path.kind,
            candidateCount: candidates.count,
            samples: chosen.samples
        )
    }

    private struct Candidate {
        let path: GPXPath
        let samples: [CourseSample]
        var distance: Double {
            samples.last?.distance ?? 0
        }

        init?(_ path: GPXPath) {
            var samples: [CourseSample] = []
            samples.reserveCapacity(path.points.count)
            var previous: Coordinate?
            var distance = 0.0
            for point in path.points {
                let coordinate = Coordinate(latitude: point.latitude, longitude: point.longitude)
                guard coordinate.isValid else { continue }
                if let previous {
                    distance += Geodesy.distance(previous, coordinate)
                }
                previous = coordinate
                samples.append(CourseSample(coordinate: coordinate, elevation: point.elevation, distance: distance))
            }
            guard samples.count >= 2, distance > 0 else { return nil }
            self.path = path
            self.samples = samples
        }
    }

    private static func name(path: GPXPath, document: GPXDocument, fallback: String) -> String {
        let candidates = [path.name, document.name, fallback]
        for candidate in candidates {
            if let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
        }
        return "Course"
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
