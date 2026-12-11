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
    private var noticeTask: Task<Void, Never>?

    init(library: CourseLibrary, terrain: TerrainService?) {
        self.library = library
        self.terrain = terrain
    }

    /// Production wiring. `--ui-testing` uses a fresh library so tests start empty.
    static func live(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppModel {
        let testing = arguments.contains("--ui-testing")
        let directory = testing
            ? FileManager.default.temporaryDirectory.appending(path: "ui-tests-\(UUID().uuidString)")
            : (try? CourseLibrary.standardDirectory())
            ?? FileManager.default.temporaryDirectory.appending(path: "Courses")
        // A library that can't create its folder is unrecoverable; tests cover the happy path.
        let library = try! CourseLibrary(directory: directory) // swiftlint:disable:this force_try
        let terrain = (try? TileStore(directories: .standard())).map {
            TerrainService(loader: TerrainLoader(store: $0))
        }
        return AppModel(library: library, terrain: arguments.contains("--offline") ? nil : terrain)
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
    }

    func open(_ id: String) async {
        guard let entry = entries.first(where: { $0.id == id }) else {
            screen = .library
            return
        }
        do {
            let course = try await library.course(id: id)
            show(CourseSession(course: course), firstOpen: entry.lastOpenedAt == nil)
            try? await library.markOpened(id)
            entries = await library.entries()
        } catch {
            screen = .library
            post("That course couldn't be opened")
        }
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
        try? await library.delete(id)
        entries = await library.entries()
    }

    private func importData(_ data: Data, fallbackName: String, isSample: Bool) async throws {
        let (outcome, course) = try await library.importFile(data: data, fallbackName: fallbackName, isSample: isSample)
        entries = await library.entries()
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
        session.start(terrain: terrain, firstOpen: firstOpen, reduceMotion: reduceMotion)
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
