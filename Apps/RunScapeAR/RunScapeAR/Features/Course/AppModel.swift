import Foundation
import Observation
import Platform
import UniformTypeIdentifiers

extension UTType {
    static let gpx = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml)
}

/// Why an import failed, in the words the import sheet shows (design states table).
struct ImportFailure: Identifiable, Equatable {
    let id = UUID()
    let title = "This file has no route we can read"
    let reason: String

    init(_ error: any Error) {
        switch error {
        case CourseImportError.noRoute: reason = "It has no track or route."
        case CourseImportError.tooFewPoints: reason = "Its track has fewer than two usable points."
        case CourseImportError.fileTooLarge: reason = "It is over 20 MB."
        case let CourseImportError.tooManyPoints(count):
            reason = "It has \(count.formatted()) points; the limit is 300,000."
        case let CourseImportError.malformed(line): reason = "It is damaged near line \(line)."
        default: reason = "It couldn't be opened."
        }
    }
}

/// App state: the library, which screen is showing, and imports (D6: launch reopens the last course).
@Observable
final class AppModel {
    enum Screen: Equatable {
        case starting
        case library
        case course
    }

    private(set) var screen: Screen = .starting
    private(set) var entries: [CourseEntry] = []
    private(set) var session: CourseSession?
    private(set) var isImporting = false
    var importFailure: ImportFailure?
    /// One-line toast ("Already in your library").
    var notice: String?
    /// Set by the view from the environment before opening courses.
    var reduceMotion = false

    private let library: CourseLibrary
    let terrain: TerrainService?
    let settings: AppSettings
    let sources: CourseSources
    /// Offline terrain per course; nil when terrain is off (UI tests run with `--offline`).
    let shelf: TerrainShelf?
    private var noticeTask: Task<Void, Never>?
    /// Courses already re-analysed after terrain arrived, so a still-pending one doesn't loop.
    private var reanalysed: Set<String> = []

    init(
        library: CourseLibrary,
        terrain: TerrainService?,
        settings: AppSettings = AppSettings(),
        sources: CourseSources = CourseSources(testing: true)
    ) {
        self.library = library
        self.terrain = terrain
        self.settings = settings
        self.sources = sources
        shelf = terrain.map { TerrainShelf(terrain: OfflineTerrain(service: $0)) }
        shelf?.onDownloaded = { [weak self] id in
            Task { await self?.downloaded(id) }
        }
    }

