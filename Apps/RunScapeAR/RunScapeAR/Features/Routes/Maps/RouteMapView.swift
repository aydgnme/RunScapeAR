import Domain
import MapKit
import Platform
import SwiftUI

struct RouteMapView: View {
    let points: [TrackPoint]
    @State private var satellite = false
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        if let geometry = RouteMapGeometry(points: points) {
            VStack(alignment: .leading, spacing: 14) {
                TrailSectionHeading(title: "On the map", subtitle: "Follow the route in its real surroundings.")
                Picker("Map appearance", selection: $satellite) {
                    Text("Trail map").tag(false)
                    Text("Satellite").tag(true)
                }
                .pickerStyle(.segmented)
                Map(position: $position, interactionModes: [.pan, .zoom, .rotate, .pitch]) {
                    MapPolyline(coordinates: geometry.points.map { geometry.coordinate(for: $0) })
                        .stroke(.orange, lineWidth: 4)
                    if let first = geometry.points.first {
                        Annotation("Start", coordinate: geometry.coordinate(for: first)) {
                            endpoint("S", color: .green)
                        }
                    }
                    if let last = geometry.points.last {
                        Annotation("Finish", coordinate: geometry.coordinate(for: last)) {
                            endpoint("F", color: .orange)
                        }
                    }
                }
                .mapStyle(satellite ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic))
                .mapControls { MapScaleView() }
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .accessibilityLabel("Route map with start and finish markers")
                .overlay(alignment: .topTrailing) {
                    Button {
                        withAnimation { position = camera(for: geometry) }
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .frame(width: 44, height: 44)
                            .background(.regularMaterial, in: Circle())
                    }
                    .accessibilityLabel("Show entire route")
                    .padding(10)
                }
                .onAppear { position = camera(for: geometry) }
            }
        } else {
            Text("A map needs at least two valid GPS points.")
                .font(.subheadline)
                .foregroundStyle(TrailTheme.secondary)
        }
    }

    private func camera(for geometry: RouteMapGeometry) -> MapCameraPosition {
        .camera(MapCamera(
            centerCoordinate: MKMapPoint(x: geometry.mapRect.midX, y: geometry.mapRect.midY).coordinate,
            distance: geometry.widthInMeters * 2.2, heading: 0, pitch: 55
        ))
    }

    private func endpoint(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.caption.bold())
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
    }
}
