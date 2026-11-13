import Domain

enum ActivitySource: Hashable, Sendable {
    case appleFitness
    case strava

    var title: String {
        switch self {
        case .appleFitness: "Apple Fitness"
        case .strava: "Strava"
        }
    }
}

/// An activity in the library, tagged with the source it must be loaded from.
struct LibraryActivity: Identifiable, Equatable, Sendable {
    let summary: ActivitySummary
    let source: ActivitySource

    var id: String {
        "\(source)-\(summary.id)"
    }
}
