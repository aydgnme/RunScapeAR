import Foundation

/// A point as written in the file. Coordinates are not validated here.
public struct GPXPoint: Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double
    public let elevation: Double?
    public let time: Date?

    public init(latitude: Double, longitude: Double, elevation: Double?, time: Date?) {
        self.latitude = latitude
        self.longitude = longitude
        self.elevation = elevation
        self.time = time
    }
}

/// One `<trk>` (all `<trkseg>` joined in order) or one `<rte>`.
public struct GPXPath: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case track
        case route
    }

    public let kind: Kind
    public let name: String?
    public let points: [GPXPoint]
}

public struct GPXDocument: Sendable, Equatable {
    public let name: String?
    public let paths: [GPXPath]

    public var pointCount: Int {
        paths.reduce(0) { $0 + $1.points.count }
    }
}

public struct GPXParser: Sendable {
    public struct MalformedError: Error, Equatable {
        public let line: Int
    }

    public init() {}

    /// Event-based (SAX) parse. External entities are never resolved.
    public func parse(_ data: Data) throws -> GPXDocument {
        let delegate = GPXParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        guard parser.parse() else {
            throw MalformedError(line: parser.lineNumber)
        }
        return delegate.document
    }
}

private final class GPXParserDelegate: NSObject, XMLParserDelegate {
    private struct PendingPoint {
        let latitude: Double
        let longitude: Double
        var elevation: Double?
        var time: Date?
    }

    private struct PendingPath {
        let kind: GPXPath.Kind
        var name: String?
        var points: [GPXPoint] = []
    }

    private(set) var document = GPXDocument(name: nil, paths: [])
    private var documentName: String?
    private var paths: [GPXPath] = []
    private var path: PendingPath?
    private var point: PendingPoint?
    private var stack: [String] = []
    private var text = ""
    private let dateParser = GPXDateParser()

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = Self.localName(elementName)
        stack.append(name)
        text = ""
        switch name {
        case "trk": path = PendingPath(kind: .track)
        case "rte": path = PendingPath(kind: .route)
        case "trkpt", "rtept": point = Self.pendingPoint(attributeDict)
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = Self.localName(elementName)
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = stack.count >= 2 ? stack[stack.count - 2] : nil
        defer {
            stack.removeLast()
            text = ""
        }
        switch name {
        case "ele": point?.elevation = Double(value).flatMap { $0.isFinite ? $0 : nil }
        case "time": point?.time = dateParser.date(from: value)
        case "name": assignName(value, parent: parent)
        case "trkpt", "rtept": finishPoint()
        case "trk", "rte": finishPath()
        default: break
        }
    }

    func parserDidEndDocument(_ parser: XMLParser) {
        document = GPXDocument(name: documentName, paths: paths)
    }

    private func assignName(_ value: String, parent: String?) {
        guard !value.isEmpty else { return }
        switch parent {
        case "trk", "rte": path?.name = value
        case "metadata", "gpx": documentName = documentName ?? value
        default: break // waypoint/point names never rename the course
        }
    }

    private func finishPoint() {
        if let point {
            path?.points.append(GPXPoint(
                latitude: point.latitude, longitude: point.longitude,
                elevation: point.elevation, time: point.time
            ))
        }
        point = nil
    }

    private func finishPath() {
        if let path {
            paths.append(GPXPath(kind: path.kind, name: path.name, points: path.points))
        }
        path = nil
    }

    private static func pendingPoint(_ attributes: [String: String]) -> PendingPoint? {
        guard let latitude = attributes["lat"].flatMap(Double.init),
              let longitude = attributes["lon"].flatMap(Double.init)
        else { return nil }
        return PendingPoint(latitude: latitude, longitude: longitude)
    }

    private static func localName(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init) ?? name
    }
}

/// ISO 8601 with and without fractional seconds. Not shared across threads.
private struct GPXDateParser {
    private let plain = ISO8601DateFormatter()
    private let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    func date(from value: String) -> Date? {
        plain.date(from: value) ?? fractional.date(from: value)
    }
}
