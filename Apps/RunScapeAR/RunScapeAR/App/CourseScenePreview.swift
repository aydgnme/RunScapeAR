#if DEBUG
    import Platform
    import SwiftUI

    /// DEBUG-only end-to-end check of the M2 renderer (launch argument `--course-scene-preview`):
    /// flat stage at once, then real elevation tiles → terrain fade-in + route settle. Replaced by M3.
    struct CourseScenePreview: View {
        @State private var controller = CourseSceneController()
        @State private var status = "Analysing course…"
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            ZStack(alignment: .top) {
                CourseSceneView(controller: controller).ignoresSafeArea()
                Text(status)
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 8)
                    .accessibilityIdentifier("course-scene-status")
            }
            .overlay(alignment: .topTrailing) {
                Button { controller.resetCamera() } label: {
                    Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
                }
                .background(.regularMaterial, in: Circle())
                .padding()
                .accessibilityLabel("Reset camera")
            }
            .task { await load() }
        }

        private func load() async {
            do {
                let course = try await Task.detached(priority: .userInitiated) {
                    let data = Self.sampleGPX()
                    let imported = try CourseImporter().importCourse(data: data, fallbackName: "Sample")
                    return await CourseAnalyzer().analyze(imported)
                }.value
                guard let flat = CourseSceneBuilder().flat(course) else {
                    status = "No course"
                    return
                }
                controller.show(flat)
                status = "Loading terrain…"
                let service = try TerrainService(loader: TerrainLoader(store: TileStore(directories: .standard())))
                let (field, keys) = try await service.field(for: course)
                let staged = await Task.detached(priority: .userInitiated) {
                    CourseSceneBuilder().withTerrain(course, field: field, tileKeys: keys)
                }.value
                controller.applyTerrain(staged, animated: !reduceMotion)
                status = "Terrain ready · \(keys.count) tiles"
            } catch {
                status = "Terrain unavailable · \(error.localizedDescription)"
            }
        }

        /// ~12 km loop-ish line through the Dolomites (synthetic GPX; the terrain under it is real).
        nonisolated static func sampleGPX() -> Data {
            var xml = "<gpx><trk><name>Dolomites sample</name><trkseg>"
            for index in 0 ..< 2400 {
                let metres = Double(index) * 5
                let latitude = 46.52 + metres / 111_195 * 0.6
                let longitude = 12.05 + sin(metres / 1500) * 0.02 + metres / 78_000 * 0.4
                let elevation = 1800 + 500 * sin(metres / 3000)
                xml += "<trkpt lat=\"\(latitude)\" lon=\"\(longitude)\"><ele>\(elevation)</ele></trkpt>"
            }
            return Data((xml + "</trkseg></trk></gpx>").utf8)
        }
    }
#endif
