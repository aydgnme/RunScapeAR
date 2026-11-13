import ARKit
import AVFoundation
import Domain
import SwiftUI

struct ARRouteView: View {
    let points: [TrackPoint]
    @Environment(\.openURL) private var openURL
    @State private var cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Environment(\.scenePhase) private var scenePhase
    @State private var instruction = "Aim down at the floor or a tabletop and move slowly side to side."
    @State private var cornerCount = 0
    @State private var areaDescription = ""
    @State private var canPlace = false
    @State private var markRequestID = 0
    @State private var placeRequestID = 0
    @State private var undoRequestID = 0
    @State private var isPlaced = false
    @State private var surfaceReady = false
    @State private var resetRequestID = 0
    @State private var isActive = true
    @State private var mapScene: GeographicRouteScene?
    @State private var mapFailed = false
    @State private var mapAttempt = 0
    @State private var continueWithoutMap = false

    var body: some View {
        Group {
            if !ARWorldTrackingConfiguration.isSupported {
                TrailStateView(
                    icon: "arkit", title: "A little more reality required",
                    message: "AR needs a compatible iPhone or iPad. "
                        + "You can still explore every contour in the 3D preview."
                )
                .background(TrailTheme.canvas)
            } else if cameraStatus == .authorized {
                if mapScene != nil || continueWithoutMap {
                    cameraExperience
                } else {
                    mapPreparation
                }
            } else if cameraStatus == .notDetermined {
                ProgressView("Preparing your camera…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(TrailTheme.canvas)
            } else {
                TrailStateView(
                    icon: "camera", title: "Let your route into the room",
                    message: "Camera access is needed to find a surface and place your route. "
                        + "Enable it in Settings, or go back to explore in 3D.",
                    actionTitle: "Open Settings"
                ) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                .background(TrailTheme.canvas)
            }
        }
        .navigationTitle("In your space")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard ARWorldTrackingConfiguration.isSupported, cameraStatus == .notDetermined else { return }
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            cameraStatus = granted ? .authorized : .denied
        }
        .task(id: mapAttempt) {
            guard ARWorldTrackingConfiguration.isSupported else { return }
            mapFailed = false
            do {
                mapScene = try await GeographicRouteScene.load(points: points)
            } catch {
                if !Task.isCancelled {
                    mapFailed = true
                }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            isActive = newPhase == .active
            if isActive {
                cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
            }
        }
    }

    private var mapPreparation: some View {
        VStack(spacing: 24) {
            if mapFailed {
                TrailStateView(
                    icon: "map", title: "3D terrain couldn't load",
                    message: "Check your connection and try again. You can also place the route without a map.",
                    actionTitle: "Retry map"
                ) { mapAttempt += 1 }
            } else {
                ProgressView("Building your 3D terrain…")
                Text("Real terrain relief, satellite imagery and your route will fit inside the area you measure.")
                    .font(.subheadline)
                    .foregroundStyle(TrailTheme.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Continue with route only") { continueWithoutMap = true }
                .buttonStyle(TrailButtonStyle())
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TrailTheme.canvas)
    }

    private var cameraExperience: some View {
        ARRouteCameraView(
            points: points, mapScene: continueWithoutMap ? nil : mapScene, resetRequestID: resetRequestID,
            isActive: isActive,
            markRequestID: markRequestID, placeRequestID: placeRequestID, undoRequestID: undoRequestID,
            instruction: $instruction, isPlaced: $isPlaced, surfaceReady: $surfaceReady,
            cornerCount: $cornerCount, areaDescription: $areaDescription, canPlace: $canPlace
        )
        .overlay {
            if !isPlaced, cornerCount < 3 {
                Image(systemName: "viewfinder")
                    .font(.system(size: 48, weight: .ultraLight))
                    .foregroundStyle(surfaceReady ? .green : .white)
                    .shadow(color: .black.opacity(0.3), radius: 4)
                    .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea()
        .safeAreaInset(edge: .bottom) { guidancePanel }
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private var guidancePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: isPlaced ? "checkmark.circle" : "rectangle.dashed")
                    .font(.title2)
                    .foregroundStyle(TrailTheme.accent)
                VStack(alignment: .leading, spacing: 5) {
                    Text(panelTitle)
                        .font(.system(.title3, design: .serif, weight: .semibold))
                    Text(instruction)
                        .font(.subheadline)
                        .foregroundStyle(TrailTheme.secondary)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            if mapScene != nil, !continueWithoutMap {
                HStack {
                    Label("Map top: north · Height ×3", systemImage: "map")
                    Spacer()
                    Link("Maps © Apple", destination: URL(string: "https://maps.apple.com")!)
                }
                .font(.caption2)
                .foregroundStyle(TrailTheme.secondary)
                Link(
                    "Elevation: Mapzen · data sources",
                    destination:
                    URL(string: "https://github.com/tilezen/joerd/blob/master/docs/attribution.md")!
                )
                .font(.caption2)
                .foregroundStyle(TrailTheme.secondary)
            }
            if !areaDescription.isEmpty {
                Label(areaDescription, systemImage: "ruler")
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .foregroundStyle(TrailTheme.ink)
            }
            if isPlaced {
                Text("The route stays inside your measured area. Pinch to adjust its size.")
                    .font(.caption)
                    .foregroundStyle(TrailTheme.secondary)
            } else if cornerCount == 3 {
                Button { placeRequestID += 1 } label: {
                    Label("Place route inside area", systemImage: "arkit")
                }
                .buttonStyle(TrailButtonStyle())
                .disabled(!canPlace)
            } else {
                Button { markRequestID += 1 } label: {
                    Label(markTitle, systemImage: "plus.circle")
                }
                .buttonStyle(TrailButtonStyle())
                .disabled(!surfaceReady)
                Text("Mark three points on one flat surface. The fourth corner is completed for you.")
                    .font(.caption)
                    .foregroundStyle(TrailTheme.secondary)
            }
            if cornerCount > 0 || isPlaced {
                HStack {
                    if !isPlaced {
                        Button("Undo point") { undoRequestID += 1 }
                            .frame(minHeight: 44)
                    }
                    Spacer()
                    Button(isPlaced ? "Measure a new area" : "Start again") { resetRequestID += 1 }
                        .frame(minHeight: 44)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(TrailTheme.ink)
            }
        }
        .foregroundStyle(TrailTheme.ink)
        .padding(22)
        .background(TrailTheme.canvas.opacity(0.96), in: RoundedRectangle(cornerRadius: 26))
        .padding(16)
        .frame(maxWidth: 600)
    }

    private var panelTitle: String {
        if isPlaced {
            return "Fitted to your space."
        }
        return cornerCount == 3 ? "Review your selected area" : "Measure a flat surface · \(cornerCount) / 3"
    }

    private var markTitle: String {
        switch cornerCount {
        case 0: "Mark first corner"
        case 1: "Mark next corner"
        default: "Set opposite edge"
        }
    }
}

#Preview {
    NavigationStack { ARRouteView(points: PreviewData.trackPoints) }
}
