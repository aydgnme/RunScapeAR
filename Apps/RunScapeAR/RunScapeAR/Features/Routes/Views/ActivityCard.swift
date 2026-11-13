import Domain
import SwiftUI

struct ActivityCard: View {
    let item: LibraryActivity
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(String(format: "%02d", index))
                    .font(.system(.caption, design: .monospaced, weight: .medium))
                    .foregroundStyle(TrailTheme.accent)
                Rectangle().fill(TrailTheme.line).frame(width: 24, height: 1)
                Label("\(item.source.title) · \(sportTitle)".uppercased(), systemImage: sportIcon)
                    .font(.caption2.weight(.medium))
                    .tracking(1.5)
                    .foregroundStyle(TrailTheme.secondary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(TrailTheme.ink)
            }
            Text(activity.name)
                .font(.system(.title2, design: .serif, weight: .medium))
                .foregroundStyle(TrailTheme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) { metrics }
                VStack(alignment: .leading, spacing: 18) { metrics }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TrailTheme.surface, in: RoundedRectangle(cornerRadius: 24))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens activity details and 3D preview")
    }

    private var activity: ActivitySummary {
        item.summary
    }

    @ViewBuilder
    private var metrics: some View {
        TrailMetric(
            title: "Distance",
            value: String(format: "%.1f", activity.distance / 1000),
            unit: "km",
            icon: "point.topleft.down.to.point.bottomright.curvepath"
        )
        TrailMetric(
            title: "Elevation gain",
            value: String(format: "%.0f", activity.elevationGain),
            unit: "m",
            icon: "arrow.up.right"
        )
        TrailMetric(
            title: "Moving time",
            value: Self.durationFormatter.string(from: activity.movingTime) ?? "–",
            unit: "",
            icon: "stopwatch"
        )
    }

    /// Splits Strava's CamelCase sport types ("TrailRun") into words ("Trail Run").
    private var sportTitle: String {
        activity.sportType.reduce(into: "") { result, character in
            if character.isUppercase, !result.isEmpty {
                result.append(" ")
            }
            result.append(character)
        }
    }

    private var sportIcon: String {
        let sport = activity.sportType.lowercased()
        if sport.contains("ride") {
            return "figure.outdoor.cycle"
        } else if sport.contains("hike") || sport.contains("walk") {
            return "figure.hiking"
        } else if sport.contains("swim") {
            return "figure.pool.swim"
        }
        return "figure.run"
    }

    private static let durationFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .positional
        formatter.zeroFormattingBehavior = .pad
        return formatter
    }()
}
