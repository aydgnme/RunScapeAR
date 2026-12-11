import Platform
import SwiftUI

/// "What am I in for?": time to the summit and to the finish, the highest and lowest points,
/// how much goes downhill and the steepest parts. Every number comes from the processed profile.
struct CourseInfoCard: View {
    let insights: CourseInsights
    let model: PaceModel
    let onSummit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Course info").font(.subheadline.weight(.semibold))
                Spacer()
                Text("Estimate: \(model.title)")
                    .font(.caption)
                    .foregroundStyle(TrailTheme.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Button(action: onSummit) {
                        cell(
                            "To the summit",
                            "~\(CourseFormat.duration(insights.timeToSummit))",
                            detail: CourseFormat.marker(insights.summit.distance)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows the summit on the terrain")
                    cell("Whole course", "~\(CourseFormat.duration(insights.totalTime))", detail: nil)
                }
                GridRow {
                    cell("Highest point", CourseFormat.elevation(insights.summit.elevation), detail: nil)
                    cell("Lowest point", CourseFormat.elevation(insights.lowPoint.elevation), detail: nil)
                }
                GridRow {
                    cell("Total climb", CourseFormat.gain(insights.gain), detail: nil)
                    cell(
                        "Total descent",
                        CourseFormat.loss(insights.loss),
                        detail: "\(CourseFormat.distance(insights.downhillDistance)) downhill"
                    )
                }
                if insights.steepestClimb != nil || insights.steepestDescent != nil {
                    GridRow {
                        cell("Steepest climb", insights.steepestClimb.map(CourseFormat.percent) ?? "—", detail: nil)
                        cell(
                            "Steepest descent",
                            insights.steepestDescent.map(CourseFormat.percent) ?? "—",
                            detail: nil
                        )
                    }
                }
            }
            Text("Moving time, without stops. Change the method in Settings.")
                .font(.caption)
                .foregroundStyle(TrailTheme.secondary)
        }
        .padding(14)
        .background(TrailTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("course-info")
    }

    private func cell(_ title: String, _ value: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(TrailTheme.secondary)
            Text(value).font(.headline.monospacedDigit())
            if let detail {
                Text(detail).font(.caption2.monospacedDigit()).foregroundStyle(TrailTheme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
