import Foundation
import Observation
import Platform

/// One opened course: owns its 3D scene, its terrain load and the selection/scrub state (D15).
/// Lives as long as the course screen; `close()` cancels the terrain load.
@Observable
final class CourseSession: Identifiable {
    enum TerrainStatus: Equatable {
        case loading
        case ready
        /// Route-only mode; the pill says why (never an error screen).
        case unavailable(String)
    }

    struct ProfilePoint: Identifiable {
        let distance: Double
        let elevation: Double
        var id: Double {
            distance
        }
    }

    let course: Course
    let controller = CourseSceneController()
    /// The profile thinned to at most ~400 points for drawing; analysis keeps full resolution.
    let chartPoints: [ProfilePoint]
    private(set) var terrainStatus: TerrainStatus = .loading
    /// Offline terrain for the panel's status row; nil when terrain is off.
    var shelf: TerrainShelf?
    private(set) var selection: CourseSection?
    /// Set by scrubbing and by the fly-along (CourseSession+Fly.swift).
    var scrubDistance: Double?
    // Fly-along state (CourseSession+Fly.swift).
    var isPlaying = false
    var playSpeed: Double = 1
    var playFraction: Double = 0
    @ObservationIgnored var flyPath: FlyPath?
    @ObservationIgnored var playTask: Task<Void, Never>?
    @ObservationIgnored var followReduceMotion = false
    /// Set while the table view is open: the fly-along plays on the AR model instead.
    @ObservationIgnored weak var flightTarget: (any CourseFlying)?
    private var terrainTask: Task<Void, Never>?
    private var fadeTask: Task<Void, Never>?
    let settings: AppSettings
    /// Info card numbers; recomputed only when the pace settings change, never per frame.
    private(set) var insights: CourseInsights?
    private var appliedPace: PaceSettings?
    private var terrainService: TerrainService?
    private var onTerrain: ((Set<TileKey>) -> Void)?
    private var appliedSatellite = false
    /// Bumps each time a terrain stage lands (first load or a satellite switch); the AR view
    /// watches it to pick up the new texture.
    private(set) var terrainRevision = 0
    private(set) var isLoadingTerrain = false
    private var appliedLabels = true

    init(course: Course, settings: AppSettings = AppSettings()) {
        self.course = course
        self.settings = settings
        chartPoints = Self.thin(course.profile)
        refreshInsights()
    }

    /// Settings changed (or the course opened): labels, estimates and the terrain imagery follow.
    func applySettings() {
        refreshInsights()
        if settings.showsElevationLabels {
            controller.contourFormat = { CourseFormat.elevation($0) }
            controller.setCallouts(ElevationCallout.callouts(for: course).map {
                CalloutLabel(distance: $0.distance, text: CourseFormat.callout($0), emphasised: $0.kind == .summit)
            })
        } else {
            controller.contourFormat = nil
            controller.setCallouts([])
        }
        let labelsChanged = settings.showsElevationLabels != appliedLabels
        appliedLabels = settings.showsElevationLabels
        guard controller.hasTerrain else { return }
        if settings.showsSatelliteOnTerrain != appliedSatellite {
            reloadTerrain() // imagery needs its tiles: the terrain stage is rebuilt
        } else if labelsChanged {
            controller.refreshTerrainTexture() // contour numbers live in the texture
        }
    }

    private func refreshInsights() {
        guard appliedPace != settings.pace else { return }
        appliedPace = settings.pace
        insights = CourseInsights(course: course, settings: settings.pace)
    }

    var id: String {
        course.id
    }

    var hardest: CourseSection? {
        course.keyClimbs.first
    }

    /// Climbs, descents and (flat courses) notable sections, for hit-testing taps on the profile.
    var allSections: [CourseSection] {
        course.climbs + course.descents + course.notableSections
    }

    /// Shows the course at once (flat stage), then streams the terrain in (D7, D9).
    /// `onTerrain` receives the tiles the view loaded, so the app can keep them for offline use.
    func start(
        terrain: TerrainService?,
        firstOpen: Bool,
        reduceMotion: Bool,
        preview: Bool = false,
        onTerrain: ((Set<TileKey>) -> Void)? = nil
    ) {
        guard let flat = CourseSceneBuilder().flat(course) else {
            terrainStatus = .unavailable("This course has no position data")
            return
        }
        controller.show(flat, line: course.renderLine)
        if !preview {
            applySettings()
        }
        if preview {
            controller.setTurntable(!reduceMotion)
        } else if firstOpen, !reduceMotion {
            controller.flyIn()
        }
        guard let terrain else {
            terrainStatus = .unavailable("Terrain not downloaded · climbs ready")
            return
        }
        terrainService = terrain
        self.onTerrain = onTerrain
        loadTerrain(terrain, reduceMotion: reduceMotion, flashHardest: firstOpen && !preview, preview: preview)
    }

    private func reloadTerrain() {
        guard let terrainService else { return }
        loadTerrain(terrainService, reduceMotion: true, flashHardest: false, preview: false)
    }

