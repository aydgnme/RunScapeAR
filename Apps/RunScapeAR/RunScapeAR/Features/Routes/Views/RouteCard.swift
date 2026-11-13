import Domain
import SwiftUI

struct RouteCard: View {
    let route: RouteSummary
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(String(format: "%02d", index))
                    .font(.system(.caption, design: .monospaced, weight: .medium))
                    .foregroundStyle(TrailTheme.accent)
                Rectangle().fill(TrailTheme.line).frame(width: 24, height: 1)
                Text("STRAVA ROUTE")
                    .font(.caption2.weight(.medium))
                    .tracking(1.5)
                    .foregroundStyle(TrailTheme.secondary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(TrailTheme.ink)
            }
            Text(route.name)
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
        .accessibilityHint("Opens route details and 3D preview")
    }

    @ViewBuilder
    private var metrics: some View {
        TrailMetric(
            title: "Distance",
            value: String(format: "%.1f", route.distance / 1000),
            unit: "km",
            icon: "point.topleft.down.to.point.bottomright.curvepath"
        )
        TrailMetric(
            title: "Elevation gain",
            value: String(format: "%.0f", route.elevationGain),
            unit: "m",
            icon: "arrow.up.right"
        )
    }
}
