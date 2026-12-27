import Foundation
import Testing
@testable import FreshLockEngine

@MainActor
struct ConfigurationFileWatcherTests {
    @Test func immediateRestartStillDetectsAtomicWrites() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("configuration.json")
        var changes = 0
        let watcher = ConfigurationFileWatcher(url: file) { changes += 1 }
        watcher.start()
        watcher.stop()
        watcher.start()
        defer { watcher.stop() }
        try await Task.sleep(for: .milliseconds(50))
        try Data("{}".utf8).write(to: file, options: .atomic)
        for _ in 0 ..< 60 where changes == 0 {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(changes == 1)
    }
}
