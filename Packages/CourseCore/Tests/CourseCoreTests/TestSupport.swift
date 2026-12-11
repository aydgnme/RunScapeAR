@testable import CourseCore
import Foundation

/// Synthetic course builders. Tracks head due north from 46°N 10°E, one point every `spacing` metres.
enum Fixture {
    static let metresPerDegreeLatitude = 2 * Double.pi * Geodesy.earthRadius / 360

    static func gpx(
        elevations: [Double?],
        spacing: Double = 20,
        name: String? = "Test course",
        kind: String = "trk"
    ) -> Data {
        var xml = #"<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1" creator="tests">"#
        let point = kind == "trk" ? "trkpt" : "rtept"
        xml += "<\(kind)>"
        if let name {
            xml += "<name>\(name)</name>"
        }
        if kind == "trk" {
            xml += "<trkseg>"
        }
        for (index, elevation) in elevations.enumerated() {
            let latitude = 46 + Double(index) * spacing / metresPerDegreeLatitude
            xml += #"<\#(point) lat="\#(latitude)" lon="10">"#
            if let elevation {
                xml += "<ele>\(elevation)</ele>"
            }
            xml += "</\(point)>"
        }
        if kind == "trk" {
            xml += "</trkseg>"
        }
        xml += "</\(kind)></gpx>"
        return Data(xml.utf8)
    }

    static func imported(elevations: [Double?], spacing: Double = 20) throws -> ImportedCourse {
        try CourseImporter().importCourse(data: gpx(elevations: elevations, spacing: spacing), fallbackName: "File")
    }

    /// A profile built directly from evenly spaced elevations (index × spacing).
    static func profile(_ elevations: [Double], spacing: Double = 20) -> ElevationProfile? {
        ProfileBuilder(thresholds: .standard).build(
            distances: elevations.indices.map { Double($0) * spacing },
            elevations: elevations,
            source: .gpx
        )
    }

    /// `count` points at a constant gradient (percent) starting from `start`, excluding the start.
    static func ramp(from start: Double, gradient: Double, count: Int, spacing: Double = 20) -> [Double] {
        (1 ... count).map { start + Double($0) * spacing * gradient / 100 }
    }

    static func flat(_ value: Double, count: Int) -> [Double] {
        Array(repeating: value, count: count)
    }
}

/// An elevation provider for DEM-fallback tests.
struct StubElevationProvider: ElevationProvider {
    enum Behaviour: Sendable {
        case constant(Double)
        case uncovered
        case failing
    }

    struct Offline: Error {}

    let behaviour: Behaviour

    func elevations(for coordinates: [Coordinate]) async throws -> [Double?] {
        switch behaviour {
        case let .constant(value):
            coordinates.indices.map { value + Double($0) }
        case .uncovered:
            coordinates.map { _ in nil }
        case .failing:
            throw Offline()
        }
    }
}
