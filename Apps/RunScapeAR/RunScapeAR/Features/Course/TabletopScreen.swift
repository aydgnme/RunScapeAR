import Platform
import SwiftUI
import UIKit

/// Tabletop AR (D7, D13): find a table, tap once, then pinch, twist or drag. Optional: the 3D
/// course screen works without it. Uses the same model the 3D view shows, as a separate copy.
struct TabletopScreen: View {
    let session: CourseSession
    let onClose: () -> Void
    @State private var controller: TabletopController?
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let controller {
                TabletopView(controller: controller)
                    .ignoresSafeArea()
                    .accessibilityLabel("Camera view for placing \(session.course.name) on a table")
            }
            VStack {
                topBar
                Spacer()
                if let controller {
                    hint(for: controller.state)
                }
            }
            .padding(16)
        }
        .statusBarHidden()
        .onAppear {
            // Only one 3D view renders at a time: the course view waits behind the camera.
            session.controller.isPaused = true
            if controller == nil, let scene = session.controller.currentScene {
                controller = TabletopController(scene: scene)
            }
        }
        .onDisappear {
            session.controller.isPaused = false
        }
    }

    private var topBar: some View {
        HStack {
            roundButton("xmark", label: "Close table view", identifier: "close-table", action: onClose)
            Spacer()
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
