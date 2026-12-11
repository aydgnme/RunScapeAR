import Charts
import Platform
import SwiftUI

/// The elevation profile with climbs marked. Drag scrubs (marker in 3D); a tap selects the
/// climb or descent under the finger (D15). VoiceOver steps through climbs (D14).
struct ElevationProfileChart: View {
    let session: CourseSession
    let onSelect: (CourseSection) -> Void
    @State private var dragStart: CGPoint?

    var body: some View {
        let course = session.course
        Chart {
            ForEach(course.climbs + course.notableSections) { section in
                RectangleMark(
                    xStart: .value("Start", CourseFormat.axisValue(section.startDistance)),
                    xEnd: .value("End", CourseFormat.axisValue(section.endDistance)),
                    yStart: .value("Bottom", yDomain.lowerBound),
                    yEnd: .value("Top", yDomain.upperBound)
                )
                .foregroundStyle(band(for: section))
            }
            ForEach(session.chartPoints) { point in
                AreaMark(
                    x: .value("Distance", CourseFormat.axisValue(point.distance)),
                    yStart: .value("Floor", yDomain.lowerBound),
                    yEnd: .value("Elevation", point.elevation)
                )
                .foregroundStyle(TrailTheme.ink.opacity(0.14))
                LineMark(
                    x: .value("Distance", CourseFormat.axisValue(point.distance)),
                    y: .value("Elevation", point.elevation)
                )
                .foregroundStyle(TrailTheme.ink)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            if let scrub = session.scrubDistance {
                RuleMark(x: .value("Marker", CourseFormat.axisValue(scrub)))
                    .foregroundStyle(TrailTheme.ink)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartYScale(domain: yDomain)
        .chartXAxisLabel(CourseFormat.axisUnit, alignment: .trailing)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .highPriorityGesture(scrubGesture(proxy: proxy, geometry: geometry))
            }
        }
        .sensoryFeedback(.selection, trigger: session.sectionID(at: session.scrubDistance))
        .accessibilityElement()
        .accessibilityLabel("Elevation profile")
        .accessibilityValue(session.selection.map {
            $0.spokenDescription(isHardest: $0 == session.hardest)
        } ?? "Swipe up or down to step through climbs")
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1)
        }
        .accessibilityIdentifier("elevation-profile")
    }

    /// Lowest to highest point with a little headroom, so the profile's shape fills the chart.
    private var yDomain: ClosedRange<Double> {
        guard let profile = session.course.profile else { return 0 ... 1 }
        let padding = max((profile.maximum - profile.minimum) * 0.08, 10)
        return (profile.minimum - padding) ... (profile.maximum + padding)
    }

    private func band(for section: CourseSection) -> Color {
        section == session.selection ? TrailTheme.ink.opacity(0.22) : Color(red: 0.89, green: 0.64, blue: 0.23)
            .opacity(0.16)
    }

    private func scrubGesture(proxy: ChartProxy, geometry: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil {
                    dragStart = value.startLocation
                }
                guard hypot(value.translation.width, value.translation.height) > 6 else { return }
                if let distance = distance(at: value.location, proxy: proxy, geometry: geometry) {
                    session.scrub(to: distance)
                }
            }
            .onEnded { value in
                defer { dragStart = nil }
                if hypot(value.translation.width, value.translation.height) <= 6 {
                    if let distance = distance(at: value.location, proxy: proxy, geometry: geometry),
                       let section = session.section(at: distance)
                    {
                        onSelect(section)
                    }
                } else {
                    session.endScrub()
                }
            }
    }

    private func distance(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Double? {
        guard let plot = proxy.plotFrame else { return nil }
        let x = location.x - geometry[plot].origin.x
        guard let value: Double = proxy.value(atX: x) else { return nil }
        return CourseFormat.metres(fromAxis: value)
    }

    private func step(_ offset: Int) {
        let climbs = session.course.climbs.isEmpty ? session.course.notableSections : session.course.climbs
        guard !climbs.isEmpty else { return }
        let current = session.selection.flatMap { climbs.firstIndex(of: $0) } ?? (offset > 0 ? -1 : climbs.count)
        let next = min(max(current + offset, 0), climbs.count - 1)
        onSelect(climbs[next])
    }
}
