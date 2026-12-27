// swift-tools-version: 6.0
//
//  Package.swift
//  FreshLock
//
//  The package is intentionally split into targets:
//
//  • `FreshLockCore` — models, services, unlock state (unit-testable).
//  • `FreshLockEngine` — AppKit lock pipeline (overlay + LA) + EnforcePolicySync.
//  • `FreshLockEnforce` — pure exec-gate policy for Phase 1 (no ES link).
//  • `FreshLockEnforceExtension` — Endpoint Security AUTH_EXEC client.
//    Assemble with Scripts/build-systemextension.sh; optional EMBED_SYSTEM_EXTENSION=1.
//    Default build-app.sh does not embed; SIP-on enforce needs Apple ES entitlement.
//  • `FreshLock` / `FreshLockHelper` — GUI and background helper executables.
//
import PackageDescription

let package = Package(
    name: "FreshLock",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "FreshLockCore", targets: ["FreshLockCore"]),
        .library(name: "FreshLockEngine", targets: ["FreshLockEngine"]),
        .library(name: "FreshLockEnforce", targets: ["FreshLockEnforce"]),
        .executable(name: "FreshLock", targets: ["FreshLock"]),
        .executable(name: "FreshLockHelper", targets: ["FreshLockHelper"]),
        .executable(name: "FreshLockEnforceExtension", targets: ["FreshLockEnforceExtension"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.11.1")
    ],
    targets: [
        .target(
            name: "FreshLockCore",
            path: "Sources/FreshLockCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        // The AppKit-based locking engine, shared by the GUI and the helper so
        // "the helper does the protecting" is a real, buildable arrangement.
        .target(
            name: "FreshLockEngine",
            dependencies: ["FreshLockCore", "FreshLockEnforce"],
            path: "Sources/FreshLockEngine",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        // Pure policy for kernel-held AUTH_EXEC (Phase 1). No EndpointSecurity
        // link — keeps `swift test` free of entitlement/privilege requirements.
        .target(
            name: "FreshLockEnforce",
            path: "Sources/FreshLockEnforce",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "FreshLock",
            dependencies: [
                "FreshLockCore", "FreshLockEngine", "FreshLockEnforce",
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/FreshLock",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        // The background helper: a headless accessory process that runs the
        // engine independently of the settings UI.
        .executableTarget(
            name: "FreshLockHelper",
            dependencies: ["FreshLockCore", "FreshLockEngine"],
            path: "Sources/FreshLockHelper",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        // ES AUTH_EXEC client. Package via Scripts/build-systemextension.sh;
        // embed only with EMBED_SYSTEM_EXTENSION=1 (off by default).
        .executableTarget(
            name: "FreshLockEnforceExtension",
            dependencies: ["FreshLockEnforce"],
            path: "Sources/FreshLockEnforceExtension",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedLibrary("EndpointSecurity")
            ]
        ),
        .testTarget(
            name: "FreshLockTests",
            dependencies: ["FreshLock", "FreshLockCore", "FreshLockEngine"],
            path: "Tests/FreshLockTests"
        ),
        .testTarget(
            name: "FreshLockEngineTests",
            dependencies: ["FreshLockCore", "FreshLockEngine"],
            path: "Tests/FreshLockEngineTests"
        ),
        .testTarget(
            name: "FreshLockCoreTests",
            dependencies: ["FreshLockCore", "FreshLockEnforce"],
            path: "Tests/FreshLockCoreTests"
        )
    ]
)
