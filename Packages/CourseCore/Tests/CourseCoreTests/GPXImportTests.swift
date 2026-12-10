@testable import CourseCore
import Foundation
import Testing

struct GPXParserTests {
    @Test func joinsTrackSegmentsInOrderAndReadsElevationAndTime() throws {
        let xml = """
        <gpx><trk><name>Loop</name>
          <trkseg><trkpt lat="46" lon="10"><ele>1000</ele><time>2026-05-01T07:00:00Z</time></trkpt></trkseg>
          <trkseg><trkpt lat="46.001" lon="10"><ele>1010.5</ele><time>2026-05-01T07:00:10.250Z</time></trkpt>
          <trkpt lat="46.002" lon="10"/></trkseg>
        </trk></gpx>
        """
        let document = try GPXParser().parse(Data(xml.utf8))
        let path = try #require(document.paths.first)
        #expect(path.kind == .track)
        #expect(path.name == "Loop")
        #expect(path.points.map(\.latitude) == [46, 46.001, 46.002])
        #expect(path.points.map(\.elevation) == [1000, 1010.5, nil])
        #expect(path.points[0].time != nil)
        #expect(path.points[1].time != nil)
        #expect(path.points[2].time == nil)
    }

    @Test func waypointAndPointNamesNeverRenameTheCourse() throws {
        let xml = """
        <gpx><metadata><name>Race 50K</name></metadata>
          <wpt lat="46" lon="10"><name>Aid station</name></wpt>
          <trk><trkseg><trkpt lat="46" lon="10"><name>start</name></trkpt><trkpt lat="46.01" lon="10"/></trkseg></trk>
        </gpx>
        """
        let document = try GPXParser().parse(Data(xml.utf8))
        #expect(document.name == "Race 50K")
        #expect(document.paths.first?.name == nil)
    }

    @Test func acceptsNamespacedElementsAndRoutes() throws {
        let xml = """
        <g:gpx xmlns:g="http://www.topografix.com/GPX/1/1"><g:rte><g:name>R</g:name>
          <g:rtept lat="1" lon="2"><g:ele>5</g:ele></g:rtept><g:rtept lat="1.1" lon="2"/></g:rte></g:gpx>
        """
        let path = try #require(GPXParser().parse(Data(xml.utf8)).paths.first)
        #expect(path.kind == .route)
        #expect(path.name == "R")
        #expect(path.points.count == 2)
        #expect(path.points.first?.elevation == 5)
    }

    @Test func skipsPointsWithMissingOrUnparseableCoordinates() throws {
        let points = #"<trkpt lat="x" lon="1"/><trkpt lon="1"/><trkpt lat="1" lon="1"/>"#
        let xml = "<gpx><trk><trkseg>\(points)</trkseg></trk></gpx>"
        let path = try #require(GPXParser().parse(Data(xml.utf8)).paths.first)
        #expect(path.points.count == 1)
    }

    @Test func malformedXMLThrowsWithLine() {
        #expect(throws: GPXParser.MalformedError.self) {
            try GPXParser().parse(Data("<gpx><trk>\n<trkseg>".utf8))
        }
    }
}

struct CourseImporterTests {
    @Test func picksLongestTrackOverLongerRoute() throws {
        let xml = """
        <gpx>
          <rte><name>Planned</name><rtept lat="46" lon="10"/><rtept lat="46.5" lon="10"/></rte>
          <trk><name>Short</name><trkseg><trkpt lat="46" lon="10"/><trkpt lat="46.01" lon="10"/></trkseg></trk>
          <trk><name>Long</name><trkseg><trkpt lat="46" lon="10"/><trkpt lat="46.05" lon="10"/></trkseg></trk>
        </gpx>
        """
        let course = try CourseImporter().importCourse(data: Data(xml.utf8), fallbackName: "file")
        #expect(course.name == "Long")
        #expect(course.selectedKind == .track)
        #expect(course.candidateCount == 3)
    }

