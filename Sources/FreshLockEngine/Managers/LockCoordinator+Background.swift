import AppKit
import FreshLockCore

@MainActor
extension LockCoordinator {
    /// Privacy and authentication are independent. A grace grant permits a
    /// quick return without another prompt, never a view behind other windows.
    func reconcileBackground(config: Configuration, liveByBundle: [String: Set<pid_t>], frontID: String?) {
        if let frontID {
            enforceSwitchAway(newFrontmost: frontID, config: config)
        }

        for (id, grant) in coveredDuringGrace {
            guard store.grants[id] == grant, let app = config.protectedApp(for: id),
                  shouldRelock(app, settings: config.settings)
            else {
                coveredDuringGrace[id] = nil
                if store.hasGrant(id) {
                    overlay.dismissOverlay(for: id)
                }
                continue
            }
            if !isWithinGracePeriod(id, config: config) {
                coveredDuringGrace[id] = nil
                store.lock(id)
            } else if frontID == id {
                coveredDuringGrace[id] = nil
                overlay.dismissOverlay(for: id)
            }
        }

        // Also handle apps already open when protection is enabled, expiring
        // grants and Lock All. Never unhide an app or start auth in this pass.
        for (id, pids) in liveByBundle {
            guard id != frontID, !FreshLockIdentity.transientFrontmostBundleIDs.contains(id),
                  !overlay.isShowingOverlay(for: id),
                  coveredDuringGrace[id] != nil || !store.isUnlockedWhileAlive(id, livePIDs: pids),
                  let app = config.protectedApp(for: id), app.isEnabled,
                  let pid = pids.count == 1 ? pids.first : livePID(for: id) else { continue }
            presentOverlay(for: app, config: config, pid: pid, background: true)
        }
    }

    func enforceSwitchAway(newFrontmost bundleID: String, config: Configuration) {
        // Activating the GUI to host LocalAuthentication is a transient
        // handoff. Switching to the FreshLock library itself is a real switch.
        let hostingPrompt = !authInFlight.isEmpty || bulkUnlock != nil
        if FreshLockIdentity.authUIBundleIDs.contains(bundleID)
            || (FreshLockIdentity.hostBundleIDs.contains(bundleID) && hostingPrompt)
        {
            return
        }

        if let previous = lastFrontmostProtected, previous != bundleID,
           let app = config.protectedApp(for: previous), app.isEnabled
        {
            if shouldRelock(app, settings: config.settings) {
                if isWithinGracePeriod(previous, config: config) {
                    coveredDuringGrace[previous] = store.grants[previous]
                } else {
                    store.lock(previous)
                }
            }
            if securing[previous] != nil || overlay.isShowingOverlay(for: previous) {
                let sheetIsProtected = authInFlight.contains(previous) && promptBudget.isWithinCancelGrace(previous)
                if !sheetIsProtected {
                    cancelSecuring(previous)
                    awaitingManualUnlock.remove(previous)
                }
                visibility.stopKeeping(previous)
                overlay.unpinCover(for: previous)
            }
        }
        lastFrontmostProtected = config.protectedApp(for: bundleID)?.isEnabled == true ? bundleID : nil
    }

    private func shouldRelock(_ app: ProtectedApp, settings: AppSettings) -> Bool {
        settings.requireEveryLaunch || app
            .effectiveRelockPolicy(default: settings.defaultRelockPolicy) == .afterSwitchingAway
    }
}