    /// Production wiring. `--ui-testing` uses a fresh library so tests start empty.
    static func live(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppModel {
        let testing = arguments.contains("--ui-testing")
        let directory = testing
            ? FileManager.default.temporaryDirectory.appending(path: "ui-tests-\(UUID().uuidString)")
            : (try? CourseLibrary.standardDirectory())
            ?? FileManager.default.temporaryDirectory.appending(path: "Courses")
        let offline = arguments.contains("--offline")
        // UI tests get their own tile store so they never reuse (or fill) the real one.
        let tiles = testing
            ? TileStore.Directories(
                cache: directory.appending(path: "tiles-cache"),
                retained: directory.appending(path: "tiles-offline")
            )
            : try? TileStore.Directories.standard()
        // One tile store for the 3D view, offline terrain and the elevation fallback (D6).
        let loader = offline ? nil : tiles.flatMap { try? TileStore(directories: $0) }.map { TerrainLoader(store: $0) }
        let analyzer = CourseAnalyzer(elevationProvider: loader.map { TerrainElevationProvider(loader: $0) })
        // A library that can't create its folder is unrecoverable; tests cover the happy path.
        let library = try! CourseLibrary(directory: directory, analyzer: analyzer) // swiftlint:disable:this force_try
        let settings = testing
            ? AppSettings(defaults: UserDefaults(suiteName: "ui-tests-\(UUID().uuidString)") ?? .standard)
            : AppSettings()
        return AppModel(
            library: library, terrain: loader.map { TerrainService(loader: $0) }, settings: settings,
            sources: CourseSources(testing: testing)
        )
    }

    func start() async {
        entries = await library.entries()
        if ProcessInfo.processInfo.arguments.contains("--open-sample") {
            await openSample()
        } else if let last = await library.lastOpened() {
            await open(last.id)
        } else {
            screen = .library
        }
        // After the first screen is up, so background work never delays it.
        await refreshTerrain()
    }

    func open(_ id: String) async {
        guard let entry = entries.first(where: { $0.id == id }) else {
            screen = .library
            return
        }
        do {
            let course = try await library.course(id: id)
            show(CourseSession(course: course, settings: settings), firstOpen: entry.lastOpenedAt == nil)
            try? await library.markOpened(id)
            entries = await library.entries()
        } catch {
            screen = .library
            post("That course couldn't be opened")
        }
    }

    /// Settings changed: the open course follows at once.
    func settingsChanged() {
        session?.applySettings()
    }

    func showLibrary() {
        session?.close()
        session = nil
        screen = .library
    }

    /// Files, share sheet and "Open in" all arrive here.
    func importFile(at url: URL) async {
        isImporting = true
        defer { isImporting = false }
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer {
                    if scoped {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                return try Data(contentsOf: url)
            }.value
            let fallback = url.deletingPathExtension().lastPathComponent
            try await importData(data, fallbackName: fallback, isSample: false)
        } catch {
            importFailure = ImportFailure(error)
        }
    }

    /// GPX from Apple Health or Strava: same import path as a file.
    func importGPX(_ data: Data, name: String) async {
        isImporting = true
        defer { isImporting = false }
        do {
            try await importData(data, fallbackName: name, isSample: false)
        } catch {
            importFailure = ImportFailure(error)
        }
    }

    func openSample() async {
        guard let url = Bundle.main.url(forResource: "SampleCourse", withExtension: "gpx"),
              let data = try? Data(contentsOf: url)
        else { return }
        try? await importData(data, fallbackName: "Sample course", isSample: true)
    }

    func delete(_ id: String) async {
        if session?.id == id {
            showLibrary()
        }
        await shelf?.forget(id)
        try? await library.delete(id)
        entries = await library.entries()
    }

    // MARK: Offline terrain (E8)

    func downloadTerrain() {
        guard let course = session?.course else { return }
        shelf?.download(course)
    }

    func removeTerrain(_ id: String) async {
        await shelf?.remove(id)
        if let session, session.id == id {
            await shelf?.estimate(session.course)
        }
    }

    private func refreshTerrain() async {
        guard let shelf else { return }
        let ids = entries.map(\.id)
        await shelf.refresh(ids)
        shelf.prefetch(ids) { [library] id in try? await library.course(id: id) }
    }

    /// Terrain arrived for a course whose file had no elevation: analyse it again (D6 pending).
    private func downloaded(_ id: String) async {
        entries = await library.entries()
        guard let session, session.id == id, session.course.elevationStatus == .pending,
              reanalysed.insert(id).inserted
        else { return }
        await open(id)
    }

    private func importData(_ data: Data, fallbackName: String, isSample: Bool) async throws {
        let (outcome, course) = try await library.importFile(data: data, fallbackName: fallbackName, isSample: isSample)
        entries = await library.entries()
        await refreshTerrain()
        if case .duplicate = outcome {
            post("Already in your library")
        } else if course.candidateCount > 1 {
            post("Using \(course.name) (longest of \(course.candidateCount))")
        }
        await open(outcome.entry.id)
    }

    private func show(_ session: CourseSession, firstOpen: Bool) {
        self.session?.close()
        self.session = session
        screen = .course
        session.shelf = shelf
        let course = session.course
        session.start(terrain: terrain, firstOpen: firstOpen, reduceMotion: reduceMotion) { [weak self] keys in
            self?.shelf?.keep(keys, for: course)
            if course.elevationStatus == .pending {
                Task { await self?.downloaded(course.id) }
            }
        }
        Task { await shelf?.estimate(course) }
    }

    private func post(_ message: String) {
        noticeTask?.cancel()
        notice = message
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }
}