    @Test func fallsBackToLongestRouteWhenNoUsableTrack() throws {
        let xml = """
        <gpx>
          <trk><trkseg><trkpt lat="46" lon="10"/></trkseg></trk>
          <rte><name>A</name><rtept lat="46" lon="10"/><rtept lat="46.01" lon="10"/></rte>
          <rte><name>B</name><rtept lat="46" lon="10"/><rtept lat="46.02" lon="10"/></rte>
        </gpx>
        """
        let course = try CourseImporter().importCourse(data: Data(xml.utf8), fallbackName: "file")
        #expect(course.name == "B")
        #expect(course.selectedKind == .route)
    }

    @Test func distanceIsCumulativeGreatCircle() throws {
        let course = try Fixture.imported(elevations: [1, 2, 3, 4, 5, 6], spacing: 100)
        #expect(abs(course.distance - 500) < 0.01)
        #expect(course.samples.map(\.distance).elementsEqual(course.samples.map(\.distance).sorted()))
    }

    @Test func dropsOutOfRangeCoordinatesAndKeepsOriginalElevations() throws {
        let xml = """
        <gpx><trk><trkseg><trkpt lat="91" lon="10"/><trkpt lat="46" lon="10"><ele>812.4</ele></trkpt>
        <trkpt lat="46.01" lon="200"/><trkpt lat="46.01" lon="10"><ele>NaN</ele></trkpt></trkseg></trk></gpx>
        """
        let course = try CourseImporter().importCourse(data: Data(xml.utf8), fallbackName: "file")
        #expect(course.samples.count == 2)
        #expect(course.samples.map(\.elevation) == [812.4, nil])
    }

    @Test func nameFallsBackToDocumentThenFileName() throws {
        let unnamed = Fixture.gpx(elevations: [1, 2], name: nil)
        #expect(try CourseImporter().importCourse(data: unnamed, fallbackName: " Lavaredo.gpx ").name == "Lavaredo.gpx")
    }

    @Test func rejectsFilesOverTheSizeCap() {
        var thresholds = AnalysisThresholds()
        thresholds.maximumFileBytes = 10
        #expect(throws: CourseImportError.fileTooLarge(bytes: Fixture.gpx(elevations: [1, 2]).count)) {
            try CourseImporter(thresholds: thresholds).importCourse(
                data: Fixture.gpx(elevations: [1, 2]),
                fallbackName: ""
            )
        }
    }

    @Test func rejectsFilesOverThePointCap() {
        var thresholds = AnalysisThresholds()
        thresholds.maximumPoints = 3
        #expect(throws: CourseImportError.tooManyPoints(count: 4)) {
            try CourseImporter(thresholds: thresholds).importCourse(
                data: Fixture.gpx(elevations: [1, 2, 3, 4]), fallbackName: ""
            )
        }
    }

    @Test func distinguishesMalformedEmptyAndDegenerateFiles() {
        #expect(throws: CourseImportError.malformed(line: 1)) {
            try CourseImporter().importCourse(data: Data("<gpx><trk>".utf8), fallbackName: "")
        }
        #expect(throws: CourseImportError.noRoute) {
            try CourseImporter().importCourse(data: Data(#"<gpx><wpt lat="1" lon="1"/></gpx>"#.utf8), fallbackName: "")
        }
        let samePlace = #"<gpx><trk><trkseg><trkpt lat="1" lon="1"/><trkpt lat="1" lon="1"/></trkseg></trk></gpx>"#
        #expect(throws: CourseImportError.tooFewPoints) {
            try CourseImporter().importCourse(data: Data(samePlace.utf8), fallbackName: "")
        }
    }

    @Test func identicalFilesShareAHashAndDifferentFilesDoNot() throws {
        let first = try Fixture.imported(elevations: [1, 2, 3])
        let again = try Fixture.imported(elevations: [1, 2, 3])
        let other = try Fixture.imported(elevations: [1, 2, 4])
        #expect(first.contentHash == again.contentHash)
        #expect(first.contentHash != other.contentHash)
        #expect(first.contentHash.count == 64)
    }

    @Test func crossesTheDateLineWithoutAWorldLongDistance() throws {
        let points = #"<trkpt lat="0" lon="179.999"/><trkpt lat="0" lon="-179.999"/>"#
        let xml = "<gpx><trk><trkseg>\(points)</trkseg></trk></gpx>"
        let course = try CourseImporter().importCourse(data: Data(xml.utf8), fallbackName: "")
        #expect(course.distance < 300)
    }
}
