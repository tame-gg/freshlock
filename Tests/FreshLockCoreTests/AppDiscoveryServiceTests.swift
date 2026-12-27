//
//  AppDiscoveryServiceTests.swift
//  FreshLockCoreTests
//
//  Exercises discovery against a synthetic `.app` bundle in a temp directory,
//  so the test is hermetic and doesn't depend on what's installed on the host.
//

import Foundation
import Testing
@testable import FreshLockCore

struct AppDiscoveryServiceTests {
    /// Build a minimal `.app` bundle with the given Info.plist keys.
    private func makeBundle(in dir: URL, name: String, bundleID: String, version: String) throws -> URL {
        let app = dir.appendingPathComponent("\(name).app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleName": name,
            "CFBundleShortVersionString": version
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return app
    }

    @Test func discoversBundlesAndReadsMetadata() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        _ = try makeBundle(in: dir, name: "Zeta", bundleID: "com.example.zeta", version: "2.0")
        _ = try makeBundle(in: dir, name: "Alpha", bundleID: "com.example.alpha", version: "1.0")

        let service = AppDiscoveryService(searchPaths: [dir])
        let apps = service.discoverApps()

        #expect(apps.count == 2)
        // Sorted alphabetically by name.
        #expect(apps.first?.name == "Alpha")
        let zeta = apps.first { $0.bundleIdentifier == "com.example.zeta" }
        #expect(zeta?.version == "2.0")
    }

    @Test func includesStandaloneTargetsAndExcludesHosts() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let finder = try makeBundle(in: dir, name: "Finder", bundleID: "com.apple.finder", version: "1")
        _ = try makeBundle(in: dir, name: "FreshLock", bundleID: "gg.tame.freshlock", version: "1")
        _ = try makeBundle(in: dir, name: "Helper", bundleID: "gg.tame.freshlock.helper", version: "1")
        _ = try makeBundle(in: dir, name: "Broken", bundleID: "", version: "1")
        for paths in [[finder], [dir]] {
            let apps = AppDiscoveryService(searchPaths: paths).discoverApps()
            #expect(apps.map(\.id) == ["com.apple.finder"])
        }
    }

    @Test func ignoresNonAppEntries() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        try "hello".write(to: dir.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        _ = try makeBundle(in: dir, name: "Real", bundleID: "com.example.real", version: "1.0")

        let apps = AppDiscoveryService(searchPaths: [dir]).discoverApps()
        #expect(apps.map(\.bundleIdentifier) == ["com.example.real"])
    }
}

struct AuthErrorMappingTests {
    @Test func retryabilityFlags() {
        #expect(AuthError.authenticationFailed.isRetryable)
        #expect(!AuthError.biometryNotEnrolled.isRetryable)
    }
}
