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
            }
            VStack {
                topBar
                Spacer()
                if controller?.isPlaced == true {
                    playControls
                    infoCard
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
                } else if let controller {
                    hint(for: controller.state)
                }
            }
            .padding(16)
        }
        .statusBarHidden()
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

    /// The course at a glance next to the model; tap for the details (DESIGN.md: data when needed).
    private var infoCard: some View {
        let course = session.course
        let insights = session.insights
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { showsDetails.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(course.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: showsDetails ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(TrailTheme.secondary)
                }
                Text([
                    CourseFormat.distance(course.distance),
                    CourseFormat.gain(course.profile?.gain),
                    CourseFormat.loss(course.profile?.loss)
                ].joined(separator: " · "))
                    .font(.footnote.monospacedDigit())
                if let insights {
                    Text("▲ \(CourseFormat.elevation(insights.summit.elevation)) · summit ~"
                        + "\(CourseFormat.duration(insights.timeToSummit)) · finish ~"
                        + CourseFormat.duration(insights.totalTime))
                        .font(.footnote.monospacedDigit())
                    if showsDetails {
                        details(insights).font(.footnote.monospacedDigit())
                    }
                }
            }
            .foregroundStyle(TrailTheme.ink)
            .frame(maxWidth: 420, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityHint(showsDetails ? "Shows less" : "Shows more")
        .accessibilityIdentifier("table-info")
    }

    @ViewBuilder
    private func details(_ insights: CourseInsights) -> some View {
        Divider()
        if let hardest = session.hardest {
            Text("Hardest: \(hardest.title) · \(hardest.summary)")
        }
        Text("Lowest point \(CourseFormat.elevation(insights.lowPoint.elevation)) · "
            + "\(CourseFormat.distance(insights.downhillDistance)) downhill")
        if let climb = insights.steepestClimb, let descent = insights.steepestDescent {
            Text("Steepest: climb \(CourseFormat.percent(climb)) · descent \(CourseFormat.percent(descent))")
        }
        Text("Estimate: \(session.settings.pace.model.title), moving time")
            .foregroundStyle(TrailTheme.secondary)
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
