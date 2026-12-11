import Platform
import SwiftUI
import UniformTypeIdentifiers

/// Saved courses, most recent first (D6). Empty: a live 3D preview of the sample course (D9).
struct LibraryView: View {
    let model: AppModel
    @State private var showsImporter = false
    @State private var showsMethod = false
    @State private var showsStorage = false
    @State private var showsSources = false
    @State private var showsSettings = false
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
                ToolbarItem(placement: .primaryAction) {
                    Button { showsSources = true } label: {
                        Label("Add from Apple Health or Strava", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("add-from-sources")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button { showsSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                        .accessibilityIdentifier("settings")
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button { showsMethod = true } label: { Label("How climbs are found", systemImage: "info.circle") }
                }
                if model.shelf != nil {
                    ToolbarItem(placement: .secondaryAction) {
                        Button { showsStorage = true } label: {
                            Label("Offline terrain storage", systemImage: "internaldrive")
                        }
                        .accessibilityIdentifier("storage")
                    }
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
        .sheet(isPresented: $showsStorage) { StorageSheet(model: model) }
        .sheet(isPresented: $showsSources) { ImportSheet(model: model) }
        .sheet(isPresented: $showsSettings) { SettingsView(model: model) }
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
                    LibraryRow(entry: entry, terrain: model.shelf?.state(for: entry.id))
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
    let terrain: TerrainShelf.State?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(TrailTheme.ink)
                Text("\(CourseFormat.distance(entry.distance)) · \(CourseFormat.gain(entry.gain))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(TrailTheme.secondary)
            }
            Spacer(minLength: 0)
            terrainIcon
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("course-row")
    }

    @ViewBuilder
    private var terrainIcon: some View {
        switch terrain {
        case .offline:
            Image(systemName: "checkmark.circle")
                .foregroundStyle(TrailTheme.secondary)
                .accessibilityLabel("Available offline")
        case .downloading:
            ProgressView().controlSize(.small)
                .accessibilityLabel("Downloading terrain")
        case .notDownloaded:
            Image(systemName: "arrow.down.circle")
                .foregroundStyle(TrailTheme.secondary)
                .accessibilityLabel("Terrain not downloaded")
        case .failed:
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(TrailTheme.secondary)
                .accessibilityLabel("Terrain download stopped")
        case .checking, nil:
            EmptyView()
        }
    }
}

/// What offline terrain uses on this iPhone, with per-course removal (E8, D16).
private struct StorageSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var items: [TerrainShelf.StorageItem] = []
    @State private var temporary = 0
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if items.isEmpty, loaded {
                        Text("No courses have terrain saved yet.")
                            .foregroundStyle(TrailTheme.secondary)
                    }
                    ForEach(items) { item in
                        HStack {
                            Text(item.name).lineLimit(2)
                            Spacer()
                            Text(item.bytes.formatted(.byteCount(style: .file)))
                                .monospacedDigit()
                                .foregroundStyle(TrailTheme.secondary)
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) {
                                Task {
                                    await model.removeTerrain(item.id)
                                    await reload()
                                }
                            }
                        }
                    }
                } header: {
                    Text("Saved for offline · \(items.reduce(0) { $0 + $1.bytes }.formatted(.byteCount(style: .file)))")
                } footer: {
                    Text("Terrain for a course stays on this iPhone until you remove it here or delete the course. "
                        + "Courses that share an area share their terrain.")
                }
                Section {
                    Button("Clear temporary terrain · \(temporary.formatted(.byteCount(style: .file)))") {
                        Task {
                            await model.shelf?.clearTemporary()
                            await reload()
                        }
                    }
                    .disabled(temporary == 0)
                } footer: {
                    Text("Terrain you looked at but didn't keep. iOS may also clear it when space runs low.")
                }
            }
            .navigationTitle("Offline terrain")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task { await reload() }
        }
    }

    private func reload() async {
        guard let shelf = model.shelf else { return }
        let storage = await shelf.storage(for: model.entries)
        items = storage.items
        temporary = storage.temporary
        loaded = true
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
