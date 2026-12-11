import Foundation

/// A Strava route or activity the runner can bring in as a course.
public struct StravaCourseItem: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable {
        case route
        case activity
    }

    public let kind: Kind
    public let stravaID: Int64
    public let name: String
    /// Metres.
    public let distance: Double
    /// Metres.
    public let elevationGain: Double
    /// Strava's sport type for activities ("TrailRun", "Run", "Hike"); nil for routes.
    public let sport: String?

    public var id: String {
        "\(kind.rawValue)-\(stravaID)"
    }

    public init(kind: Kind, stravaID: Int64, name: String, distance: Double, elevationGain: Double, sport: String?) {
        self.kind = kind
        self.stravaID = stravaID
        self.name = name
        self.distance = distance
        self.elevationGain = elevationGain
        self.sport = sport
    }
}

/// What the course source needs from Strava; `StravaClient` is the real one, tests use a fake.
protocol StravaCourseAPI: Sendable {
    func authenticatedAthlete() async throws -> StravaAthleteDTO
    func routes(athleteID: Int64, page: Int, perPage: Int) async throws -> [StravaRouteDTO]
    func activities(page: Int, perPage: Int) async throws -> [StravaActivitySummaryDTO]
    func routeGPX(id: Int64) async throws -> Data
    func activityTrack(id: Int64) async throws -> [StravaStreamDTO]
}

extension StravaClient: StravaCourseAPI {
    func routeGPX(id: Int64) async throws -> Data {
        try await get(.routeGPX(id: id)).data
    }

    /// Only what a course needs: positions and altitude.
    func activityTrack(id: Int64) async throws -> [StravaStreamDTO] {
        let streams = try await get(
            .activityStreams(id: id, keys: ["latlng", "altitude"]),
            as: [String: StravaStreamDTO].self
        )
        return Array(streams.values)
    }
}

/// Lists Strava routes and foot activities and turns any of them into GPX for the course library.
/// The phone talks to Strava directly; only the OAuth code/refresh exchange goes through the
/// token function that holds the client secret.
public final class StravaCourseSource: Sendable {
    /// Sports whose courses make sense on foot; others (rides, swims) are hidden.
    static let footSports: Set<String> = ["Run", "TrailRun", "Hike", "Walk", "VirtualRun"]

    private let api: any StravaCourseAPI

    public convenience init(client: StravaClient) {
        self.init(api: client)
    }

    init(api: any StravaCourseAPI) {
        self.api = api
    }

    /// Saved routes, newest first as Strava returns them (up to 200).
    public func routes() async throws -> [StravaCourseItem] {
        let athlete = try await api.authenticatedAthlete()
        var items: [StravaCourseItem] = []
        for page in 1 ... 4 {
            let batch = try await api.routes(athleteID: athlete.id, page: page, perPage: 50)
            items += batch.map {
                StravaCourseItem(
                    kind: .route,
                    stravaID: $0.id,
                    name: $0.name,
                    distance: $0.distance,
                    elevationGain: $0.elevationGain,
                    sport: nil
                )
            }
            if batch.count < 50 {
                break
            }
        }
        return items
    }

    /// One page of recent activities, on foot only.
    public func activities(page: Int = 1) async throws -> [StravaCourseItem] {
        try await api.activities(page: page, perPage: 50)
            .filter { Self.footSports.contains($0.sportType) && $0.distance > 0 }
            .map {
                StravaCourseItem(
                    kind: .activity,
                    stravaID: $0.id,
                    name: $0.name,
                    distance: $0.distance,
                    elevationGain: $0.totalElevationGain,
                    sport: $0.sportType
                )
            }
    }

    /// GPX for the course library: Strava's own export for routes, built from the streams for activities.
    public func gpx(for item: StravaCourseItem) async throws -> Data {
        switch item.kind {
        case .route:
            return try await api.routeGPX(id: item.stravaID)
        case .activity:
            let streams = try await api.activityTrack(id: item.stravaID)
            guard let gpx = GPXWriter.gpx(name: item.name, points: GPXWriter.points(from: streams)) else {
                throw StravaError.decodingFailed
            }
            return gpx
        }
    }
}

/// Minimal GPX 1.1 writer for a track of positions with optional elevation.
public enum GPXWriter {
    public struct Point: Sendable, Equatable {
        public let latitude: Double
        public let longitude: Double
        public let elevation: Double?

        public init(latitude: Double, longitude: Double, elevation: Double?) {
            self.latitude = latitude
            self.longitude = longitude
            self.elevation = elevation
        }
    }

    /// Strava streams → points; elevation only when the altitude stream lines up with positions.
    static func points(from streams: [StravaStreamDTO]) -> [Point] {
        var positions: [StravaStreamDTO.Coordinate] = []
        var altitudes: [Double] = []
        for stream in streams {
            switch (stream.type, stream.data) {
            case let ("latlng", .coordinates(values)): positions = values
            case let ("altitude", .values(values)): altitudes = values
            default: break
            }
        }
        let hasAltitude = altitudes.count == positions.count
        return positions.enumerated().map { index, position in
            Point(
                latitude: position.latitude,
                longitude: position.longitude,
                elevation: hasAltitude ? altitudes[index] : nil
            )
        }
    }

    /// Nil for fewer than two points.
    public static func gpx(name: String, points: [Point]) -> Data? {
        guard points.count >= 2 else { return nil }
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="RunScape AR" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>\(escape(name))</name><trkseg>

        """
        for point in points {
            xml += "<trkpt lat=\"\(point.latitude)\" lon=\"\(point.longitude)\">"
            if let elevation = point.elevation {
                xml += "<ele>\(elevation)</ele>"
            }
            xml += "</trkpt>\n"
        }
        xml += "</trkseg></trk></gpx>\n"
        return Data(xml.utf8)
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
