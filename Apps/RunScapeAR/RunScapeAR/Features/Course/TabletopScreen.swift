import Platform
import SwiftUI
import UIKit

/// Tabletop AR (D7, D13): find a table, tap once, then pinch, twist or drag. Optional: the 3D
/// course screen works without it. Uses the same model the 3D view shows, as a separate copy.
struct TabletopScreen: View {
    let session: CourseSession
    let onClose: () -> Void
    @State private var controller: TabletopController?
    @State private var showsDetails = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let controller {
                TabletopView(controller: controller)
                    .ignoresSafeArea()
                    .accessibilityLabel("Camera view for placing \(session.course.name) on a table")
                    .accessibilityValue(controller.isPlaced ? cardContent.accessibilityText : "")
            }
            VStack {
                topBar
                Spacer()
                if controller?.isPlaced == true {
                    playControls
                }
                if session.isPlaying, let distance = session.scrubDistance {
                    Text(session.flightReadout(at: distance))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(TrailTheme.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .accessibilityIdentifier("table-flight-readout")
                } else if let note = satelliteNote, controller?.isPlaced == true {
                    Text(note)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(TrailTheme.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .accessibilityIdentifier("table-satellite-note")
                } else if let controller {
                    hint(for: controller.state)
                }
            }
            .padding(16)
        }
        .statusBarHidden()
        // A new terrain stage (satellite switched): the table model takes its texture.
        .onChange(of: session.terrainRevision) {
            guard let scene = session.controller.currentScene else { return }
            controller?.setTerrainTexture(from: scene, contourFormat: session.controller.contourFormat)
        }
        // The card in the room: redrawn only when what it says changes.
        .onChange(of: controller?.isPlaced == true ? cardContent : nil, initial: true) { _, content in
            controller?.setCard(content.flatMap(ARCourseCard.image))
        }
        .onAppear {
            // Only one 3D view renders at a time: the course view waits behind the camera.
            session.controller.isPaused = true
            session.pause()
            if controller == nil, let scene = session.controller.currentScene {
                // Same labels as the 3D view: callouts above the route, numbers on the contours.
                controller = TabletopController(
                    scene: scene,
                    line: session.controller.currentLine,
                    callouts: session.controller.currentCallouts,
                    contourFormat: session.controller.contourFormat
                )
                session.flightTarget = controller
                controller?.onCardTap = { showsDetails.toggle() }
            }
        }
        .onDisappear {
            session.pause()
            session.flightTarget = nil
            session.controller.isPaused = false
        }
    }

    private var topBar: some View {
        HStack {
            roundButton("xmark", label: "Close table view", identifier: "close-table", action: onClose)
            Spacer()
            if session.controller.hasTerrain {
                satelliteToggle
            }
            if controller?.isPlaced == true {
                roundButton(
                    "arrow.up.and.down.and.arrow.left.and.right",
                    label: "Place again",
                    identifier: "place-again"
                ) {
                    controller?.reposition()
                }
            }
        }
    }

    /// The runner walks the route on the table: the whole course, or the climb picked in 3D.
    private var playControls: some View {
        HStack(spacing: 8) {
            Button { session.togglePlay(reduceMotion: false) } label: {
                Label(
                    session.isPlaying ? "Pause" : session.playTitle,
                    systemImage: session.isPlaying ? "pause.fill" : "play.fill"
                )
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(.regularMaterial, in: Capsule())
            }
            .accessibilityIdentifier("table-fly")
            if session.isPlaying {
                Button { session.cycleSpeed() } label: {
                    Text("\(Int(session.playSpeed))×")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .frame(width: 44, height: 44)
                        .background(.regularMaterial, in: Circle())
                }
                .accessibilityLabel("Speed \(Int(session.playSpeed)) times")
                .accessibilityIdentifier("table-fly-speed")
            }
            Spacer()
        }
        .foregroundStyle(TrailTheme.ink)
        .frame(maxWidth: 420)
    }

    /// Satellite or topographic terrain, right here in the room. Same switch as in Settings.
    private var satelliteToggle: some View {
        let on = session.settings.showsSatelliteOnTerrain
        return Button {
            session.settings.showsSatelliteOnTerrain.toggle()
            session.applySettings()
        } label: {
            Label("Satellite", systemImage: on ? "globe.europe.africa.fill" : "globe.europe.africa")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(on ? AnyShapeStyle(TrailTheme.ink) : AnyShapeStyle(.regularMaterial), in: Capsule())
                .foregroundStyle(on ? AnyShapeStyle(TrailTheme.canvas) : AnyShapeStyle(TrailTheme.ink))
        }
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityIdentifier("table-satellite")
    }

    /// Shown instead of the placement hint while imagery loads, or when it couldn't.
    private var satelliteNote: String? {
        if session.isLoadingTerrain {
            return session.settings.showsSatelliteOnTerrain
                ? "Loading satellite imagery…"
                : "Switching to the topographic map…"
        }
        if session.settings.showsSatelliteOnTerrain, session.controller.hasTerrain, !session.usesSatelliteImagery {
            return "Satellite imagery isn't available here or offline"
        }
        return nil
    }

    private var cardContent: ARCourseCard.Content {
        session.arCardContent(expanded: showsDetails, live: session.arCardLive)
    }

    private func hint(for state: TabletopState) -> some View {
        VStack(spacing: 10) {
            Text(Self.message(for: state))
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
            if state == .failed(.cameraDenied), let settings = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { openURL(settings) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
        .foregroundStyle(TrailTheme.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table-hint")
    }

    static func message(for state: TabletopState) -> String {
        switch state {
        case .starting, .limited(.initializing), .limited(.relocalizing):
            "Move your iPhone slowly to find a table"
        case .searching:
            "Point at a table or the floor"
        case .ready:
            "Tap to place the course"
        case let .placed(footprint):
            "\((footprint * 100).rounded().formatted()) cm across · pinch, twist or drag"
        case .limited(.excessiveMotion):
            "Move a little slower"
        case .limited(.insufficientFeatures):
            "Not enough detail here. Try more light or a surface with some texture"
        case .interrupted:
            "Camera paused"
        case .failed(.cameraDenied):
            "Camera access is off for RunScape"
        case .failed(.unsupported):
            "This iPhone can't place courses on a table"
        case .failed(.other):
            "AR stopped. Close and try again"
        }
    }

    private func roundButton(
        _ icon: String,
        label: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
        }
        .foregroundStyle(TrailTheme.ink)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
