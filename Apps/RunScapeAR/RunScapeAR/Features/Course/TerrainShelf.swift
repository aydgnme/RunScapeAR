import Foundation
import Network
import Observation
import Platform

/// Each saved course's offline terrain (E8): what's on the iPhone, what's downloading, and the
/// storage numbers the library's menu shows. Terrain is kept until the course is deleted or the
/// runner removes it; nothing here talks to a server of ours, only the public elevation tiles.
@Observable
final class TerrainShelf {
    enum State: Equatable {
        case checking
        case notDownloaded(bytes: Int?)
        case downloading(Double)
        case offline
        case failed
    }

    struct StorageItem: Identifiable, Equatable {
        let id: String
        let name: String
        let bytes: Int
    }

    private(set) var states: [String: State] = [:]
    private(set) var network = NetworkConditions.offline
    let terrain: OfflineTerrain
    /// A download finished; a course whose elevation was pending can now be analysed again.
    var onDownloaded: ((String) -> Void)?

    private var downloads: [String: Task<Void, Never>] = [:]
    private var prefetchTask: Task<Void, Never>?
    private var pendingPrefetch: (ids: [String], load: (String) async -> Course?)?
    private let monitor = NWPathMonitor()

    init(terrain: OfflineTerrain) {
        self.terrain = terrain
        monitor.pathUpdateHandler = { [weak self] path in
            let conditions = NetworkConditions(
                isOnline: path.status == .satisfied,
                isExpensive: path.isExpensive,
                isConstrained: path.isConstrained
            )
            Task { @MainActor in self?.networkChanged(conditions) }
        }
        monitor.start(queue: DispatchQueue(label: "RunScape.network", qos: .utility))
    }

    deinit {
        monitor.cancel()
    }

    func state(for id: String) -> State {
        states[id] ?? .checking
    }

    /// Reads which library courses are already on the iPhone.
    func refresh(_ ids: [String]) async {
        for id in ids {
            if await terrain.isAvailableOffline(id) {
                states[id] = .offline
            } else if downloads[id] == nil, case .notDownloaded = state(for: id) {
                continue
            } else if downloads[id] == nil {
                states[id] = .notDownloaded(bytes: nil)
            }
        }
    }

    /// Fills in "Download terrain · N MB" for the open course.
    func estimate(_ course: Course) async {
        guard state(for: course.id) != .offline, downloads[course.id] == nil else { return }
        let bytes = await terrain.estimatedDownloadBytes(for: course)
        guard downloads[course.id] == nil, state(for: course.id) != .offline else { return }
        states[course.id] = .notDownloaded(bytes: bytes)
    }

    /// Runner tapped "Download terrain": no size cap, any network.
    func download(_ course: Course) {
        let id = course.id
        guard downloads[id] == nil else { return }
        states[id] = .downloading(0)
        downloads[id] = Task { [weak self, terrain] in
            let ok: Bool
            do {
                ok = try await terrain.download(course) { fraction in
                    Task { @MainActor in
                        guard let self, case .downloading = self.state(for: id) else { return }
                        self.states[id] = .downloading(fraction)
                    }
                }
            } catch {
                ok = false
            }
            guard let self else { return }
            downloads[id] = nil
            guard !Task.isCancelled else { return }
            states[id] = ok ? .offline : .failed
            if ok {
                onDownloaded?(id)
            }
        }
    }

    /// The 3D view loaded this course's terrain online: keep it (opening a course makes it offline-ready).
    func keep(_ keys: Set<TileKey>, for course: Course) {
        guard state(for: course.id) != .offline else { return }
        Task { [weak self, terrain] in
            let ok = await (try? terrain.keep(keys, for: course)) ?? false
            guard ok, let self, downloads[course.id] == nil else { return }
            states[course.id] = .offline
        }
    }

    /// After launch and whenever Wi-Fi comes back: fetch small courses that aren't offline yet,
    /// one at a time, within the automatic size cap.
    func prefetch(_ ids: [String], load: @escaping (String) async -> Course?) {
        pendingPrefetch = (ids, load)
        runPrefetch()
    }

    func remove(_ id: String) async {
        downloads.removeValue(forKey: id)?.cancel()
        try? await terrain.remove(id)
        states[id] = .notDownloaded(bytes: nil)
    }

    func forget(_ id: String) async {
        downloads.removeValue(forKey: id)?.cancel()
        try? await terrain.remove(id)
        states[id] = nil
    }

    func storage(for entries: [CourseEntry]) async -> (items: [StorageItem], temporary: Int) {
        var items: [StorageItem] = []
        for entry in entries {
            let bytes = await terrain.offlineBytes(for: entry.id)
            if bytes > 0 {
                items.append(StorageItem(id: entry.id, name: entry.name, bytes: bytes))
            }
        }
        return await (items, terrain.temporaryBytes())
    }

    func clearTemporary() async {
        await terrain.clearTemporary()
    }

    // MARK: Private

    private func networkChanged(_ conditions: NetworkConditions) {
        let gainedWiFi = conditions.isOnline && !conditions.isExpensive
            && !(network.isOnline && !network.isExpensive)
        network = conditions
        if gainedWiFi {
            runPrefetch()
        }
    }

    private func runPrefetch() {
        guard prefetchTask == nil, let pending = pendingPrefetch else { return }
        prefetchTask = Task(priority: .utility) { [weak self] in
            for id in pending.ids {
                guard let self, !Task.isCancelled else { return }
                guard state(for: id) != .offline, downloads[id] == nil,
                      let course = await pending.load(id)
                else { continue }
                let bytes = await terrain.estimatedDownloadBytes(for: course)
                guard terrain.policy.allowsAutomaticDownload(of: bytes, on: network) else {
                    if downloads[id] == nil, state(for: id) != .offline {
                        states[id] = .notDownloaded(bytes: bytes)
                    }
                    continue
                }
                download(course)
                await downloads[id]?.value
            }
            self?.prefetchTask = nil
        }
    }
}
