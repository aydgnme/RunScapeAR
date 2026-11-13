import Domain
import SwiftUI

struct RoutesView<Settings: View>: View {
    @State private var viewModel: RoutesViewModel
    @State private var searchText = ""
    @State private var sortOrder = RouteSort.original
    @State private var library = Library.activities
    @State private var showsSettings = false
    private let isStravaConnected: Bool
    private let makeRouteDetailViewModel: @MainActor (String) -> RouteDetailViewModel
    private let makeActivityDetailViewModel: @MainActor (LibraryActivity) -> RouteDetailViewModel
    private let onConnectStrava: () -> Void
    private let settings: () -> Settings

    init(
        viewModel: RoutesViewModel,
        isStravaConnected: Bool,
        makeRouteDetailViewModel: @escaping @MainActor (String) -> RouteDetailViewModel,
        makeActivityDetailViewModel: @escaping @MainActor (LibraryActivity) -> RouteDetailViewModel,
        onConnectStrava: @escaping () -> Void,
        @ViewBuilder settings: @escaping () -> Settings
    ) {
        _viewModel = State(initialValue: viewModel)
        self.isStravaConnected = isStravaConnected
        self.makeRouteDetailViewModel = makeRouteDetailViewModel
        self.makeActivityDetailViewModel = makeActivityDetailViewModel
        self.onConnectStrava = onConnectStrava
        self.settings = settings
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    introduction
                    libraryPicker
                    content
                }
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 28)
            }
            .background(TrailTheme.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { navigationTools }
            .refreshable { await viewModel.load() }
            .task(id: isStravaConnected) {
                viewModel.setStravaConnected(isStravaConnected)
                await viewModel.load()
            }
            .sheet(isPresented: $showsSettings, onDismiss: {
                Task { await viewModel.load() }
            }, content: settings)
        }
        .tint(TrailTheme.ink)
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("A little distance.\nA new perspective.")
                .font(.system(.largeTitle, design: .serif, weight: .medium))
                .tracking(-1)
                .foregroundStyle(TrailTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Your workouts and routes, brought to life in 3D.")
                .font(.subheadline)
                .foregroundStyle(TrailTheme.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .trailing) {
            TrailContours().frame(width: 170).opacity(0.45)
        }
    }

    @ToolbarContentBuilder
    private var navigationTools: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { TrailBrand().fixedSize() }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Refresh library", systemImage: "arrow.clockwise") {
                    Task { await viewModel.load() }
                }
                Button("Settings", systemImage: "gearshape") {
                    showsSettings = true
                }
            } label: {
                Image(systemName: "person.crop.circle")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Account and library options")
        }
    }

    private var libraryPicker: some View {
        Picker("Library", selection: $library) {
            ForEach(Library.allCases, id: \.self) { library in
                Text(library.rawValue).tag(library)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    private var content: some View {
        switch library {
        case .routes where !viewModel.isStravaConnected:
            TrailStateView(
                icon: "map",
                title: "Routes come from Strava",
                message: "Connect your Strava account to explore the routes you've saved there in 3D and AR.",
                actionTitle: "Connect Strava",
                action: onConnectStrava
            )
        case .routes:
            libraryContent(
                isEmpty: viewModel.routes.isEmpty,
                errorMessage: viewModel.errorMessage
            ) { routeList }
        case .activities:
            libraryContent(
                isEmpty: viewModel.activities.isEmpty,
                errorMessage: viewModel.activitiesErrorMessage
            ) { activityList }
        }
    }

    @ViewBuilder
    private func libraryContent(
        isEmpty: Bool,
        errorMessage: String?,
        @ViewBuilder list: () -> some View
    ) -> some View {
        if viewModel.isLoading, isEmpty {
            TrailLoadingView(title: library.loadingTitle)
        } else if let errorMessage, isEmpty {
            TrailStateView(
                icon: "wifi.exclamationmark",
                title: "A pause in the trail",
                message: errorMessage,
                actionTitle: "Try again"
            ) {
                Task { await viewModel.retry() }
            }
        } else if isEmpty {
            VStack(spacing: 8) {
                TrailStateView(
                    icon: library.emptyIcon, title: "Your next adventure starts here",
                    message: library.emptyMessage,
                    actionTitle: "Manage data sources"
                ) { showsSettings = true }
                Button("Refresh library") { Task { await viewModel.load() } }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
            }
        } else {
            librarySection(warning: errorMessage, content: list)
        }
    }

    private func librarySection(
        warning: String?,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(spacing: 20) {
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(TrailTheme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            searchField
            HStack(alignment: .firstTextBaseline) {
                Text(library.heading)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                Text("\(filteredCount)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(TrailTheme.secondary)
                Spacer()
                Menu {
                    Picker("Sort", selection: $sortOrder) {
                        ForEach(RouteSort.allCases, id: \.self) { order in
                            Text(order.rawValue).tag(order)
                        }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .accessibilityValue(sortOrder.rawValue)
            }
            .foregroundStyle(TrailTheme.ink)
            if filteredCount == 0 {
                TrailStateView(
                    icon: "magnifyingglass",
                    title: library == .routes ? "No matching routes" : "No matching activities",
                    message: "Try a different name or clear your search.",
                    actionTitle: "Clear search"
                ) {
                    searchText = ""
                }
            } else {
                LazyVStack(spacing: 14) { content() }
                Label("Synced from Strava", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(TrailTheme.secondary)
                    .padding(.top, 8)
            }
        }
        .padding(.horizontal, 24)
    }

    private var routeList: some View {
        ForEach(Array(filteredRoutes.enumerated()), id: \.element.id) { index, route in
            NavigationLink {
                RouteDetailView(viewModel: makeRouteDetailViewModel(route.id))
            } label: {
                RouteCard(route: route, index: index + 1)
            }
            .buttonStyle(TrailCardButtonStyle())
        }
    }

    private var activityList: some View {
        ForEach(Array(filteredActivities.enumerated()), id: \.element.id) { index, activity in
            NavigationLink {
                RouteDetailView(viewModel: makeActivityDetailViewModel(activity))
            } label: {
                ActivityCard(item: activity, index: index + 1)
            }
            .buttonStyle(TrailCardButtonStyle())
        }
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").foregroundStyle(TrailTheme.secondary)
            TextField(
                library.searchPrompt,
                text: $searchText,
                prompt: Text(library.searchPrompt).foregroundStyle(TrailTheme.secondary)
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 54)
        .background(TrailTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(TrailTheme.ink)
    }

    private var filteredCount: Int {
        library == .routes ? filteredRoutes.count : filteredActivities.count
    }

    private var filteredRoutes: [RouteSummary] {
        sorted(viewModel.routes, name: \.name, distance: \.distance, elevation: \.elevationGain)
    }

    private var filteredActivities: [LibraryActivity] {
        sorted(
            viewModel.activities,
            name: \.summary.name,
            distance: \.summary.distance,
            elevation: \.summary.elevationGain
        )
    }

    private func sorted<Item>(
        _ items: [Item],
        name: KeyPath<Item, String>,
        distance: KeyPath<Item, Double>,
        elevation: KeyPath<Item, Double>
    ) -> [Item] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = items.filter { query.isEmpty || $0[keyPath: name].localizedCaseInsensitiveContains(query) }
        switch sortOrder {
        case .original: return matches
        case .distance: return matches.sorted { $0[keyPath: distance] < $1[keyPath: distance] }
        case .elevation: return matches.sorted { $0[keyPath: elevation] > $1[keyPath: elevation] }
        case .name:
            return matches.sorted { $0[keyPath: name].localizedStandardCompare($1[keyPath: name]) == .orderedAscending }
        }
    }
}

private enum Library: String, CaseIterable {
    case activities = "Activities"
    case routes = "Routes"

    var heading: String {
        self == .routes ? "Your routes" : "Your activities"
    }

    var searchPrompt: String {
        self == .routes ? "Find a route" : "Find an activity"
    }

    var loadingTitle: String {
        self == .routes ? "Finding your routes…" : "Finding your activities…"
    }

    var emptyIcon: String {
        self == .routes ? "map" : "figure.run"
    }

    var emptyMessage: String {
        self == .routes
            ? "Save a route in Strava, then refresh to explore it in a new dimension."
            : "Record an outdoor workout with Apple Watch or Strava, then refresh to relive it in 3D."
    }
}

private enum RouteSort: String, CaseIterable {
    case original = "Strava order"
    case distance = "Shortest first"
    case elevation = "Most climbing"
    case name = "Name"
}

#Preview {
    RoutesView(
        viewModel: PreviewFactory.routesViewModel(),
        isStravaConnected: true,
        makeRouteDetailViewModel: { _ in PreviewFactory.routeDetailViewModel() },
        makeActivityDetailViewModel: { _ in PreviewFactory.activityDetailViewModel() },
        onConnectStrava: {},
        settings: {
            SettingsView(auth: PreviewFactory.authViewModel(), health: PreviewFactory.healthAccessViewModel())
        }
    )
}
