import Foundation
import FreshLockCore

/// Only publish committed values. The helper reads the same document from disk.
@MainActor
final class ConfigurationStore: ObservableObject {
    @Published private(set) var configuration: Configuration
    @Published private(set) var loadError: String?
    @Published var saveError: String?
    private let settingsService: SettingsServiceProtocol

    init(settingsService: SettingsServiceProtocol) {
        self.settingsService = settingsService
        do {
            configuration = try settingsService.load()
        } catch {
            configuration = .empty
            loadError = error.localizedDescription
        }
    }

    func retryLoad() {
        do {
            configuration = try settingsService.load()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    @discardableResult
    func update(_ mutate: (inout Configuration) -> Void) -> Bool {
        // Never overwrite an unreadable or newer document with defaults.
        guard loadError == nil else { return false }
        var next = configuration
        mutate(&next)
        guard next != configuration else { return true }
        do {
            try commit(next)
            return true
        } catch {
            saveError = error.localizedDescription
            Log.settings.error("Failed to save configuration: \(error.localizedDescription)")
            return false
        }
    }

    func export(to url: URL) throws {
        if loadError != nil {
            throw CocoaError(.fileReadCorruptFile)
        }
        try configuration.encoded().write(to: url, options: [.atomic])
    }

    func importConfiguration(from url: URL) throws {
        try commit(Configuration.decoded(from: Data(contentsOf: url)))
    }

    private func commit(_ next: Configuration) throws {
        try settingsService.save(next)
        configuration = next
        if loadError != nil {
            loadError = nil
        }
        if saveError != nil {
            saveError = nil
        }
    }
}
