//
//  AdvancedSettingsPage.swift
//  FreshLock
//

import AppKit
import FreshLockEngine
import SwiftUI

struct AdvancedSettingsPage: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var trusted = AccessibilityPermission.isTrusted

    var body: some View {
        SettingsSection(title: "Permissions and setup") {
            SettingsCard {
                SettingsRow(
                    symbol: "accessibility",
                    title: "Accessibility",
                    subtitle: "Lets FreshLock follow protected windows as they open and move."
                ) {
                    if trusted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Theme.protected)
                    } else {
                        Button("Open Settings…") {
                            AccessibilityPermission.requestTrust()
                            AccessibilityPermission.openSystemSettings()
                        }
                    }
                }
                if !trusted {
                    CardContinuation {
                        DisclosureGroup("Already enabled?") {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Check that the entry in System Settings matches this copy of FreshLock.")
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(AccessibilityPermission.runningBundlePathDisplay)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        }
                        .font(.callout)
                    }
                }
                CardDivider()
                SettingsActionRow(
                    symbol: "arrow.counterclockwise",
                    title: "Replay setup guide…",
                    subtitle: "Review permissions, login options and locking."
                ) {
                    NotificationCenter.default.post(name: OnboardingPresenter.replayNotification, object: nil)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AccessibilityPermission.isTrusted
        }

        SettingsSection(title: "Developer") {
            SettingsCard {
                SettingsSwitch(
                    symbol: "hammer",
                    title: "Developer mode",
                    subtitle: "Show controls for the Endpoint Security extension.",
                    isOn: viewModel.binding(\.developerMode)
                )
            }
        }

        if viewModel.settings.developerMode {
            enforcementSection
        }
    }

    /// Keep the registrar alive when navigating to another pane while macOS
    /// is waiting for approval. A second request would overwrite the first.
    private var enforcementSection: some View {
        ExtensionSettings(registrar: viewModel.systemExtensionRegistrar)
    }
}

private struct ExtensionSettings: View {
    @ObservedObject var registrar: SystemExtensionRegistrar

    private var pending: Bool {
        registrar.status == .submitting || registrar.status == .needsUserApproval
    }

    var body: some View {
        SettingsSection(title: "Endpoint Security") {
            SettingsCard {
                if registrar.isExtensionEmbedded {
                    SettingsRow(
                        symbol: "checkmark.seal",
                        title: "Extension registration",
                        subtitle: "\(registrar.status.displayText)"
                    )
                    CardContinuation {
                        HStack {
                            Button("Activate…", action: registrar.activate)
                            Button("Deactivate", action: registrar.deactivate)
                        }
                        .disabled(pending)
                    }
                } else {
                    SettingsRow(
                        symbol: "shield.lefthalf.filled",
                        title: "Extension unavailable",
                        subtitle: "This build of FreshLock does not include the system extension."
                    )
                }
            }
            SettingsFootnote(
                text: """
                Enforcement requires a signed build with EMBED_SYSTEM_EXTENSION=1, the Endpoint Security entitlement \
                and Full Disk Access. See docs/ENFORCEMENT.md for setup.
                """
            )
        }
    }
}