    private func loadTerrain(_ terrain: TerrainService, reduceMotion: Bool, flashHardest: Bool, preview: Bool) {
        terrainTask?.cancel()
        let course = course
        let satellite = settings.showsSatelliteOnTerrain && !preview
        appliedSatellite = satellite
        let onTerrain = onTerrain
        isLoadingTerrain = true
        terrainTask = Task { [weak self] in
            defer { self?.isLoadingTerrain = false }
            do {
                let (field, keys) = try await terrain.field(for: course)
                var imagery: ImageryRaster?
                var imageryKeys: Set<TileKey> = []
                if satellite {
                    // Imagery is optional: without it the topographic shading stays.
                    if let loaded = try? await ImageryLoader(store: terrain.loader.store).load(field.extent) {
                        imagery = loaded.raster
                        imageryKeys = loaded.keys
                    }
                }
                let staged = await Task.detached(priority: .userInitiated) { [imagery] in
                    CourseSceneBuilder().withTerrain(course, field: field, tileKeys: keys, imagery: imagery)
                }.value
                try Task.checkCancellation()
                guard let self else { return }
                controller.applyTerrain(staged, animated: !reduceMotion)
                invalidateFlight() // the route now sits on the terrain
                terrainStatus = .ready
                terrainRevision += 1
                onTerrain?(keys.union(imageryKeys))
                if flashHardest, let hardest {
                    try await Task.sleep(for: .seconds(reduceMotion ? 0 : 0.6))
                    controller.flash(hardest)
                }
            } catch is CancellationError {
                return
            } catch {
                let offline = self?.shelf.map { !$0.network.isOnline } ?? false
                self?.terrainStatus = .unavailable(
                    offline ? "Terrain unavailable offline · climbs ready" : "Terrain couldn't load · climbs ready"
                )
            }
        }
    }

    var usesSatelliteImagery: Bool {
        controller.currentScene?.terrain?.texture.usesImagery ?? false
    }

    func close() {
        stopFlight()
        terrainTask?.cancel()
        fadeTask?.cancel()
        controller.cancelTransitions()
        controller.setTurntable(false)
    }

    // MARK: - Selection and scrub (D15)

    func select(_ section: CourseSection?, reduceMotion: Bool) {
        if section != selection {
            stopFlight() // the play button now means the new selection
        }
        selection = section
        controller.select(section, animated: !reduceMotion)
    }

    /// The info card's "To the summit": the marker jumps there, as if scrubbed.
    func focusSummit(reduceMotion: Bool) {
        guard let summit = insights?.summit.distance else { return }
        scrub(to: summit)
        endScrub()
    }

    func resetCamera(reduceMotion: Bool) {
        stopFlight()
        selection = nil
        controller.resetCamera(animated: !reduceMotion)
    }

    func scrub(to distance: Double) {
        pause() // a finger on the profile takes over from the fly-along
        fadeTask?.cancel()
        let clamped = min(max(distance, 0), course.distance)
        scrubDistance = clamped
        controller.setMarker(atDistance: clamped)
    }

    func cancelScrubFade() {
        fadeTask?.cancel()
    }

    /// Release: the marker holds for 2 s, then fades (D15).
    func endScrub() {
        fadeTask?.cancel()
        fadeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            scrubDistance = nil
            controller.setMarker(atDistance: nil)
        }
    }

    /// The section under a profile tap; nil for a stretch that is neither (does nothing, D15).
    func section(at distance: Double) -> CourseSection? {
        allSections.first { $0.startDistance <= distance && distance <= $0.endDistance }
    }

    /// Climb boundary crossed while scrubbing: drives the selection haptic (DESIGN.md §6).
    func sectionID(at distance: Double?) -> String? {
        distance.flatMap { section(at: $0)?.id }
    }

    /// Readout while scrubbing: "km 12.4 · 2,140 m · 8.0% · GPX".
    func readout(at distance: Double) -> String {
        guard let profile = course.profile else { return CourseFormat.marker(distance) }
        let elevation = profile.elevation(atDistance: distance)
        let window = 50.0
        let before = profile.elevation(atDistance: max(distance - window, 0))
        let after = profile.elevation(atDistance: min(distance + window, course.distance))
        let span = min(distance + window, course.distance) - max(distance - window, 0)
        let gradient = span > 0 ? (after - before) / span * 100 : 0
        let source = profile.source == .gpx ? "GPX" : "terrain data"
        return "\(CourseFormat.marker(distance)) · \(CourseFormat.elevation(elevation)) · "
            + "\(CourseFormat.percent(gradient)) · \(source)"
    }

    private static func thin(_ profile: ElevationProfile?) -> [ProfilePoint] {
        guard let profile, !profile.distances.isEmpty else { return [] }
        let step = max(profile.distances.count / 400, 1)
        var points = stride(from: 0, to: profile.distances.count, by: step).map {
            ProfilePoint(distance: profile.distances[$0], elevation: profile.elevations[$0])
        }
        if let lastDistance = profile.distances.last, points.last?.distance != lastDistance,
           let lastElevation = profile.elevations.last
        {
            points.append(ProfilePoint(distance: lastDistance, elevation: lastElevation))
        }
        return points
    }
}
