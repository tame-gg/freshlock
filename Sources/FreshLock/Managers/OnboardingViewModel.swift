//
//  OnboardingViewModel.swift
//  FreshLock
//
//  Drives the first-launch setup guide: welcoming the user, priming
//  Accessibility (required for event-driven window covering), offering
//  launch-at-login, and choosing a grace period before switch-away relock.
//

import AppKit
import Foundation
import FreshLockCore
import FreshLockEngine

@MainActor
final class OnboardingViewModel: ObservableObject {
    /// The pages of the flow, in order.
    enum Step: Int, CaseIterable {
        case welcome
        case accessibility
        case launchAtLogin
        case gracePeriod
        case done
    }

    /// Drives page slide direction: Continue inserts from trailing, Back from leading.
    enum NavigationDirection {
        case forward
        case backward
    }

    @Published private(set) var step: Step = .welcome {
        didSet {
            // Preferences can remain open alongside a replay.
            if step == .gracePeriod {
                gracePeriodSeconds = store.configuration.settings.gracePeriodSeconds
            } else if step == .launchAtLogin || step == .done {
                launchAtLoginEnabled = loginItem.isEnabled
            }
        }
    }

    @Published private(set) var navigationDirection: NavigationDirection = .forward
    @Published private(set) var launchAtLoginEnabled: Bool
    @Published private(set) var loginItemError: String?
    let isReplay: Bool
    @Published private(set) var gracePeriodSeconds: Int
    @Published private(set) var gracePeriodError: String?
    @Published var accessibilityTrusted: Bool = AccessibilityPermission.isTrusted
    /// Path of the running `.app` - shown when trust is missing so developers can
    /// match the System Settings row to this process.
    let runningBundlePath = AccessibilityPermission.runningBundlePathDisplay

    private let loginItem: LoginItemServiceProtocol
    private let store: ConfigurationStore
    private let onFinish: () -> Void
    private let onQuit: () -> Void

    init(
        loginItem: LoginItemServiceProtocol,
        store: ConfigurationStore,
        isReplay: Bool = false,
        onFinish: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.isReplay = isReplay
        self.loginItem = loginItem
        self.store = store
        self.onFinish = onFinish
        self.onQuit = onQuit
        launchAtLoginEnabled = loginItem.isEnabled
        gracePeriodSeconds = store.configuration.settings.gracePeriodSeconds
    }

    // MARK: Navigation

    var canGoBack: Bool {
        step != .welcome
    }

    var isLastStep: Bool {
        step == .done
    }

    /// Whether Continue may advance past the current step. Accessibility is a
    /// hard requirement: the user cannot leave that page until **this** process
    /// is trusted (`AXIsProcessTrusted`).
    var canContinue: Bool {
        switch step {
        case .accessibility:
            accessibilityTrusted
        case .welcome, .launchAtLogin, .gracePeriod:
            true
        case .done:
            false
        }
    }

    func next() {
        refreshAccessibilityStatus()
        guard canContinue else { return }

        if let nextStep = Step(rawValue: step.rawValue + 1) {
            navigationDirection = .forward
            step = nextStep
        }
    }

    func back() {
        if let prev = Step(rawValue: step.rawValue - 1) {
            navigationDirection = .backward
            step = prev
        }
    }

    // MARK: Actions

    /// Prompt TCC for this binary, then open Accessibility settings if still untrusted.
    func requestAccessibility() {
        accessibilityTrusted = AccessibilityPermission.requestTrust()
        if !accessibilityTrusted {
            AccessibilityPermission.openSystemSettings()
        }
    }

    func refreshAccessibilityStatus() {
        let trusted = AccessibilityPermission.isTrusted
        if trusted != accessibilityTrusted {
            accessibilityTrusted = trusted
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItem.setEnabled(enabled)
            loginItemError = loginItem.isEnabled == enabled ? nil :
                "Check FreshLock in System Settings → General → Login Items & Extensions."
        } catch {
            Log.lifecycle.error("Onboarding launch-at-login failed: \(error.localizedDescription)")
            loginItemError = "Couldn’t change launch at login. Check that FreshLock is in Applications."
        }
        syncLoginItem()
    }

    private func syncLoginItem() {
        let enabled = loginItem.isEnabled
        if launchAtLoginEnabled != enabled {
            launchAtLoginEnabled = enabled
            loginItemError = nil
        }
        if store.configuration.settings.launchAtLogin != enabled {
            if !store.update({ $0.settings.launchAtLogin = enabled }), loginItemError == nil {
                loginItemError = "FreshLock couldn’t save this preference in your backup settings."
            }
        }
    }

    func setGracePeriodSeconds(_ seconds: Int) {
        let clamped = max(0, seconds)
        let saved = store.update { $0.settings.gracePeriodSeconds = clamped }
        gracePeriodSeconds = store.configuration.settings.gracePeriodSeconds
        gracePeriodError = saved ? nil : "FreshLock couldn’t save your grace period. Try again in Settings."
    }

    func finish() {
        // Defense in depth: never mark onboarding complete without Accessibility.
        refreshAccessibilityStatus()
        guard accessibilityTrusted else {
            navigationDirection = .backward
            step = .accessibility
            return
        }
        onFinish()
    }

    /// Escape hatch while the first-run window has no close button. Presenter
    /// decides terminate vs dismiss (replay from Preferences).
    func quit() {
        onQuit()
    }

    /// The poll only updates the indicator. Advance when returning from System Settings.
    func handleReactivation() {
        switch step {
        case .accessibility:
            next()
        case .launchAtLogin, .done:
            refreshAccessibilityStatus()
            syncLoginItem()
        case .gracePeriod:
            gracePeriodSeconds = store.configuration.settings.gracePeriodSeconds
        default:
            break
        }
    }
}
