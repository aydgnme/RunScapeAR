import MapKit
import Platform
import SwiftUI

/// The course on Apple Maps satellite imagery with Apple's own 3D relief: real landmarks, paths
/// and place names next to the 3D terrain view. Selection and the scrub marker carry over.
struct CourseMapView: View {
    let session: CourseSession
    @State private var position: MapCameraPosition = .automatic

    private var line: [CLLocationCoordinate2D] {
        session.course.renderLine.vertices.map(\.coordinate.location)
    }

    var body: some View {
        Map(position: $position) {
            MapPolyline(coordinates: line)
                .stroke(.white, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: line)
                .stroke(
                    Color(red: 0.98, green: 0.45, blue: 0.13),
                    style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                )
            if let selection = session.selection {
                MapPolyline(coordinates: section(selection))
                    .stroke(TrailTheme.forest, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            if let start = line.first {
                Annotation("Start", coordinate: start, anchor: .center) { dot(TrailTheme.forest) }
            }
            if let finish = line.last, line.count > 1 {
                Annotation("Finish", coordinate: finish, anchor: .center) { dot(.white) }
            }
            if let insights = session.insights {
                Marker(
                    CourseFormat.elevation(insights.summit.elevation),
                    systemImage: "mountain.2.fill",
                    coordinate: session.course.renderLine.coordinate(atDistance: insights.summit.distance).location
                )
                .tint(TrailTheme.forest)
            }
            if let distance = session.scrubDistance {
                Annotation("", coordinate: session.course.renderLine.coordinate(atDistance: distance).location) {
                    dot(TrailTheme.ink)
                }
            }
        }
        .mapStyle(.imagery(elevation: .realistic))
        .mapControls {
            MapCompass()
            MapScaleView()
            MapPitchToggle()
        }
        .onChange(of: session.selection) { frame(session.selection) }
        .accessibilityIdentifier("course-map")
    }

    private func section(_ section: CourseSection) -> [CLLocationCoordinate2D] {
        let vertices = session.course.renderLine.vertices.filter {
            $0.distance >= section.startDistance && $0.distance <= section.endDistance
        }.map(\.coordinate.location)
        let line = session.course.renderLine
        return [line.coordinate(atDistance: section.startDistance).location] + vertices
            + [line.coordinate(atDistance: section.endDistance).location]
    }

    private func frame(_ selection: CourseSection?) {
        guard let selection else {
            withAnimation { position = .automatic }
            return
        }
        let points = section(selection).map(MKMapPoint.init)
        guard let first = points.first else { return }
        let rect = points.reduce(MKMapRect(origin: first, size: MKMapSize(width: 0, height: 0))) {
            $0.union(MKMapRect(origin: $1, size: MKMapSize(width: 0, height: 0)))
        }
        withAnimation { position = .rect(rect.insetBy(dx: -rect.width * 0.4 - 300, dy: -rect.height * 0.4 - 300)) }
    }

    private func dot(_ colour: Color) -> some View {
        Circle()
            .fill(colour)
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(.white, lineWidth: 2))
    }
}

extension Coordinate {
    var location: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
