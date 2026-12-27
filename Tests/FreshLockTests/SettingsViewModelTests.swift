import Foundation
import FreshLockCore
import FreshLockEngine
import Testing
@testable import FreshLock

@MainActor
struct SettingsViewModelTests {
    private final class LoginItem: LoginItemServiceProtocol {
        var isEnabled = false
        var needsApproval = false

        func setEnabled(_ enabled: Bool) {
            isEnabled = enabled && !needsApproval
        }
    }

    private struct MemorySettings: SettingsServiceProtocol {
        let storeURL = URL(fileURLWithPath: "/dev/null")
        func load() -> Configuration {
            .empty
        }

        func save(_: Configuration) {}
    }

    private let store = ConfigurationStore(settingsService: MemorySettings())
    private let loginItem = LoginItem()

    @Test func shortcutsMustBeDistinctAndCanBeCleared() {
        let model = SettingsViewModel(store: store, loginItem: loginItem)
        let lock = model.shortcut(\.lockAllShortcut)
        let unlock = model.shortcut(\.unlockAllShortcut)
        let shortcut = GlobalShortcut(keyCode: 37, modifiers: [.option, .command])
        lock.wrappedValue = shortcut
        unlock.wrappedValue = shortcut
        #expect(model.shortcutError != nil)
        #expect(unlock.wrappedValue == nil)
        #expect(lock.wrappedValue == shortcut)
        lock.wrappedValue = nil
        unlock.wrappedValue = shortcut
        #expect(model.shortcutError == nil)
        #expect(lock.wrappedValue == nil)
        #expect(unlock.wrappedValue == shortcut)
    }

    @Test func deferredLoginApprovalRefreshesFromSystem() {
        let model = SettingsViewModel(store: store, loginItem: loginItem)
        loginItem.needsApproval = true
        model.launchAtLogin.wrappedValue = true
        #expect(!model.launchAtLogin.wrappedValue)
        #expect(!model.settings.launchAtLogin)
        #expect(model.loginItemError != nil)
        loginItem.isEnabled = true
        model.refreshLoginItem()
        #expect(model.launchAtLogin.wrappedValue)
        #expect(model.loginItemError == nil)
        #expect(model.settings.launchAtLogin)
    }

    @Test func changingAppearancePreservesLoginAndDuration() {
        let model = SettingsViewModel(store: store, loginItem: loginItem)
        model.launchAtLogin.wrappedValue = true
        model.binding(\.gracePeriodSeconds).wrappedValue = 47
        model.binding(\.overlayStyle).wrappedValue = .solid
        #expect(model.settings.launchAtLogin)
        #expect(model.settings.gracePeriodSeconds == 47)
        #expect(model.settings.overlayStyle == .solid)
    }
}
