import Foundation
import FreshLockCore

/// One indexed snapshot per render. Discovery already returns apps in name order.
struct AppLibrary {
    let installed: [InstalledApp]
    let protected: [InstalledApp]
    let favorites: [InstalledApp]
    let installedIDs: Set<String>
    private let byID: [String: ProtectedApp]

    init(installed: [InstalledApp], rules: [ProtectedApp]) {
        self.installed = installed
        let ids = Set(installed.map(\.id))
        installedIDs = ids
        byID = Dictionary(rules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let indexed = Dictionary(installed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func apps(matching key: KeyPath<ProtectedApp, Bool>) -> [InstalledApp] {
            rules.filter { $0[keyPath: key] }.map {
                indexed[$0.id] ?? InstalledApp(bundleIdentifier: $0.id, name: $0.name, path: $0.path)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        protected = apps(matching: \.isEnabled)
        favorites = apps(matching: \.isFavorite)
    }

    func apps(for item: SidebarItem, search: String = "") -> [InstalledApp] {
        let base: [InstalledApp] = switch item {
        case .all: installed
        case .protected: protected
        case .favorites: favorites
        case .settings: []
        case let .category(category): installed.filter { (byID[$0.id]?.category ?? .other) == category }
        }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var pinned = [InstalledApp]()
        var rest = [InstalledApp]()
        for app in base where query.isEmpty || app.name.localizedStandardContains(query)
            || app.id.localizedStandardContains(query)
        {
            if byID[app.id]?.isFavorite == true {
                pinned.append(app)
            } else {
                rest.append(app)
            }
        }
        return pinned + rest
    }
}
