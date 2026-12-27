//
//  PreferencesView.swift
//  FreshLock
//

import AppKit
import FreshLockCore
import SwiftUI
import UniformTypeIdentifiers

struct PreferencesView: View {
    @ObservedObject var viewModel: SettingsViewModel
    var pane: SettingsPane = .general

    var body: some View {
        SettingsPageBody {
            switch pane {
            case .general: generalPage
            case .locking: lockingPage
            case .shortcuts: shortcutsPage
            case .backup: backupPage
            case .advanced: AdvancedSettingsPage(viewModel: viewModel)
            case .about: AboutView(embedded: true)
            }
        }
        .tint(Theme.accent)
        .environment(\.preferLiquidGlass, viewModel.settings.preferLiquidGlass)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if pane == .general {
                viewModel.refreshLoginItem()
            }
        }
    }

    @ViewBuilder
    private var generalPage: some View {
        SettingsSection(title: "Startup and menu bar") {
            SettingsCard {
                SettingsSwitch(
                    symbol: "power",
                    title: "Launch at login",
                    subtitle: "Start protecting apps when you sign in.",
                    isOn: viewModel.launchAtLogin
                )
                CardDivider()
                SettingsSwitch(
                    symbol: "menubar.rectangle",
                    title: "Show menu bar icon",
                    subtitle: "Access your apps and lock controls from the menu bar.",
                    isOn: viewModel.showMenuBarIcon
                )
                CardDivider()
                SettingsSwitch(
                    symbol: "bell",
                    title: "Launch notifications",
                    subtitle: "Notify me when a protected app opens.",
                    isOn: viewModel.binding(\.notifyOnProtectedLaunch)
                )
            }
            if let error = viewModel.loginItemError {
                SettingsFootnote(text: "\(error)", isError: true)
            }
            if !viewModel.showMenuBarIcon.wrappedValue {
                SettingsFootnote(text: "Reopen FreshLock from Finder or Spotlight to see this window.")
            }
        }

        SettingsSection(title: "Appearance") {
            SettingsCard {
                SettingsRow(
                    symbol: "rectangle.on.rectangle",
                    title: "Lock screen",
                    subtitle: "Choose how FreshLock covers app windows."
                )
                CardContinuation {
                    OverlayStylePicker(selection: viewModel.binding(\.overlayStyle))
                }
                CardDivider()
                SettingsSwitch(
                    symbol: "circle.lefthalf.filled",
                    title: "Liquid Glass",
                    subtitle: "Use translucent glass for FreshLock controls.",
                    isOn: viewModel.binding(\.preferLiquidGlass)
                )
            }
            if !LiquidGlassSupport.isAvailable {
                SettingsFootnote(text: LiquidGlassSupport.unavailableNote)
            }
        }
    }

    @ViewBuilder
    private var lockingPage: some View {
        SettingsSection(title: "Automatic locking") {
            SettingsCard {
                SettingsRow(
                    symbol: "clock.arrow.circlepath",
                    title: "Default rule",
                    subtitle: "Applies to apps without a custom rule."
                ) {
                    Picker("Default rule", selection: defaultRelockKind) {
                        ForEach(PolicyKind.explicitCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                if defaultRelockKind.wrappedValue.needsMinutes {
                    CardContinuation {
                        Stepper(value: defaultRelockMinutes, in: 1 ... 240) {
                            Text("\(defaultRelockMinutes.wrappedValue) min")
                                .monospacedDigit()
                        }
                        .fixedSize()
                    }
                }
                CardDivider()
                SettingsSwitch(
                    symbol: "arrow.left.arrow.right",
                    title: "Lock when switching away",
                    subtitle: "Apply this to every protected app, even those with a custom rule.",
                    isOn: viewModel.binding(\.requireEveryLaunch)
                )
                CardDivider()
                SettingsRow(
                    symbol: "hourglass",
                    title: "Grace period",
                    subtitle: "Keep windows covered but skip repeat prompts if you return within this time."
                ) {
                    GracePeriodEditor(seconds: viewModel.binding(\.gracePeriodSeconds))
                }
            }
            if defaultRelockKind.wrappedValue == .afterInactivity {
                SettingsFootnote(text: "Inactivity starts after your last keyboard or mouse input.")
            }
        }

        SettingsSection(title: "Authentication") {
            SettingsCard {
                SettingsSwitch(
                    symbol: "touchid",
                    title: "Prompt automatically",
                    subtitle: "Ask when a locked app opens. Turn off to wait until you click Unlock.",
                    isOn: viewModel.binding(\.automaticallyPromptAuthentication)
                )
            }
        }
    }

    private var shortcutsPage: some View {
        SettingsSection(title: "Global shortcuts") {
            SettingsCard {
                SettingsRow(
                    symbol: "lock",
                    title: "Lock all",
                    subtitle: "Lock every protected app immediately."
                ) {
                    ShortcutRecorderView(shortcut: viewModel.shortcut(\.lockAllShortcut), label: "Lock all")
                }
                CardDivider()
                SettingsRow(
                    symbol: "lock.open",
                    title: "Unlock all",
                    subtitle: "Authenticate once for open protected apps."
                ) {
                    ShortcutRecorderView(shortcut: viewModel.shortcut(\.unlockAllShortcut), label: "Unlock all")
                }
            }
            if let message = viewModel.shortcutError {
                SettingsFootnote(text: "\(message)", isError: true)
            }
            SettingsFootnote(
                text: "Include ⌘, ⌥ or ⌃ in each shortcut. While recording, press Delete to clear or Esc to cancel."
            )
        }
    }

    private var backupPage: some View {
        SettingsSection(title: "Configuration") {
            SettingsCard {
                SettingsActionRow(
                    symbol: "square.and.arrow.up",
                    title: "Export configuration…",
                    subtitle: "Save your app list and preferences as a JSON file.",
                    action: exportConfiguration
                )
                CardDivider()
                SettingsActionRow(
                    symbol: "square.and.arrow.down",
                    title: "Import configuration…",
                    subtitle: "Replace this setup with a saved configuration.",
                    action: importConfiguration
                )
            }
            if let backupStatus = viewModel.backupStatus {
                SettingsFootnote(text: "\(backupStatus)", isError: viewModel.backupIsError)
            }
            SettingsFootnote(text: "Backups include app names, paths and settings. They never include passwords.")
        }
    }

    private var relockPolicy: Binding<RelockPolicy> {
        viewModel.binding(\.defaultRelockPolicy)
    }

    private var defaultRelockKind: Binding<PolicyKind> {
        .init(
            get: { PolicyKind(from: relockPolicy.wrappedValue) },
            set: { kind in
                let minutes = defaultRelockMinutes.wrappedValue
                relockPolicy.wrappedValue = kind.makePolicy(minutes: minutes) ?? .everyLaunch
            }
        )
    }

    private var defaultRelockMinutes: Binding<Int> {
        .init(
            get: { relockPolicy.wrappedValue.minutes ?? 15 },
            set: { minutes in
                let kind = PolicyKind(from: relockPolicy.wrappedValue)
                relockPolicy.wrappedValue = kind.makePolicy(minutes: minutes) ?? .everyLaunch
            }
        )
    }

    private func exportConfiguration() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "FreshLock-configuration.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try viewModel.exportConfiguration(to: url)
            viewModel.setBackupStatus("Exported to \(url.lastPathComponent).", isError: false)
        } catch {
            viewModel.setBackupStatus("Export failed: \(error.localizedDescription)", isError: true)
        }
    }

    private func importConfiguration() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let alert = NSAlert()
        alert.messageText = "Replace your current configuration?"
        alert.informativeText = "“\(url.lastPathComponent)” will replace your app list and preferences. " +
            "Apps missing from this file will lose protection."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Replace").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }

        do {
            try viewModel.importConfiguration(from: url)
            viewModel.setBackupStatus("Imported from \(url.lastPathComponent).", isError: false)
        } catch {
            viewModel.setBackupStatus("Import failed: \(error.localizedDescription)", isError: true)
        }
    }
}
