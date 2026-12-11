import Foundation
import Platform

/// Number formatting for course data. Units follow the iPhone's region (DESIGN.md §7: no toggle):
/// metric regions get km and m, others miles and feet. Unknown values are "—", never 0.
enum CourseFormat {
    static var usesMetric: Bool {
        Locale.current.measurementSystem == .metric
    }

    private static let feetPerMetre = 3.280_84
    private static let metresPerMile = 1609.344

    static func distance(_ metres: Double) -> String {
        "\(axisValue(metres).formatted(.number.precision(.fractionLength(1)))) \(axisUnit)"
    }

    static func elevation(_ metres: Double) -> String {
        let value = usesMetric ? metres : metres * feetPerMetre
        return "\(value.formatted(.number.precision(.fractionLength(0)))) \(usesMetric ? "m" : "ft")"
    }

    static func gain(_ metres: Double?) -> String {
        guard let metres else { return "—" }
        return "+\(elevation(metres))"
    }

    static func loss(_ metres: Double?) -> String {
        guard let metres else { return "—" }
        return "−\(elevation(metres))"
    }

    /// "km 18.2" / "mi 11.3": a position along the course.
    static func marker(_ metres: Double) -> String {
        "\(axisUnit) \(axisValue(metres).formatted(.number.precision(.fractionLength(1))))"
    }

    static func percent(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(1))))%"
    }

    /// Profile x-axis value: kilometres or miles.
    static func axisValue(_ metres: Double) -> Double {
        usesMetric ? metres / 1000 : metres / metresPerMile
    }

    static func metres(fromAxis value: Double) -> Double {
        usesMetric ? value * 1000 : value * metresPerMile
    }

    static var axisUnit: String {
        usesMetric ? "km" : "mi"
    }

    static func source(_ status: ElevationStatus) -> String {
        switch status {
        case .available(.gpx): "Elevation: GPX"
        case .available(.terrain): "Elevation: terrain data"
        case .pending: "Elevation: waiting for terrain data"
        case .unavailable: "Elevation: not available for this area"
        }
    }
}

extension CourseSection {
    /// "Climb 3", "Descent 2", "Section 1": the one identifier used everywhere (D10).
    var title: String {
        switch kind {
        case .climb: "Climb \(number)"
        case .descent: "Descent \(number)"
        case .notableClimb, .notableDescent: "Section \(number)"
        }
    }

    var isDescending: Bool {
        kind == .descent || kind == .notableDescent
    }

    var change: String {
        isDescending ? CourseFormat.loss(elevationChange) : CourseFormat.gain(elevationChange)
    }

    /// "+410 m · 14.6% · km 18.2"
    var summary: String {
        "\(change) · \(CourseFormat.percent(averageGradient)) · \(CourseFormat.marker(startDistance))"
    }

    /// "max 28% · 200 m" (D17: derived metrics are always labelled with their window).
    var maximumLabel: String {
        let window = AnalysisThresholds.standard.sustainedGradientWindow
        return "max \(CourseFormat.percent(maximumSustainedGradient)) · \(CourseFormat.elevation(window))"
    }

    /// VoiceOver row label (D14).
    func spokenDescription(isHardest: Bool) -> String {
        let unitWord = CourseFormat.usesMetric ? "kilometre" : "mile"
        let start = CourseFormat.axisValue(startDistance).formatted(.number.precision(.fractionLength(1)))
        let end = CourseFormat.axisValue(endDistance).formatted(.number.precision(.fractionLength(1)))
        let window = CourseFormat.elevation(AnalysisThresholds.standard.sustainedGradientWindow)
        let parts: [String?] = [
            title, isHardest ? "hardest" : nil, "\(unitWord) \(start) to \(end)",
            "\(CourseFormat.elevation(elevationChange)) \(isDescending ? "descent" : "gain")",
            "average \(CourseFormat.percent(averageGradient))",
            "maximum \(CourseFormat.percent(maximumSustainedGradient)) over \(window)"
        ]
        return parts.compactMap(\.self).joined(separator: ", ")
    }
}
