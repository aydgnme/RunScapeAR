import Domain
import SwiftUI

struct RouteDetailView: View {
    @State private var viewModel: RouteDetailViewModel
    @State private var previewResetID = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(viewModel: RouteDetailViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        content
            .background(TrailTheme.canvas)
            .navigationTitle(viewModel.source == .activity ? "Activity explorer" : "Route explorer")
            .navigationBarTitleDisplayMode(.inline)
            .tint(TrailTheme.ink)
            .task { await viewModel.load() }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading, viewModel.route == nil {
            ScrollView { TrailLoadingView(title: "Bringing your route into view…") }
        } else if let error = viewModel.errorMessage {
            TrailStateView(icon: "map", title: "Route out of reach", message: error, actionTitle: "Try again") {
                Task { await viewModel.retry() }
            }
        } else if let route = viewModel.route {
            routeContent(route)
        } else {
            TrailStateView(
                icon: "map",
                title: "Route unavailable",
                message: "Go back to your library and choose another route."
            )
        }
    }

    private func routeContent(_ route: Route) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    if viewModel.source == .activity {
                        TrailBadge(
                            title: "From \(viewModel.activitySource?.title ?? "your activity library")",
                            icon: "figure.run"
                        )
                    } else {
                        TrailBadge(
                            title: "From your Strava library",
                            icon: "point.topleft.down.to.point.bottomright.curvepath"
                        )
                    }
                    Text(route.name)
                        .font(.system(.largeTitle, design: .serif, weight: .medium))
                        .tracking(-0.7)
                        .foregroundStyle(TrailTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                preview(route)
                RouteMapView(points: route.points)
                metrics(route)
                ElevationProfile(points: route.points)
                if let stats = viewModel.statistics {
                    terrainSummary(stats)
                }
            }
            .padding(24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NavigationLink {
                ARRouteView(points: route.points)
            } label: {
                HStack {
                    Image(systemName: "arkit")
                    Text("Bring it into your space")
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }
            }
            .buttonStyle(TrailButtonStyle())
            .disabled(route.points.count < 2)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(TrailTheme.canvas)
        }
    }

    private func preview(_ route: Route) -> some View {
        VStack(spacing: 0) {
            HStack {
                TrailBadge(title: "3D terrain", icon: "cube.transparent")
                Spacer()
                Button { previewResetID += 1 } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Reset 3D camera")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            if route.points.count >= 2 {
                TerrainPreviewView(points: route.points, resetRequestID: previewResetID)
                    .frame(height: 340)
            } else {
                Text("No GPS geometry available")
                    .foregroundStyle(TrailTheme.secondary)
                    .frame(height: 200)
            }
            Label("Drag to explore · Pinch to zoom · Relief ×3", systemImage: "hand.draw")
                .font(.caption)
                .foregroundStyle(TrailTheme.secondary)
                .padding(.top, 4)
                .padding(.bottom, 20)
        }
        .background(TrailTheme.surface, in: RoundedRectangle(cornerRadius: 26))
        .clipShape(RoundedRectangle(cornerRadius: 26))
    }

    private func metrics(_ route: Route) -> some View {
        let columns = Array(
            repeating: GridItem(.flexible(), alignment: .leading),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
        )
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
            TrailMetric(
                title: "Distance",
                value: String(format: "%.1f", route.distance / 1000),
                unit: "km",
                icon: "figure.run"
            )
            TrailMetric(
                title: "Elevation gain",
                value: String(format: "%.0f", route.elevationGain),
                unit: "m",
                icon: "arrow.up.right"
            )
            if let stats = viewModel.statistics {
                TrailMetric(
                    title: "Descent",
                    value: String(format: "%.0f", stats.elevationLoss),
                    unit: "m",
                    icon: "arrow.down.right"
                )
                TrailMetric(
                    title: "Highest point",
                    value: String(format: "%.0f", stats.maximumAltitude),
                    unit: "m",
                    icon: "mountain.2"
                )
            }
        }
        .padding(24)
        .background(TrailTheme.surface, in: RoundedRectangle(cornerRadius: 24))
    }

    private func terrainSummary(_ stats: RouteStatistics) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            TrailSectionHeading(title: "Read the terrain", subtitle: "The 3D route is colored by gradient.")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { legend }
                VStack(alignment: .leading, spacing: 12) { legend }
            }
            Divider().overlay(TrailTheme.line)
            Text(String(
                format: "Steepest climb %.1f%% · Steepest descent %.1f%%",
                stats.maximumGradient,
                abs(stats.steepestDescent)
            ))
            .font(.caption)
            .foregroundStyle(TrailTheme.secondary)
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var legend: some View {
        legendItem("Descent", color: .blue, icon: "arrow.down.right")
        legendItem("Flat", color: .green, icon: "arrow.right")
        legendItem("Climb", color: .orange, icon: "arrow.up.right")
        legendItem("Steep", color: .red, icon: "arrow.up")
    }

    private func legendItem(_ title: String, color: Color, icon: String) -> some View {
        Label { Text(title).foregroundStyle(TrailTheme.secondary) } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
        .font(.caption)
    }
}

#Preview {
    NavigationStack { RouteDetailView(viewModel: PreviewFactory.routeDetailViewModel()) }
}
