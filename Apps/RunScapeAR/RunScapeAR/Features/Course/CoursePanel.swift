import Platform
import SwiftUI

/// Pull-up panel content (D5, D11, D17). The sheet's height decides how much shows:
/// collapsed = name, stats, Hardest; medium adds the profile; expanded adds the section lists.
struct CoursePanel: View {
    enum Tab: Hashable {
        case key, all, descents, notable
    }

    let session: CourseSession
    let onSelect: (CourseSection?) -> Void
    var onDownloadTerrain: () -> Void = {}
    @State private var tab: Tab = .key
    @State private var showsMethod = false

    private var course: Course {
        session.course
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let selection = session.selection {
                    SelectionCard(section: selection, isHardest: selection == session.hardest) { onSelect(nil) }
                }
                if course.profile != nil {
                    profile
                } else {
                    Text(CourseFormat.source(course.elevationStatus))
                        .font(.footnote)
                        .foregroundStyle(TrailTheme.secondary)
                }
                if let insights = session.insights {
                    CourseInfoCard(insights: insights, model: session.settings.pace.model) {
                        session.focusSummit(reduceMotion: false)
                    }
                }
                if let shelf = session.shelf {
                    TerrainStatusRow(
                        state: shelf.state(for: course.id),
                        isOnline: shelf.network.isOnline,
                        onDownload: onDownloadTerrain
                    )
                }
                sections
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 32)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(TrailTheme.ink)
        .sheet(isPresented: $showsMethod) { ClimbMethodSheet() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(course.name)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            StatsRow(distance: course.distance, gain: course.profile?.gain, loss: course.profile?.loss)
            if let hardest = session.hardest {
                Button { onSelect(hardest) } label: {
                    HStack(spacing: 6) {
                        Text("Hardest:").foregroundStyle(TrailTheme.secondary)
                        Text("\(hardest.title) · \(hardest.summary)").fontWeight(.semibold)
                        Spacer(minLength: 0)
                        Image(systemName: "scope").foregroundStyle(TrailTheme.secondary)
                    }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hardest: \(hardest.spokenDescription(isHardest: true))")
                .accessibilityHint("Shows it on the terrain")
                .accessibilityIdentifier("hardest-climb")
            } else if course.profile != nil {
                Text("No climbs over \(CourseFormat.elevation(AnalysisThresholds.standard.climbMinimumGain))")
                    .font(.subheadline)
                    .foregroundStyle(TrailTheme.secondary)
            }
        }
    }

    private var profile: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(session.scrubDistance.map(session.readout(at:)) ?? CourseFormat.source(course.elevationStatus))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(TrailTheme.secondary)
                    .contentTransition(.numericText())
                Spacer()
                Button { showsMethod = true } label: {
                    Image(systemName: "info.circle").frame(width: 44, height: 44)
                }
                .accessibilityLabel("How climbs are found")
            }
            ElevationProfileChart(session: session) { onSelect($0) }
                .frame(height: 150)
        }
    }

    @ViewBuilder
    private var sections: some View {
        let tabs = availableTabs
        if !tabs.isEmpty {
            Picker("Sections", selection: $tab) {
                ForEach(tabs, id: \.self) { tab in
                    Text(label(tab)).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .onAppear {
                if !tabs.contains(tab), let first = tabs.first {
                    tab = first
                }
            }
            VStack(spacing: 0) {
                ForEach(list(for: tab)) { section in
                    SectionRow(
                        section: section,
                        isHardest: section == session.hardest,
                        isSelected: section == session.selection
                    ) { onSelect(section) }
                    Divider().overlay(TrailTheme.line)
                }
            }
        }
    }

    private var availableTabs: [Tab] {
        if course.climbs.isEmpty {
            var tabs: [Tab] = course.notableSections.isEmpty ? [] : [.notable]
            if !course.descents.isEmpty {
                tabs.append(.descents)
            }
            return tabs
        }
        return course.descents.isEmpty ? [.key, .all] : [.key, .all, .descents]
    }

    private func label(_ tab: Tab) -> String {
        switch tab {
        case .key: "Key climbs"
        case .all: "All climbs (\(course.climbs.count))"
        case .descents: "Descents (\(course.descents.count))"
        case .notable: "Notable sections (\(course.notableSections.count))"
        }
    }

    /// Key climbs by rank; everything else in route order (D17).
    private func list(for tab: Tab) -> [CourseSection] {
        switch tab {
        case .key: course.keyClimbs
        case .all: course.climbs
        case .descents: course.descents
        case .notable: course.notableSections
        }
    }
}

struct StatsRow: View {
    let distance: Double
    let gain: Double?
    let loss: Double?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 14))
        layout {
            stat(CourseFormat.distance(distance), icon: "point.topleft.down.to.point.bottomright.curvepath")
            stat(CourseFormat.gain(gain), icon: "arrow.up.right")
            stat(CourseFormat.loss(loss), icon: "arrow.down.right")
        }
        .font(.headline.monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(CourseFormat.distance(distance)), gain \(CourseFormat.gain(gain)), loss \(CourseFormat.loss(loss))"
        )
        .accessibilityIdentifier("course-stats")
    }

    private func stat(_ value: String, icon: String) -> some View {
        Label(value, systemImage: icon).labelStyle(.titleAndIcon)
    }
}

