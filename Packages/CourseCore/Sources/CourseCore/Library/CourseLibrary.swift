import Foundation

/// One saved course as the library lists it. The GPX file itself is kept unchanged next to the
/// index (the original is never modified); analysis is recomputed on open, so a new
/// `analysisVersion` never leaves stale numbers behind.
public struct CourseEntry: Codable, Sendable, Equatable, Identifiable {
    /// Content hash of the GPX file.
    public let id: String
    public let name: String
    public let importedAt: Date
    public var lastOpenedAt: Date?
    public let distance: Double
    /// Nil while elevation is pending or unavailable: shown as "—", never invented.
    public var gain: Double?
    public var loss: Double?
    public let isSample: Bool

    var fileName: String {
        "\(id).gpx"
    }
}

public enum LibraryImportOutcome: Sendable, Equatable {
    case added(CourseEntry)
    /// The same file is already saved: open it instead ("Already in your library").
    case duplicate(CourseEntry)

    public var entry: CourseEntry {
        switch self {
        case let .added(entry), let .duplicate(entry): entry
        }
    }
}

public enum CourseLibraryError: Error, Equatable {
    case notFound
}

/// The saved courses. An actor: file reads, parsing and analysis never run on the main actor.
public actor CourseLibrary {
    private let directory: URL
    private let importer: CourseImporter
    private let analyzer: CourseAnalyzer
    private var index: [CourseEntry]
    /// A few recently opened courses, so going back and forth doesn't re-analyse.
    private var cache: [String: Course] = [:]
    private var cacheOrder: [String] = []
    private let cacheLimit = 4

    public init(
        directory: URL,
        importer: CourseImporter = CourseImporter(),
        analyzer: CourseAnalyzer = CourseAnalyzer()
    ) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.directory = directory
        self.importer = importer
        self.analyzer = analyzer
        let indexURL = directory.appending(path: "index.json")
        if let data = try? Data(contentsOf: indexURL) {
            index = (try? JSONDecoder().decode([CourseEntry].self, from: data)) ?? []
        } else {
            index = []
        }
    }

    /// Application Support/Courses.
    public static func standardDirectory() throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Courses", directoryHint: .isDirectory)
    }

    /// Most recently opened (or imported) first.
    public func entries() -> [CourseEntry] {
        index.sorted { ($0.lastOpenedAt ?? $0.importedAt) > ($1.lastOpenedAt ?? $1.importedAt) }
    }

    /// The course to reopen at launch (D6). Nil when nothing was opened yet.
    public func lastOpened() -> CourseEntry? {
        index.filter { $0.lastOpenedAt != nil }
            .max { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }
    }

    /// Validates, analyses and saves a GPX file. Throws `CourseImportError` for unreadable files.
    public func importFile(data: Data, fallbackName: String, isSample: Bool = false) async throws
        -> (outcome: LibraryImportOutcome, course: Course)
    {
        let imported = try importer.importCourse(data: data, fallbackName: fallbackName)
        if let existing = index.first(where: { $0.id == imported.contentHash }) {
            return try await (.duplicate(existing), course(id: existing.id))
        }
        let course = await analyzer.analyze(imported)
        let entry = CourseEntry(
            id: course.id, name: course.name, importedAt: Date(), lastOpenedAt: nil,
            distance: course.distance, gain: course.profile?.gain, loss: course.profile?.loss, isSample: isSample
        )
        try data.write(to: directory.appending(path: entry.fileName), options: .atomic)
        index.append(entry)
        try saveIndex()
        remember(course)
        return (.added(entry), course)
    }

    public func course(id: String) async throws -> Course {
        if let cached = cache[id] {
            remember(cached)
            return cached
        }
        guard let entry = index.first(where: { $0.id == id }) else { throw CourseLibraryError.notFound }
        let data = try Data(contentsOf: directory.appending(path: entry.fileName))
        let course = try await analyzer.analyze(importer.importCourse(data: data, fallbackName: entry.name))
        // Elevation that was pending at import (no data in the file, offline) may be known now.
        if entry.gain == nil, let profile = course.profile, let position = index.firstIndex(where: { $0.id == id }) {
            index[position].gain = profile.gain
            index[position].loss = profile.loss
            try? saveIndex()
        }
        remember(course)
        return course
    }

    public func markOpened(_ id: String, at date: Date = Date()) throws {
        guard let position = index.firstIndex(where: { $0.id == id }) else { return }
        index[position].lastOpenedAt = date
        try saveIndex()
    }

    public func delete(_ id: String) throws {
        guard let position = index.firstIndex(where: { $0.id == id }) else { return }
        let entry = index.remove(at: position)
        try? FileManager.default.removeItem(at: directory.appending(path: entry.fileName))
        cache[id] = nil
        cacheOrder.removeAll { $0 == id }
        try saveIndex()
    }

    private func remember(_ course: Course) {
        cache[course.id] = course
        cacheOrder.removeAll { $0 == course.id }
        cacheOrder.append(course.id)
        while cacheOrder.count > cacheLimit {
            cache[cacheOrder.removeFirst()] = nil
        }
    }

    private func saveIndex() throws {
        let data = try JSONEncoder().encode(index)
        try data.write(to: directory.appending(path: "index.json"), options: .atomic)
    }
}
