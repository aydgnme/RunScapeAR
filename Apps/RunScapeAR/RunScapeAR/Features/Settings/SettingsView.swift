import AuthenticationServices
import DataLayer
import Platform
import SwiftUI

/// Pace method for time estimates, map layers, and connected sources.
struct SettingsView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @State private var isLearning = false
    @State private var learnMessage: String?

    private var settings: AppSettings {
        model.settings
    }

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    Picker("Method", selection: $settings.pace.model) {
                        ForEach(PaceModel.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if settings.pace.model != .learned {
                        Stepper(value: $settings.pace.flatPace, in: PaceSettings.paceRange, step: 5) {
                            LabeledContent("Flat pace", value: CourseFormat.pace(settings.pace.flatPace))
                        }
                    } else {
                        learnedRow
                    }
                } header: {
                    Text("Time estimates")
                } footer: {
                    Text(settings.pace.model.explanation)
                }

                Section {
                    Toggle("Elevation labels", isOn: $settings.showsElevationLabels)
                    Toggle("Satellite imagery on 3D terrain", isOn: $settings.showsSatelliteOnTerrain)
                } header: {
                    Text("3D view")
                } footer: {
                    Text("""
                    Labels show the summit, low point and climb tops, and numbers on the contour lines. \
                    Satellite imagery is Sentinel-2 cloudless 2016 by EOX (10 m per pixel), downloaded \
                    with the terrain and kept offline with the course.
                    """)
                }

                Section("Sources") {
                    if model.sources.healthAvailable {
                        LabeledContent("Apple Health", value: "Runs, walks and hikes")
                    }
                    stravaRow
                }

                Section("Data") {
                    Text("Elevation: Mapzen terrain tiles (Tilezen sources) via AWS Open Data.")
                    Text("Imagery: Sentinel-2 cloudless – s2maps.eu by EOX IT Services GmbH "
                        + "(contains modified Copernicus Sentinel data 2016).")
                    Text("Maps: Apple Maps.")
                }
                .font(.footnote)
                .foregroundStyle(TrailTheme.secondary)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onChange(of: settings.pace) { model.settingsChanged() }
            .onChange(of: settings.showsElevationLabels) { model.settingsChanged() }
            .onChange(of: settings.showsSatelliteOnTerrain) { model.settingsChanged() }
        }
    }

    @ViewBuilder
    private var learnedRow: some View {
        if let pace = settings.pace.learnedPace, let learned = settings.learnedFrom {
            LabeledContent("Your pace", value: "\(CourseFormat.pace(pace)) per effort \(CourseFormat.axisUnit)")
            Text("From \(learned.runs) runs, \(learned.date.formatted(date: .abbreviated, time: .omitted))")
                .font(.footnote)
                .foregroundStyle(TrailTheme.secondary)
        }
        Button(settings.pace.learnedPace == nil ? "Learn from Apple Health" : "Update from Apple Health") {
            Task { await learn() }
        }
        .disabled(isLearning || !model.sources.healthAvailable)
        if let learnMessage {
            Text(learnMessage).font(.footnote).foregroundStyle(TrailTheme.secondary)
        }
    }

    @ViewBuilder
    private var stravaRow: some View {
        switch model.sources.strava {
        case .unavailable:
            LabeledContent("Strava", value: "Not available in this build")
        case .connected:
            LabeledContent("Strava", value: "Connected")
            Button("Disconnect Strava", role: .destructive) {
                Task { await model.sources.disconnectStrava() }
            }
        case .signedOut, .connecting, .failed:
            StravaConnectRow(state: model.sources.strava) {
                Task { await model.sources.connectStrava(using: webAuthentication) }
            }
        }
    }

    private func learn() async {
        isLearning = true
        defer { isLearning = false }
        do {
            guard let learned = try await model.sources.learnedPace() else {
                learnMessage = "Needs at least three runs of 3 km or more in Apple Health. "
                    + "Using your flat pace for now."
                return
            }
            settings.pace.learnedPace = learned.pace
            settings.learnedFrom = AppSettings.LearnedPace(date: .now, runs: learned.runs)
            learnMessage = nil
        } catch {
            learnMessage = "Allow RunScape to read workouts in Settings › Health › Data Access."
        }
    }
}
