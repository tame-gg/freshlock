import Foundation
import FreshLockCore
import Testing
@testable import FreshLock

@MainActor
struct LibraryTests {
    let alpha = InstalledApp(bundleIdentifier: "com.example.alpha", name: "Álpha", path: "/Alpha.app")
    let beta = InstalledApp(bundleIdentifier: "com.example.beta", name: "Beta", path: "/Beta.app")

    @Test func filtersPinFavoritesAndIncludeUnassignedApps() {
        var rule = ProtectedApp(from: beta, category: .finance)
        rule.isFavorite = true
        let library = AppLibrary(installed: [alpha, beta], rules: [rule])
        #expect(library.apps(for: .all) == [beta, alpha])
        #expect(library.apps(for: .all, search: " alpha ") == [alpha])
        #expect(library.apps(for: .category(.finance), search: "EXAMPLE") == [beta])
        #expect(library.apps(for: .category(.other)) == [alpha])
        #expect(library.apps(for: .protected).isEmpty)
    }

    @Test func missingAppsRemainEditable() {
        var rule = ProtectedApp(from: alpha)
        rule.isEnabled = true
        let library = AppLibrary(installed: [beta], rules: [rule])
        #expect(library.apps(for: .protected) == [alpha])
        #expect(library.apps(for: .all) == [beta])
    }

    @Test func repeatedSwitchEventsPreserveOtherPreferences() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = FileSettingsService(directory: directory)
        let store = ConfigurationStore(settingsService: service)
        let model = ProtectionViewModel(store: store, discoveryService: AppDiscoveryService(searchPaths: []))
        model.toggleFavorite(for: alpha)
        #expect(!model.isProtected(alpha.id))
        model.setProtection(true, for: alpha)
        model.setProtection(true, for: alpha)
        #expect(try service.load().enabledProtectedApps.count == 1)
        model.setProtection(false, for: alpha)
        #expect(try service.load().protectedApp(for: alpha.id)?.isFavorite == true)
        model.toggleFavorite(for: alpha)
        #expect(try service.load().protectedApps.isEmpty)
    }

    @Test func failedSaveDoesNotPublishOrReportImportSuccess() throws {
        let store = ConfigurationStore(settingsService: ReadOnlyService())
        store.update { $0.protectedApps = [ProtectedApp(from: alpha)] }
        #expect(store.saveError != nil)
        #expect(store.configuration == .empty)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Configuration(protectedApps: [ProtectedApp(from: beta)]).encoded().write(to: url)
        #expect(throws: CocoaError.self) { try store.importConfiguration(from: url) }
        #expect(store.configuration == .empty)
    }

    @Test func unreadableDocumentIsPreservedUntilRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = FileSettingsService(directory: directory)
        try service.save(Configuration(schemaVersion: 999))
        let original = try Data(contentsOf: service.storeURL)
        let store = ConfigurationStore(settingsService: service)
        #expect(store.loadError != nil)
        store.update { $0.protectedApps = [ProtectedApp(from: alpha)] }
        #expect(try Data(contentsOf: service.storeURL) == original)
        try service.save(.empty)
        store.retryLoad()
        #expect(store.loadError == nil)
    }

    @Test func conflictingRulesAreRejected() throws {
        let rule = ProtectedApp(from: alpha)
        let data = try Configuration(protectedApps: [rule, rule]).encoded()
        #expect(throws: ConfigurationError.invalidIdentifier(alpha.id)) { try Configuration.decoded(from: data) }
    }
}

private struct ReadOnlyService: SettingsServiceProtocol {
    let storeURL = URL(fileURLWithPath: "/unused")
    func load() throws -> Configuration {
        .empty
    }

    func save(_: Configuration) throws {
        throw CocoaError(.fileWriteNoPermission)
    }
}
