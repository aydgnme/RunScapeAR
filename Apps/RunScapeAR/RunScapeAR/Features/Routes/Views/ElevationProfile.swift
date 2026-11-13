import Charts
import Domain
import SwiftUI

struct ElevationProfile: View {
    let points: [TrackPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            TrailSectionHeading(title: "The shape of your route", subtitle: "Elevation · metres above sea level")
            if points.count >= 2 {
                Chart(Array(samples.enumerated()), id: \.offset) { _, point in
                    AreaMark(
                        x: .value("Distance (km)", point.distance / 1000),
                        yStart: .value("Base", altitudeRange.lowerBound),
                        yEnd: .value("Elevation (m)", point.altitude)
                    )
                    .foregroundStyle(LinearGradient(
                        colors: [TrailTheme.accent.opacity(0.24), TrailTheme.accent.opacity(0.02)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    LineMark(
                        x: .value("Distance (km)", point.distance / 1000),
                        y: .value("Elevation (m)", point.altitude)
                    )
                    .foregroundStyle(TrailTheme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartYScale(domain: altitudeRange)
                .chartXAxisLabel("Distance (km)", alignment: .trailing)
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
                .frame(height: 170)
                .accessibilityLabel("Route elevation profile")
            } else {
                Text("Elevation data isn't available for this route.")
                    .font(.subheadline)
                    .foregroundStyle(TrailTheme.secondary)
            }
        }
        .padding(24)
        .background(TrailTheme.surface, in: RoundedRectangle(cornerRadius: 24))
    }

    private var altitudeRange: ClosedRange<Double> {
        let minimum = points.map(\.altitude).min() ?? 0
        let maximum = points.map(\.altitude).max() ?? minimum
        let padding = max((maximum - minimum) * 0.15, 5)
        return (minimum - padding) ... (maximum + padding)
    }

    private var samples: [TrackPoint] {
        let step = max(1, points.count / 250)
        var result = stride(from: 0, to: points.count, by: step).map { points[$0] }
        if let last = points.last, result.last != last {
            result.append(last)
        }
        return result
    }
}
