@testable import CourseCore
import Foundation
import Testing

struct CourseLibraryTests {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)

    private var hillyGPX: Data {
        Fixture.gpx(elevations: Fixture.flat(1000, count: 10) + Fixture.ramp(from: 1000, gradient: 10, count: 40))
    }

    @Test func importSavesTheFileAndSurvivesARelaunch() async throws {
        let library = try CourseLibrary(directory: directory)
        let (outcome, course) = try await library.importFile(data: hillyGPX, fallbackName: "Race")
        guard case let .added(entry) = outcome else {
            Issue.record("expected a new entry")
            return
        }
        #expect(entry.id == course.id)
        #expect(entry.gain == course.profile?.gain)
        #expect(FileManager.default.fileExists(atPath: directory.appending(path: "\(entry.id).gpx").path))

        let reopened = try CourseLibrary(directory: directory)
        #expect(await reopened.entries() == [entry])
        let restored = try await reopened.course(id: entry.id)
        #expect(restored == course)
    }

    @Test func theSameFileTwiceIsADuplicate() async throws {
        let library = try CourseLibrary(directory: directory)
        let first = try await library.importFile(data: hillyGPX, fallbackName: "Race").outcome
        let second = try await library.importFile(data: hillyGPX, fallbackName: "Race").outcome
        #expect(second == .duplicate(first.entry))
        #expect(await library.entries().count == 1)
    }

    @Test func unreadableFilesAreRejectedAndNotSaved() async throws {
        let library = try CourseLibrary(directory: directory)
        await #expect(throws: CourseImportError.noRoute) {
            _ = try await library.importFile(data: Data("<gpx></gpx>".utf8), fallbackName: "Bad")
        }
        #expect(await library.entries().isEmpty)
    }

    @Test func lastOpenedAndOrderFollowOpening() async throws {
        let library = try CourseLibrary(directory: directory)
        let first = try await library.importFile(data: hillyGPX, fallbackName: "A").outcome.entry
        let flat = Fixture.gpx(elevations: Fixture.flat(500, count: 30), name: "Flat")
        let second = try await library.importFile(data: flat, fallbackName: "B").outcome.entry
        #expect(await library.lastOpened() == nil)
        try await library.markOpened(first.id, at: Date(timeIntervalSinceNow: 60))
        #expect(await library.lastOpened()?.id == first.id)
        #expect(await library.entries().map(\.id) == [first.id, second.id])
    }

    @Test func deleteRemovesTheEntryAndItsFile() async throws {
        let library = try CourseLibrary(directory: directory)
        let entry = try await library.importFile(data: hillyGPX, fallbackName: "A").outcome.entry
        try await library.delete(entry.id)
        #expect(await library.entries().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "\(entry.id).gpx").path))
        await #expect(throws: CourseLibraryError.notFound) {
            _ = try await library.course(id: entry.id)
        }
    }

    @Test func missingElevationIsSavedAsUnknownNotZero() async throws {
        let library = try CourseLibrary(directory: directory)
        let noElevation = Fixture.gpx(elevations: Array(repeating: nil, count: 30))
        let entry = try await library.importFile(data: noElevation, fallbackName: "Bare").outcome.entry
        #expect(entry.gain == nil)
        #expect(entry.loss == nil)
    }
}
