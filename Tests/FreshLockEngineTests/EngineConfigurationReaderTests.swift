import Foundation
import FreshLockCore
import Testing
@testable import FreshLockEngine

@MainActor
struct EngineConfigurationReaderTests {
    @Test func failedReadPreservesProtectionAndLaterValidChangesApply() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = FileSettingsService(directory: directory)
        let app = ProtectedApp(bundleIdentifier: "test.freshlock.session", name: "Example", path: "")
        let protected = Configuration(protectedApps: [app])
        try service.save(protected)
        let reader = EngineConfigurationReader(settings: service)
        #expect(reader.read() == protected)

        try Data("invalid JSON".utf8).write(to: service.storeURL, options: .atomic)
        #expect(reader.read() == protected)
        let seeded = EngineConfigurationReader(settings: service, initial: protected)
        #expect(seeded.read() == protected)

        try service.save(.empty)
        #expect(reader.read() == .empty)
    }
}
