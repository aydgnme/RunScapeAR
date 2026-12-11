import Platform
import SwiftUI

/// Full-screen 3D with a pull-up panel (D5). Landscape uses a leading side sheet instead.
struct CourseScreen: View {
    let session: CourseSession
    let notice: String?
    var onDownloadTerrain: () -> Void = {}
    let onBack: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .body) private var collapsedHeight: CGFloat = 172
    @State private var detent: PresentationDetent = .height(172)
    @State private var showsPanel = true
    @State private var showsTable = false
    @State private var showsMap = false

    private var mediumDetent: PresentationDetent {
        .fraction(0.5)
    }

    private var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                CourseSceneView(controller: session.controller)
                    .ignoresSafeArea()
                    .accessibilityIdentifier("course-terrain")
                    // Touching the terrain takes the camera back from the fly-along.
                    .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in session.pause() })
                if showsMap {
                    CourseMapView(session: session)
                        .ignoresSafeArea()
                        .transition(.opacity)
                }
                if isLandscape {
                    sidePanel(width: proxy.size.width * 0.4)
                }
                VStack(spacing: 10) {
                    topBar
                    if !showsMap {
                        statusPill
                    }
                    if session.isPlaying, let distance = session.scrubDistance {
                        Text(session.flightReadout(at: distance))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .contentTransition(.numericText())
                            .pillStyle()
                            .accessibilityIdentifier("flight-readout")
                    }
                    if let notice {
                        Text(notice)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.regularMaterial, in: Capsule())
                            .accessibilityIdentifier("notice")
                    }
                }
                .padding(.leading, isLandscape ? proxy.size.width * 0.4 : 0)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: notice)
                tableButton
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 16)
                    .padding(.bottom, panelHeight(total: proxy.size.height) + 12)
                playControls
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.leading, isLandscape ? proxy.size.width * 0.4 + 16 : 16)
                    .padding(.bottom, panelHeight(total: proxy.size.height) + 12)
            }
            .onChange(of: detent) { updateVisibleArea(height: proxy.size.height) }
            .onChange(of: isLandscape) { updateVisibleArea(height: proxy.size.height) }
            .onAppear {
                detent = .height(collapsedHeight)
                updateVisibleArea(height: proxy.size.height)
            }
        }
        .sheet(isPresented: Binding(get: { showsPanel && !isLandscape }, set: { _ in })) {
            CoursePanel(session: session, onSelect: select, onDownloadTerrain: onDownloadTerrain)
                .modifier(tableCover)
                .presentationDetents([.height(collapsedHeight), mediumDetent, .large], selection: $detent)
                .presentationBackgroundInteraction(.enabled(upThrough: mediumDetent))
                .presentationContentInteraction(.scrolls)
                .presentationBackground(TrailTheme.surface)
                .presentationCornerRadius(24)
                .interactiveDismissDisabled()
        }
        .onDisappear { showsPanel = false }
    }

    private var topBar: some View {
        HStack {
            mapButton("chevron.left", label: "Courses", identifier: "back-to-library") {
                showsPanel = false
                onBack()
            }
            Spacer()
            mapButton(
                showsMap ? "cube" : "globe.europe.africa",
                label: showsMap ? "3D terrain" : "Satellite map",
                identifier: "toggle-map"
            ) {
                session.pause()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { showsMap.toggle() }
                session.controller.isPaused = showsMap // one renderer at a time
            }
            if !showsMap {
                mapButton("arrow.counterclockwise", label: "Reset camera", identifier: "reset-camera") {
                    session.resetCamera(reduceMotion: reduceMotion)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var statusPill: some View {
        switch session.terrainStatus {
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading terrain…")
            }
            .pillStyle()
            .accessibilityIdentifier("terrain-pill")
        case let .unavailable(message):
            Label(message, systemImage: "wifi.slash")
                .pillStyle()
                .accessibilityIdentifier("terrain-pill")
        case .ready:
            EmptyView()
        }
    }

    /// "View on table" (D13): labelled, above the panel's edge; hidden when the panel is expanded,
    /// on iPhones without AR, and until the course has a model to place.
    @ViewBuilder
    private var tableButton: some View {
        if TabletopController.isSupported, !showsMap, detent != .large || isLandscape,
           session.controller.currentScene != nil
        {
            Button {
                session.pause()
                showsTable = true
            } label: {
                Label("View on table", systemImage: "arkit")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(.regularMaterial, in: Capsule())
            }
            .foregroundStyle(TrailTheme.ink)
            .accessibilityHint("Places the course on a table with the camera")
            .accessibilityIdentifier("view-on-table")
        }
    }

    /// "Fly the course" / "Fly Climb 3", pause, and speed while flying. Hidden on the map and
    /// when the panel is expanded, like the table button.
    @ViewBuilder
    private var playControls: some View {
        if !showsMap, detent != .large || isLandscape, session.controller.currentScene != nil {
            HStack(spacing: 8) {
                Button { session.togglePlay(reduceMotion: reduceMotion) } label: {
                    Label(
                        session.isPlaying ? "Pause" : session.playTitle,
                        systemImage: session.isPlaying ? "pause.fill" : "play.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(.regularMaterial, in: Capsule())
                }
                .accessibilityIdentifier("fly")
                if session.isPlaying {
                    Button { session.cycleSpeed() } label: {
                        Text("\(Int(session.playSpeed))×")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .frame(width: 44, height: 44)
                            .background(.regularMaterial, in: Circle())
                    }
                    .accessibilityLabel("Speed \(Int(session.playSpeed)) times")
                    .accessibilityIdentifier("fly-speed")
                }
            }
            .foregroundStyle(TrailTheme.ink)
        }
    }

    /// Presented from the panel itself: a sheet can't be covered by its presenter's cover.
    private var tableCover: TableCover {
        TableCover(isPresented: $showsTable, session: session)
    }

    private func panelHeight(total: CGFloat) -> CGFloat {
        if isLandscape {
            0
        } else if detent == mediumDetent {
            total * 0.5
        } else {
            collapsedHeight
        }
    }

    private func sidePanel(width: CGFloat) -> some View {
        CoursePanel(session: session, onSelect: select, onDownloadTerrain: onDownloadTerrain)
            .modifier(tableCover)
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(TrailTheme.surface)
            .ignoresSafeArea(edges: .bottom)
    }

    private func mapButton(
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

    private func select(_ section: CourseSection?) {
        session.select(section, reduceMotion: reduceMotion)
    }

    /// The camera frames selections in the area the panel leaves uncovered (D15).
    private func updateVisibleArea(height: CGFloat) {
        guard height > 0 else { return }
        let covered: CGFloat = if isLandscape {
            0
        } else if detent == .large {
            height * 0.9
        } else if detent == mediumDetent {
            height * 0.5
        } else {
            collapsedHeight
        }
        session.controller.setVisibleFraction(1 - covered / height, animated: !reduceMotion)
    }
}

private struct TableCover: ViewModifier {
    @Binding var isPresented: Bool
    let session: CourseSession

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented) {
            TabletopScreen(session: session) { isPresented = false }
        }
    }
}

private extension View {
    func pillStyle() -> some View {
        font(.footnote.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: Capsule())
            .foregroundStyle(TrailTheme.ink)
    }
}
