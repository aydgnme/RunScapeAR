import Platform
import SwiftUI
import UniformTypeIdentifiers

/// Saved courses, most recent first (D6). Empty: a live 3D preview of the sample course (D9).
struct LibraryView: View {
    let model: AppModel
    @State private var showsImporter = false
    @State private var showsMethod = false
    @State private var pendingDelete: CourseEntry?

    var body: some View {
        NavigationStack {
            Group {
                if model.entries.isEmpty {
                    EmptyLibraryView(model: model) { showsImporter = true }
                } else {
                    list
                }
            }
            .background(TrailTheme.canvas)
            .navigationTitle("Courses")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showsImporter = true } label: { Label("Open a GPX file", systemImage: "plus") }
                        .accessibilityIdentifier("open-gpx")
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button { showsMethod = true } label: { Label("How climbs are found", systemImage: "info.circle") }
                }
            }
            .overlay {
                if model.isImporting {
                    ProgressView("Reading course…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                }
            }
        }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.gpx, .xml]) { result in
            if case let .success(url) = result {
                Task { await model.importFile(at: url) }
            }
        }
        .sheet(isPresented: $showsMethod) { ClimbMethodSheet() }
        .confirmationDialog(
            "Delete \u{201C}\(pendingDelete?.name ?? "")\u{201D}?",
            isPresented: Binding(get: { pendingDelete != nil }, set: {
                if !$0 {
                    pendingDelete = nil
                }
            }),
            titleVisibility: .visible
        ) {
            Button("Delete course", role: .destructive) {
                if let entry = pendingDelete {
                    Task { await model.delete(entry.id) }
                }
            }
        } message: {
            Text("The course and its file are removed from this iPhone.")
        }
    }

    private var list: some View {
        List {
            ForEach(model.entries) { entry in
                Button {
                    Task { await model.open(entry.id) }
                } label: {
                    LibraryRow(entry: entry)
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { pendingDelete = entry }
                }
                .listRowBackground(TrailTheme.surface)
            }
            Section {
                Text("Tip: share a GPX file from Safari, Mail or Files to RunScape to open it here.")
                    .font(.footnote)
                    .foregroundStyle(TrailTheme.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("course-list")
    }
}

private struct LibraryRow: View {
    let entry: CourseEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.name)
                .font(.body.weight(.semibold))
                .foregroundStyle(TrailTheme.ink)
            Text("\(CourseFormat.distance(entry.distance)) · \(CourseFormat.gain(entry.gain))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(TrailTheme.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("course-row")
    }
}

/// First launch: shows what the app does before you give it anything (D9).
private struct EmptyLibraryView: View {
    let model: AppModel
    let onOpenFile: () -> Void
    @State private var preview: CourseSession?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            Button {
                Task { await model.openSample() }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 24).fill(TrailTheme.surface)
                    if let preview {
                        CourseSceneView(
                            controller: preview.controller, interactive: false,
                            accessibilityLabel: "Sample course in 3D"
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                    }
                }
                .frame(height: 260)
            }
            .buttonStyle(TrailCardButtonStyle())
            .accessibilityLabel("Try the sample course")
            .accessibilityIdentifier("sample-preview")

            VStack(spacing: 8) {
                Text("Study a course before you run it")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .multilineTextAlignment(.center)
                Text("Open a GPX file to see its climbs on real terrain.")
                    .font(.subheadline)
                    .foregroundStyle(TrailTheme.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Open a GPX file", action: onOpenFile)
                .buttonStyle(TrailButtonStyle())
                .accessibilityIdentifier("empty-open-gpx")
            Button("Try the sample course") { Task { await model.openSample() } }
                .buttonStyle(TrailButtonStyle(secondary: true))
                .accessibilityIdentifier("try-sample")
            Text("You can also share a GPX file from Safari, Mail or Files to RunScape.")
                .font(.footnote)
                .foregroundStyle(TrailTheme.secondary)
                .multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
        .foregroundStyle(TrailTheme.ink)
        .padding(24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .task { await loadPreview() }
        .onDisappear { preview?.close() }
    }

    private func loadPreview() async {
        guard preview == nil,
              let url = Bundle.main.url(forResource: "SampleCourse", withExtension: "gpx"),
              let data = try? Data(contentsOf: url)
        else { return }
        let course = await Task.detached(priority: .userInitiated) { () -> Course? in
            guard let imported = try? CourseImporter().importCourse(data: data, fallbackName: "Sample") else {
                return nil
            }
            return await CourseAnalyzer().analyze(imported)
        }.value
        guard let course else { return }
        let session = CourseSession(course: course)
        preview = session
        session.start(terrain: model.terrain, firstOpen: false, reduceMotion: reduceMotion, preview: true)
    }
}
