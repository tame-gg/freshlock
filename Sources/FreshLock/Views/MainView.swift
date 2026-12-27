import FreshLockCore
import SwiftUI

struct MainView: View {
    @ObservedObject var viewModel: ProtectionViewModel
    @ObservedObject var settingsViewModel: SettingsViewModel
    @AppStorage("library.grid") private var grid = true
    @FocusState private var searching: Bool

    var body: some View {
        let library = viewModel.library
        HStack(spacing: 0) {
            LibrarySidebar(
                selection: $viewModel.sidebarSelection,
                library: library,
                policy: viewModel.defaultRelockPolicy
            )
            if let error = viewModel.store.loadError, viewModel.sidebarSelection != .settings(.backup) {
                ContentUnavailableView {
                    Label("Can’t load protection rules", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { viewModel.store.retryLoad() }
                    Button("Restore Backup…") { viewModel.sidebarSelection = .settings(.backup) }
                }
            } else if let pane = viewModel.sidebarSelection.settingsPane {
                VStack(spacing: 0) {
                    PageHeader(symbol: pane.symbolName, title: pane.title, subtitle: pane.summary)
                    PreferencesView(viewModel: settingsViewModel, pane: pane)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .id(pane)
            } else {
                catalogue(library)
            }
        }
        .frame(minWidth: 760, minHeight: 530)
        .background(Theme.windowBackground)
        .tint(Theme.accent)
        .environment(\.preferLiquidGlass, viewModel.configuration.settings.preferLiquidGlass)
        .onChange(of: viewModel.sidebarSelection) {
            viewModel.searchText = ""
            viewModel.optionsPresentedFor = nil
        }
        .alert("Changes couldn’t be saved", isPresented: Binding(
            get: { viewModel.store.saveError != nil },
            set: {
                if !$0 {
                    viewModel.store.saveError = nil
                }
            }
        )) {} message: {
            Text(viewModel.store.saveError ?? "")
        }
    }

    private func catalogue(_ library: AppLibrary) -> some View {
        let apps = library.apps(for: viewModel.sidebarSelection, search: viewModel.searchText)
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(viewModel.sidebarSelection.title)
                    .font(.system(size: 26, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                search
                Picker("Layout", selection: $grid) {
                    Image(systemName: "square.grid.2x2").accessibilityLabel("Grid").tag(true)
                    Image(systemName: "list.bullet").accessibilityLabel("List").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            .padding(.top, 14)
            .padding(.horizontal, 26)
            HStack(spacing: 8) {
                categoryMenu
                Spacer()
                Text(apps.count == 1 ? "1 app" : "\(apps.count) apps")
                    .monospacedDigit()
                Button {
                    Task { await viewModel.refreshInstalledApps() }
                } label: {
                    if viewModel.isLoadingCatalogue {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isLoadingCatalogue)
                .keyboardShortcut("r")
                .help("Rescan applications (⌘R)")
                .accessibilityLabel("Rescan applications")
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 26)
            .padding(.top, 16)
            .padding(.bottom, 12)
            if viewModel.isLoadingCatalogue, library.installed.isEmpty {
                ProgressView("Scanning applications…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if apps.isEmpty {
                emptyState
            } else {
                collection(apps, library: library)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var search: some View {
        HStack(spacing: 7) {
            Button { searching = true } label: { Image(systemName: "magnifyingglass") }
                .keyboardShortcut("f")
                .accessibilityLabel("Find apps")
            TextField("Search apps", text: $viewModel.searchText)
                .textFieldStyle(.plain)
                .foregroundStyle(.primary)
                .focused($searching)
                .onExitCommand { viewModel.searchText = ""; searching = false }
            if !viewModel.searchText.isEmpty {
                Button { viewModel.searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .accessibilityLabel("Clear search")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(width: 190, height: 32)
        .freshLockGlass(enabled: viewModel.configuration.settings.preferLiquidGlass, in: Capsule())
        .overlay(Capsule().strokeBorder(searching ? Theme.accent : Theme.cardStroke).allowsHitTesting(false))
    }

    private var categoryTitle: String {
        if case let .category(category) = viewModel.sidebarSelection {
            return category.displayName
        }
        return "All Categories"
    }

    @ViewBuilder private var categoryMenu: some View {
        switch viewModel.sidebarSelection {
        case .all, .category:
            Menu {
                Picker("Category", selection: $viewModel.sidebarSelection) {
                    Text("All Categories").tag(SidebarItem.all)
                    ForEach(AppCategory.allCases, id: \.self) { category in
                        Label(category.displayName, systemImage: category.symbolName)
                            .tag(SidebarItem.category(category))
                    }
                }
            } label: {
                Label(
                    categoryTitle,
                    systemImage: "line.3.horizontal.decrease.circle"
                )
            }
            .menuStyle(.borderlessButton).fixedSize()
        case .protected:
            Text("Apps that require authentication")
        default:
            Text("Pinned to the top of All Apps")
        }
    }

    private func collection(_ apps: [InstalledApp], library: AppLibrary) -> some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(grid ? .adaptive(minimum: 150) : .flexible(), spacing: 12)],
                spacing: grid ? 12 : 6
            ) {
                ForEach(apps) { app in
                    AppRowView(
                        viewModel: viewModel,
                        app: app,
                        grid: grid,
                        installed: library.installedIDs.contains(app.id)
                    )
                }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 4)
            .padding(.bottom, 22)
        }
        .id(viewModel.sidebarSelection)
    }

    private var emptyState: some View {
        let filtering = !viewModel.searchText.isEmpty
        let item = viewModel.sidebarSelection
        let message = switch item {
        case .protected: "Turn on Protect for an app in All Apps."
        case .favorites: "Click the star on an app to pin it here."
        case .category: "Use an app’s options to assign it to this category."
        default: viewModel.catalogueError ?? "Try scanning again."
        }
        return ContentUnavailableView {
            Label(
                filtering ? "No matches" : "No apps here yet",
                systemImage: filtering ? "magnifyingglass" : item.symbolName
            )
        } description: {
            Text(filtering ? "Try an app name or bundle identifier." : message)
        } actions: {
            if filtering {
                Button("Clear Search") { viewModel.searchText = "" }
            } else if item != .all {
                Button("Show All Apps") { viewModel.sidebarSelection = .all }
            } else {
                Button("Scan Again") { Task { await viewModel.refreshInstalledApps() } }
            }
        }
    }
}

extension SidebarItem {
    var title: String {
        switch self {
        case .all: "All Apps"
        case .protected: "Protected"
        case .favorites: "Favorites"
        case let .settings(pane): pane.title
        case .category: "All Apps"
        }
    }

    var symbolName: String {
        switch self {
        case .all: "square.grid.2x2.fill"
        case .protected: "lock.fill"
        case .favorites: "star.fill"
        case let .settings(pane): pane.symbolName
        case let .category(category): category.symbolName
        }
    }
}