private struct SectionRow: View {
    let section: CourseSection
    let isHardest: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(section.number)")
                    .font(.footnote.weight(.bold).monospacedDigit())
                    .frame(width: 28, height: 28)
                    .background(TrailTheme.line, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(section.title).font(.body.weight(.semibold))
                        if isHardest {
                            Text("HARDEST")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(TrailTheme.accent)
                        }
                    }
                    Text("\(section.summary) · \(section.maximumLabel)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(TrailTheme.secondary)
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark").foregroundStyle(TrailTheme.ink)
                }
            }
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(section.spokenDescription(isHardest: isHardest))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("section-\(section.id)")
    }
}

private struct SelectionCard: View {
    let section: CourseSection
    let isHardest: Bool
    let onClear: () -> Void

    /// "km 18.2–21.0"
    private var range: String {
        let end = CourseFormat.axisValue(section.endDistance).formatted(.number.precision(.fractionLength(1)))
        return "\(CourseFormat.marker(section.startDistance))–\(end)"
    }

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(section.title + (isHardest ? " · hardest" : "")).font(.headline)
                Text("\(range) · \(section.change)")
                    .font(.subheadline.monospacedDigit())
                Text("avg \(CourseFormat.percent(section.averageGradient)) · \(section.maximumLabel)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(TrailTheme.secondary)
            }
            Spacer()
            Button(action: onClear) {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Clear selection")
            .accessibilityIdentifier("clear-selection")
        }
        .padding(14)
        .background(TrailTheme.canvas, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("selection-card")
    }
}

/// "How climbs are found" (D17): thresholds, smoothing, source, and why D+ can differ.
struct ClimbMethodSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let rules = AnalysisThresholds.standard
        NavigationStack {
            List {
                Section("A climb is") {
                    Text(climbRule(rules))
                    Text(maximumRule(rules))
                    Text("Key climbs are ranked by gain × average gradient. It helps you choose what to study; "
                        + "it isn't an effort model.")
                }
                Section("Elevation") {
                    Text("Numbers come from the file's own elevation, smoothed every "
                        + "\(CourseFormat.elevation(rules.resampleSpacing)). If the file has none, terrain data "
                        + "is used and labelled.")
                    Text("Total gain can differ from a race's official figure: every tool samples and smooths "
                        + "differently. RunScape never adjusts it to match.")
                }
            }
            .navigationTitle("How climbs are found")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func climbRule(_ rules: AnalysisThresholds) -> String {
        let gain = CourseFormat.elevation(rules.climbMinimumGain)
        let gradient = CourseFormat.percent(rules.climbMinimumAverageGradient)
        let dip = CourseFormat.elevation(rules.dipMergeTolerance)
        return "At least \(gain) of gain at an average of at least \(gradient). Short dips under \(dip) "
            + "don't split a climb. Descents use the same rules downhill."
    }

    private func maximumRule(_ rules: AnalysisThresholds) -> String {
        "\"max\" is the steepest average over \(CourseFormat.elevation(rules.sustainedGradientWindow)), "
            + "not a single point."
    }
}

/// One line in the panel saying whether this course works offline, with the download action (E8).
struct TerrainStatusRow: View {
    let state: TerrainShelf.State
    let isOnline: Bool
    let onDownload: () -> Void

    var body: some View {
        Group {
            switch state {
            case .checking:
                EmptyView()
            case .offline:
                Label("Terrain available offline", systemImage: "checkmark.circle")
                    .foregroundStyle(TrailTheme.secondary)
            case let .downloading(fraction):
                VStack(alignment: .leading, spacing: 6) {
                    Text("Downloading terrain · \(fraction.formatted(.percent.precision(.fractionLength(0))))")
                        .foregroundStyle(TrailTheme.secondary)
                    ProgressView(value: fraction)
                }
            case let .notDownloaded(bytes):
                downloadButton(title: Self.downloadTitle(bytes), icon: "arrow.down.circle")
            case .failed:
                downloadButton(title: "Download stopped · Try again", icon: "exclamationmark.arrow.circlepath")
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityIdentifier("terrain-status")
    }

    static func downloadTitle(_ bytes: Int?) -> String {
        guard let bytes, bytes > 0 else { return "Download terrain for offline use" }
        return "Download terrain for offline use · \(bytes.formatted(.byteCount(style: .file)))"
    }

    private func downloadButton(title: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button(action: onDownload) {
                Label(title, systemImage: icon).frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .fontWeight(.semibold)
            .disabled(!isOnline)
            if !isOnline {
                Text("Connect to the internet to download.")
                    .font(.footnote)
                    .foregroundStyle(TrailTheme.secondary)
            }
        }
    }
}
