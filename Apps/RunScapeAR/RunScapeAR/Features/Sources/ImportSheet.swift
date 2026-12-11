import AuthenticationServices
import DataLayer
import Platform
import SwiftUI

/// "Add a course": Apple Health workouts, Strava routes and activities, and how to get a GPX
/// out of Garmin, Suunto, Coros and others. Files stay on the + button.
struct ImportSheet: View {
    enum Source: Hashable {
        case health, stravaRoutes, stravaActivities
    }

    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @State private var source: Source = .health
    @State private var health: [HealthCourseItem] = []
    @State private var strava: [StravaCourseItem] = []
    @State private var isLoading = false
    @State private var message: String?

    private var sources: CourseSources {
        model.sources
    }

    var body: some View {
        NavigationStack {
            List {
                if availableSources.count > 1 {
                    Picker("Source", selection: $source) {
                        ForEach(availableSources, id: \.self) { Text(title($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }
                content
                Section("Garmin, Suunto, Coros…") {
                    Text("""
                    Turn on Apple Health sync in their app and your workouts appear above. For a \
                    planned course, export it as GPX and share it to RunScape.
                    """)
                    .font(.footnote)
                    .foregroundStyle(TrailTheme.secondary)
                }
            }
            .navigationTitle("Add a course")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .task(id: source) { await load() }
            .task(id: sources.strava) {
                if source != .health {
                    await load()
                }
            }
        }
    }

    private var availableSources: [Source] {
        var list: [Source] = sources.healthAvailable ? [.health] : []
        if sources.strava != .unavailable {
            list += [.stravaRoutes, .stravaActivities]
        }
        return list
    }

    private func title(_ source: Source) -> String {
        switch source {
        case .health: "Apple Health"
        case .stravaRoutes: "Strava routes"
        case .stravaActivities: "Strava runs"
        }
    }

    @ViewBuilder
    private var content: some View {
        if source != .health, sources.strava != .connected {
            StravaConnectRow(state: sources.strava) {
                Task { await sources.connectStrava(using: webAuthentication) }
            }
        } else if isLoading {
            HStack { Spacer()
                ProgressView()
                Spacer()
            }
        } else if let message {
            Text(message).foregroundStyle(TrailTheme.secondary)
        } else if source == .health {
            ForEach(health) { item in
                Button { Task { await importHealth(item) } } label: {
                    ItemRow(
                        title: healthName(item),
                        distance: item.distance,
                        gain: item.elevationGain,
                        detail: item.date.formatted(date: .abbreviated, time: .omitted)
                    )
                }
            }
        } else {
            ForEach(strava) { item in
                Button { Task { await importStrava(item) } } label: {
                    ItemRow(title: item.name, distance: item.distance, gain: item.elevationGain, detail: item.sport)
                }
            }
            StravaAttribution()
        }
    }

    private func load() async {
        message = nil
        isLoading = true
        defer { isLoading = false }
        do {
            switch source {
            case .health:
                health = try await sources.healthWorkouts()
                if health.isEmpty {
                    message = "No runs, walks or hikes with a route yet. Check Settings › Health › Data Access."
                }
            case .stravaRoutes, .stravaActivities:
                guard sources.strava == .connected else { return }
                strava = try await source == .stravaRoutes ? sources.stravaRoutes() : sources.stravaActivities()
                if strava.isEmpty {
                    message = source == .stravaRoutes ? "No saved routes on Strava." : "No recent runs, walks or hikes."
                }
            }
        } catch {
            message = source == .health
                ? "Apple Health isn't available. Allow access in Settings › Health › Data Access."
                : "Couldn't reach Strava. Try again."
        }
    }

    private func healthName(_ item: HealthCourseItem) -> String {
        let sport = switch item.sport {
        case "Hike": "Hike"
        case "Walk": "Walk"
        default: "Run"
        }
        return "\(sport), \(item.date.formatted(.dateTime.day().month(.wide)))"
    }

    private func importHealth(_ item: HealthCourseItem) async {
        do {
            guard let gpx = try await sources.gpx(for: item, name: healthName(item)) else {
                message = "This workout has no GPS route."
                return
            }
            dismiss()
            await model.importGPX(gpx, name: healthName(item))
        } catch {
            message = "Couldn't read this workout's route."
        }
    }

    private func importStrava(_ item: StravaCourseItem) async {
        do {
            let gpx = try await sources.gpx(for: item)
            dismiss()
            await model.importGPX(gpx, name: item.name)
        } catch {
            message = "Couldn't download this from Strava."
        }
    }
}

private struct ItemRow: View {
    let title: String
    let distance: Double?
    let gain: Double?
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.body.weight(.semibold)).foregroundStyle(TrailTheme.ink)
            Text([distance.map(CourseFormat.distance), gain.map(CourseFormat.gain), detail]
                .compactMap(\.self).joined(separator: " · "))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(TrailTheme.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct StravaConnectRow: View {
    let state: CourseSources.StravaState
    let connect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bring in your Strava routes and runs. RunScape only reads them.")
                .font(.subheadline)
            Button(action: connect) {
                HStack {
                    if state == .connecting {
                        ProgressView().tint(.white)
                    }
                    Text("Connect with Strava").fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(.white)
                .background(Color(red: 0.99, green: 0.32, blue: 0), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(state == .connecting)
            .accessibilityIdentifier("connect-strava")
            if case let .failed(reason) = state {
                Text(reason).font(.footnote).foregroundStyle(TrailTheme.accent)
            }
        }
        .padding(.vertical, 6)
    }
}

/// Strava's brand guidelines ask for "Powered by Strava" wherever its data appears.
struct StravaAttribution: View {
    var body: some View {
        Text("Powered by Strava")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(red: 0.99, green: 0.32, blue: 0))
            .frame(maxWidth: .infinity, alignment: .center)
            .listRowBackground(Color.clear)
    }
}
