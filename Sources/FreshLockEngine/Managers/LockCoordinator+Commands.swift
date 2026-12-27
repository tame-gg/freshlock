//
//  LockCoordinator+Commands.swift
//  FreshLockEngine
//
//  Commands the user issues directly rather than by switching apps: the global
//  lock/unlock shortcuts and menu-bar actions, and Quit from the lock overlay.
//  They share the coordinator's state but none of its event plumbing.
//

import AppKit
import FreshLockCore

@MainActor
extension LockCoordinator {
    func lockNow(_ bundleID: String) {
        // A pending batch could grant this app again after the user's lock.
        cancelBulkUnlock()
        cancelSecuring(bundleID)
        store.lock(bundleID)
        secureFrontmost(ifMatching: bundleID)
    }

    func lockAllNow() {
        cancelPendingUnlocks()
        store.lockAll()
        secureFrontmost()
        Log.lifecycle.info("Lock All")
    }

    private func secureFrontmost(ifMatching target: String? = nil) {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let id = front.bundleIdentifier,
              target == nil || id == target,
              !FreshLockIdentity.transientFrontmostBundleIDs.contains(id),
              closing[id] == nil else { return }
        let config = configProvider()
        guard let app = config.protectedApp(for: id), app.isEnabled else { return }
        // Order the cover synchronously before waiting for the LA host.
        presentOverlay(for: app, config: config, pid: front.processIdentifier)
        beginSecuring(app, config: config, pid: front.processIdentifier)
    }

    func unlockAllNow() {
        authenticateAndGrantAll(scope: .untilSleep, reason: "unlock your protected apps")
    }

    /// Menu-bar / API path: require LocalAuthentication, then grant until sleep.
    func unlockUntilSleepNow() {
        authenticateAndGrantAll(scope: .untilSleep, reason: "unlock protected apps until sleep")
    }

    /// Menu-bar / API path: require LocalAuthentication, then grant until logout.
    func unlockUntilLogoutNow() {
        authenticateAndGrantAll(scope: .untilLogout, reason: "unlock protected apps until logout")
    }

    func authenticateAndGrantAll(scope: UnlockScope, reason: String) {
        guard bulkUnlock == nil, authInFlight.isEmpty else { return }
        let targets = configProvider().enabledProtectedApps.compactMap { app -> (String, pid_t)? in
            guard let pid = livePID(for: app.bundleIdentifier) else { return nil }
            return (app.bundleIdentifier, pid)
        }
        guard !targets.isEmpty else { return }
        bulkUnlock = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer {
                if !Task.isCancelled {
                    bulkUnlock = nil
                }
            }
            await armHostForTouchID()
            guard !Task.isCancelled else { return }
            let result = await auth.authenticate(reason: reason)
            guard !Task.isCancelled, case .success = result else { return }
            let config = configProvider()
            var granted = 0
            for (bundleID, pid) in targets {
                guard config.protectedApp(for: bundleID)?.isEnabled == true,
                      closing[bundleID] == nil,
                      ProtectedAppProcess.allPIDs(forBundleID: bundleID).contains(pid) else { continue }
                cancelSecuring(bundleID)
                store.grantUnlock(bundleID, scope: scope, sessionPID: pid)
                overlay.dismissOverlay(for: bundleID)
                awaitingManualUnlock.remove(bundleID)
                visibility.stopKeeping(bundleID)
                failureCounts[bundleID] = nil
                promptBudget.clearHistory(for: bundleID)
                granted += 1
            }
            startProcessPolling()
            Log.lifecycle.info("Authenticated unlock (\(scope.displayName)) granted for \(granted) apps")
        }
    }

    /// Keep the cover until termination. Only the processes the user chose
    /// to quit may be force-closed after the grace period.
    func quitProtectedApp(app: ProtectedApp) {
        let bundleID = app.bundleIdentifier
        guard closing[bundleID] == nil else { return }
        cancelSecuring(bundleID)
        store.lock(bundleID)
        visibility.stopKeeping(bundleID)
        awaitingManualUnlock.remove(bundleID)
        let targets = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        closing[bundleID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled else { return }
            for target in targets where !target.isTerminated {
                target.forceTerminate()
            }
            closing[bundleID] = nil
            reconcileDeadSessions()
        }
        targets.forEach { $0.terminate() }
        Log.lifecycle.info("Closing \(bundleID, privacy: .public) after quit")
    }
}
