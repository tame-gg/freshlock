//
//  LockCoordinator.swift
//  FreshLock
//
//  Lock-state lifecycle (security-critical):
//
//    Identity: bundle identifier is the persistent key for protection membership,
//    overlays, and unlock grants. PID is only a session token for "this launch".
//
//    launch/activate → no valid grant for *this PID* → overlay + Touch ID
//    auth success    → grantUnlock(sessionPID: livePID)
//    process exits   → revokeDeadSessions / terminate handler → grant cleared
//    next launch     → new PID → no grant → auth required again
//
//  `UnlockStateStore.revokeDeadSessions` is the authority: if the authenticated
//  process is not among the live PIDs for that bundle, the app is locked.
//  Workspace notifications are a fast path; the poll guarantees correctness
//  when notifications are missed.
//

import AppKit
import Combine
import Foundation
import FreshLockCore

@MainActor
final class LockCoordinator {
    let monitor: AppMonitorServiceProtocol
    let auth: AuthenticationServiceProtocol
    let overlay: OverlayServiceProtocol
    let accessibility: AccessibilityServiceProtocol
    let store: UnlockStateStore
    let configProvider: () -> Configuration

    private var cancellables = Set<AnyCancellable>()
    var failureCounts: [String: Int] = [:]
    private var lastFrontmostProtected: String?
    var authInFlight: Set<String> = []
    /// Track the whole sequence, including the waits before LA starts.
    var securing: [String: Task<Void, Never>] = [:]
    var bulkUnlock: Task<Void, Never>?
    var closing: [String: Task<Void, Never>] = [:]
    /// Bundle IDs where the user cancelled the LA sheet; keep the overlay up
    /// without auto-reprompting until they tap Unlock or Quit.
    var awaitingManualUnlock: Set<String> = []
    /// Which Touch ID sheet is up, and how many automatic ones this app has had
    /// recently. The backstop that makes a prompt storm impossible.
    var promptBudget = AuthPromptBudget()
    /// Keeps secured apps out of the hidden state - a hidden app has no windows
    /// to cover.
    lazy var visibility = AppVisibilityKeeper { [weak self] bundleID in
        self?.runningApp(for: bundleID)
    }

    private var processPollTimer: Timer?

    /// Liveness poll cadence. Workspace launch/activate/terminate notifications
    /// are the fast path; this only has to catch what they miss, so it runs at a
    /// power-friendly interval and stops entirely when nothing is at stake.
    private static let processPollInterval: TimeInterval = 1.5

    init(
        monitor: AppMonitorServiceProtocol,
        auth: AuthenticationServiceProtocol,
        overlay: OverlayServiceProtocol,
        accessibility: AccessibilityServiceProtocol,
        store: UnlockStateStore,
        configProvider: @escaping () -> Configuration
    ) {
        self.monitor = monitor
        self.auth = auth
        self.overlay = overlay
        self.accessibility = accessibility
        self.store = store
        self.configProvider = configProvider
    }

    func start() {
        monitor.events
            .sink { [weak self] event in self?.handle(event) }
            .store(in: &cancellables)
        monitor.start()
        reconcileDeadSessions()
        if !accessibility.isTrusted {
            Log.accessibility.notice("Accessibility not trusted — overlay uses CGWindowList fallback")
        }
        Log.lifecycle.info("Lock coordinator started")
    }

    /// Tear down every recurring source this coordinator owns.
    ///
    /// Without this the liveness poll outlived `LockEngine.stop()`, so a helper
    /// that had stood down for the GUI kept polling for the rest of the session.
    func stop() {
        cancellables.removeAll()
        stopProcessPolling()
        visibility.stopAll()
        cancelPendingUnlocks()
        closing.values.forEach { $0.cancel() }
        closing.removeAll()
        failureCounts.removeAll()
        lastFrontmostProtected = nil
        store.lockAll()
        authInFlight.removeAll()
        awaitingManualUnlock.removeAll()
        promptBudget.reset()
        Log.lifecycle.info("Lock coordinator stopped")
    }

    // MARK: - Dead-session reconciliation (root of quit→reauth)

    func startProcessPolling() {
        guard processPollTimer == nil else { return }
        let timer = Timer.scheduledTimer(
            withTimeInterval: Self.processPollInterval, repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconcileDeadSessions() }
        }
        // Generous tolerance lets the OS coalesce this with other wakeups.
        timer.tolerance = Self.processPollInterval * 0.5
        processPollTimer = timer
    }

    private func stopProcessPolling() {
        processPollTimer?.invalidate()
        processPollTimer = nil
    }

    /// Run the liveness poll only when something is actually at stake. With no
    /// protected app running and no lock UI in flight there is nothing for the
    /// poll to discover, and workspace notifications will restart it.
    private func updateProcessPolling(liveByBundle: [String: Set<pid_t>]) {
        let needed = !liveByBundle.isEmpty
            || !store.grants.isEmpty
            || !securing.isEmpty
            || !authInFlight.isEmpty
            || !awaitingManualUnlock.isEmpty
            || !closing.isEmpty
        if needed {
            startProcessPolling()
        } else {
            stopProcessPolling()
        }
    }

    /// Drop grants whose session PID is gone, then secure any frontmost locked app.
    func reconcileDeadSessions() {
        reconcileDeadSessions(config: configProvider())
    }

    private func reconcileDeadSessions(config: Configuration) {
        let liveByBundle = ProtectedAppProcess.livePIDSets(
            forBundleIDs: config.enabledProtectedApps.map(\.bundleIdentifier)
        )
        let front = NSWorkspace.shared.frontmostApplication
        reconcile(
            config: config,
            liveByBundle: liveByBundle,
            frontID: front?.bundleIdentifier,
            frontPID: front?.processIdentifier
        )
    }

    func reconcile(
        config: Configuration,
        liveByBundle: [String: Set<pid_t>],
        frontID: String?,
        frontPID: pid_t?
    ) {
        defer { updateProcessPolling(liveByBundle: liveByBundle) }

        let revoked = store.revokeDeadSessions(livePIDsByBundle: liveByBundle)
        for bundleID in revoked {
            tearDownSessionUI(for: bundleID)
            Log.lifecycle.info("Revoked dead unlock session for \(bundleID, privacy: .public)")
        }

        // A locked app may never have had a grant. Clean up its panels and
        // tasks too, including when protection is disabled in Settings.
        for (bundleID, pid) in overlay.pidByBundleID where liveByBundle[bundleID]?.contains(pid) != true {
            tearDownSessionUI(for: bundleID)
        }
        for bundleID in Set(securing.keys).union(awaitingManualUnlock) where liveByBundle[bundleID] == nil {
            tearDownSessionUI(for: bundleID)
        }

        // An installed overlay can be ordered out behind another app. Treating
        // it as frontmost caused the poll to re-activate background apps.
        guard let bundleID = frontID, let frontPID,
              let livePIDs = liveByBundle[bundleID], livePIDs.contains(frontPID),
              let app = config.protectedApp(for: bundleID), app.isEnabled,
              !store.isUnlockedWhileAlive(bundleID, livePIDs: livePIDs)
        else { return }
        enforceSwitchAway(newFrontmost: bundleID, config: config)
        beginSecuring(app, config: config, pid: frontPID)
    }

    func livePID(for bundleID: String) -> pid_t? {
        ProtectedAppProcess.pid(forBundleID: bundleID)
    }

    func runningApp(for bundleID: String) -> NSRunningApplication? {
        ProtectedAppProcess.running(bundleID: bundleID)
    }

    func cancelSecuring(_ bundleID: String) {
        securing.removeValue(forKey: bundleID)?.cancel()
        if authInFlight.remove(bundleID) != nil {
            auth.cancel()
        }
        promptBudget.clearPresented(for: bundleID)
    }

    func cancelBulkUnlock() {
        if let bulkUnlock {
            bulkUnlock.cancel()
            self.bulkUnlock = nil
            auth.cancel()
        }
    }

    func cancelPendingUnlocks() {
        cancelBulkUnlock()
        for bundleID in Array(securing.keys) {
            cancelSecuring(bundleID)
        }
    }

    private func tearDownSessionUI(for bundleID: String) {
        cancelSecuring(bundleID)
        closing.removeValue(forKey: bundleID)?.cancel()
        failureCounts[bundleID] = nil
        awaitingManualUnlock.remove(bundleID)
        promptBudget.clearHistory(for: bundleID)
        visibility.stopKeeping(bundleID)
        overlay.dismissOverlay(for: bundleID)
    }

    // MARK: - Events

    private func handle(_ event: AppLifecycleEvent) {
        let config = configProvider()
        reconcileDeadSessions(config: config)
        switch event {
        case let .launched(bundleID, pid):
            handleLaunch(bundleID: bundleID, pid: pid, config: config)
        case let .activated(bundleID, pid):
            handleActivation(bundleID: bundleID, pid: pid, config: config)
        case let .terminated(bundleID, pid):
            if config.protectedApp(for: bundleID)?.isEnabled == true {
                handleTermination(bundleID: bundleID, pid: pid)
            }
        }
    }

    private func handleLaunch(bundleID: String, pid: pid_t, config: Configuration) {
        guard !FreshLockIdentity.transientFrontmostBundleIDs.contains(bundleID) else { return }
        // A new launch must never inherit an old grant, delayed quit, or
        // overlay that still follows the previous process's windows.
        guard let app = config.protectedApp(for: bundleID), app.isEnabled else { return }
        store.lock(bundleID)
        tearDownSessionUI(for: bundleID)
        enforceSwitchAway(newFrontmost: bundleID, config: config)
        Log.lifecycle.info("Launch \(bundleID, privacy: .public) pid \(pid) - requiring auth")
        beginSecuring(app, config: config, pid: pid)
    }

    private func handleActivation(bundleID: String, pid: pid_t, config: Configuration) {
        guard !FreshLockIdentity.transientFrontmostBundleIDs.contains(bundleID) else { return }
        guard closing[bundleID] == nil else { return }
        enforceSwitchAway(newFrontmost: bundleID, config: config)
        guard let app = config.protectedApp(for: bundleID), app.isEnabled else { return }
        beginSecuring(app, config: config, pid: pid)
    }

    private func handleTermination(bundleID: String, pid: pid_t) {
        // Only clear the grant if it was bound to the process that just died
        // (another instance of the same bundle may still be alive).
        let ended = ProtectedAppProcess.allPIDs(forBundleID: bundleID).isEmpty
        if ended || store.grants[bundleID]?.sessionPID == pid {
            store.lock(bundleID)
        }
        if ended {
            tearDownSessionUI(for: bundleID)
        }
        Log.lifecycle.info("Terminated \(bundleID, privacy: .public) pid \(pid) - session checked")
    }
}

// MARK: - Switch-away / securing

@MainActor
extension LockCoordinator {
    private func enforceSwitchAway(newFrontmost bundleID: String, config: Configuration) {
        if FreshLockIdentity.transientFrontmostBundleIDs.contains(bundleID) {
            return
        }

        if let previous = lastFrontmostProtected, previous != bundleID,
           let prevApp = config.protectedApp(for: previous)
        {
            let policy = prevApp.effectiveRelockPolicy(default: config.settings.defaultRelockPolicy)
            // Grace period softens focus flicker: skip switch-away relock briefly
            // after a successful unlock so apps that resign/regain focus don't
            // immediately re-prompt. `requireEveryLaunch` is paranoid mode:
            // always relock on switch-away (same as `.afterSwitchingAway`).
            let relockOnSwitchAway =
                config.settings.requireEveryLaunch
                    || {
                        if case .afterSwitchingAway = policy {
                            return true
                        }
                        return false
                    }()
            if relockOnSwitchAway, !isWithinGracePeriod(previous, config: config) {
                store.lock(previous)
            }
            if securing[previous] != nil || overlay.isShowingOverlay(for: previous) {
                // A sheet raised moments ago is almost certainly being torn down
                // by the focus bounce that raising it caused, not by the user
                // switching apps. Leave it alone; they are reaching for it.
                let sheetIsProtected = authInFlight.contains(previous)
                    && promptBudget.isWithinCancelGrace(previous)
                if !sheetIsProtected {
                    cancelSecuring(previous)
                    awaitingManualUnlock.remove(previous)
                }
                visibility.stopKeeping(previous)
                // Unpin rather than dismiss. Tearing the overlay down here left
                // a still-locked app permanently uncovered: any focus bounce
                // during the launch→auth handoff destroyed the cover, and the
                // in-flight guard in `beginSecuring` then refused to rebuild it.
                // Unpinned panels order out on their own while another app is
                // frontmost and come straight back when the user returns.
                overlay.unpinCover(for: previous)
            }
        }

        if let app = config.protectedApp(for: bundleID), app.isEnabled {
            lastFrontmostProtected = bundleID
        } else if !FreshLockIdentity.transientFrontmostBundleIDs.contains(bundleID) {
            lastFrontmostProtected = nil
        }
    }

    // MARK: - Secure + auth

    private func clearSecuringUI(for bundleID: String, lock: Bool = true) {
        if lock {
            store.lock(bundleID)
        }
        awaitingManualUnlock.remove(bundleID)
        overlay.dismissOverlay(for: bundleID)
        visibility.stopKeeping(bundleID)
    }

    func beginSecuring(_ app: ProtectedApp, config: Configuration, pid: pid_t) {
        let bundleID = app.bundleIdentifier
        let policy = app.effectiveRelockPolicy(default: config.settings.defaultRelockPolicy)
        let livePIDs = ProtectedAppProcess.allPIDs(forBundleID: bundleID)

        // A live grant always wins. Never wipe it here - that made
        // `requireEveryLaunch` destroy the grant on the success→activate path
        // and immediately re-prompt. Paranoid mode relocks on switch-away only.
        if policy.grantsLastingUnlock,
           store.isUnlocked(bundleID, pid: pid)
           || store.isUnlockedWhileAlive(bundleID, livePIDs: livePIDs)
        {
            Log.lifecycle.debug("Skip securing \(bundleID, privacy: .public) - live unlock grant")
            return
        }

        guard closing[bundleID] == nil else { return }

        if awaitingManualUnlock.contains(bundleID) {
            overlay.pinCover(for: bundleID)
            visibility.startKeeping(bundleID)
            return
        }

        if securing[bundleID] != nil {
            overlay.pinCover(for: bundleID)
            visibility.startKeeping(bundleID)
            return
        }

        store.lock(bundleID)
        // Securing is exactly the state the liveness poll must cover; the next
        // reconcile tick stands it back down if it turns out to be unnecessary.
        startProcessPolling()
        Log.lifecycle.info("Securing \(bundleID, privacy: .public) pid \(pid)")
        securing[bundleID] = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await secureAndAuthenticate(app: app, config: config)
            if !Task.isCancelled {
                securing[bundleID] = nil
            }
        }
    }

    private func secureAndAuthenticate(app: ProtectedApp, config: Configuration) async {
        let bundleID = app.bundleIdentifier
        visibility.startKeeping(bundleID)
        visibility.reveal(bundleID, activate: true)
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(50))

        guard !Task.isCancelled else { return }
        guard let currentPID = livePID(for: bundleID) else {
            clearSecuringUI(for: bundleID)
            return
        }

        let livePIDs = ProtectedAppProcess.allPIDs(forBundleID: bundleID)
        if store.isUnlocked(bundleID, pid: currentPID)
            || store.isUnlockedWhileAlive(bundleID, livePIDs: livePIDs)
        {
            clearSecuringUI(for: bundleID, lock: false)
            return
        }

        presentOverlay(for: app, config: config, pid: currentPID)

        if config.settings.notifyOnProtectedLaunch {
            NotificationPresenter.shared.notifyProtectedLaunch(appName: app.name)
        }

        _ = await overlay.waitUntilCovering(for: bundleID, timeout: .milliseconds(900))
        guard !Task.isCancelled else { return }
        visibility.unhide(bundleID)
        try? await Task.sleep(for: .milliseconds(80))

        guard !Task.isCancelled, closing[bundleID] == nil else { return }
        guard livePID(for: bundleID) != nil else {
            clearSecuringUI(for: bundleID)
            return
        }
        let liveNow = ProtectedAppProcess.allPIDs(forBundleID: bundleID)
        if store.isUnlocked(bundleID, pid: currentPID)
            || store.isUnlockedWhileAlive(bundleID, livePIDs: liveNow)
        {
            clearSecuringUI(for: bundleID, lock: false)
            return
        }

        // Auto-prompt off: leave the overlay up and wait for Unlock / Quit.
        // `awaitingManualUnlock` keeps the poll from re-entering this path.
        if !config.settings.automaticallyPromptAuthentication || bulkUnlock != nil {
            awaitingManualUnlock.insert(bundleID)
            Log.lifecycle.info(
                "Auto-auth skipped for \(bundleID, privacy: .public) - awaiting Unlock"
            )
            return
        }

        await authenticate(app: app, pid: currentPID)
    }

    /// Raise the lock cover for `app`, wired to Unlock and Quit.
    func presentOverlay(for app: ProtectedApp, config: Configuration, pid: pid_t) {
        let bundleID = app.bundleIdentifier
        let running = runningApp(for: bundleID)
        overlay.showOverlay(
            OverlayRequest(
                bundleID: bundleID,
                pid: pid,
                appName: app.name,
                icon: running?.icon ?? NSWorkspace.shared.icon(forFile: app.path),
                method: auth.availableMethod(),
                style: config.settings.overlayStyle,
                onUnlock: { [weak self] in
                    // Unlock always presents LA, even when auto-prompt is off or
                    // the automatic budget is spent - this is explicit intent.
                    self?.requestUnlock(for: bundleID)
                },
                onQuit: { [weak self] in self?.quitProtectedApp(app: app) }
            )
        )
        visibility.unhide(bundleID)
    }

    private func requestUnlock(for bundleID: String) {
        guard !authInFlight.contains(bundleID), closing[bundleID] == nil,
              bulkUnlock == nil, let pid = livePID(for: bundleID) else { return }
        let config = configProvider()
        guard let app = config.protectedApp(for: bundleID), app.isEnabled else { return }
        // A fast click may arrive while the automatic path waits for a panel.
        cancelSecuring(bundleID)
        awaitingManualUnlock.remove(bundleID)
        securing[bundleID] = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await authenticate(app: app, pid: pid, userInitiated: true)
            if !Task.isCancelled {
                securing[bundleID] = nil
            }
        }
    }

    // MARK: - Visibility / LA

    /// Put FreshLock in front so LocalAuthentication's sheet has a host, while
    /// making sure the protected app does not get hidden in the shuffle.
    func armHostForTouchID(preserving bundleID: String? = nil) async {
        NSApp.activate(ignoringOtherApps: true)
        if let bundleID {
            visibility.unhide(bundleID)
        }
        await Task.yield()
        guard !Task.isCancelled else { return }
        if let bundleID {
            visibility.unhide(bundleID)
        }
        try? await Task.sleep(for: .milliseconds(30))
        guard !Task.isCancelled else { return }
        if let bundleID {
            visibility.unhide(bundleID)
        }
    }

    /// Stop asking and leave the overlay up with its Unlock button.
    func fallBackToManualUnlock(_ bundleID: String, reason: String) {
        awaitingManualUnlock.insert(bundleID)
        overlay.pinCover(for: bundleID)
        visibility.startKeeping(bundleID)
        Log.lifecycle.notice(
            "Auto-auth paused for \(bundleID, privacy: .public) - \(reason, privacy: .public)"
        )
    }

    private func authenticate(
        app: ProtectedApp,
        pid: pid_t,
        userInitiated: Bool = false
    ) async {
        let bundleID = app.bundleIdentifier
        guard !authInFlight.contains(bundleID) else { return }

        if userInitiated {
            // The user pressed Unlock: honour it, and forget the earlier storm.
            promptBudget.clearHistory(for: bundleID)
        } else {
            // One system sheet at a time. A second request while another app's
            // sheet is up would cancel it out from under the user.
            if let presenting = promptBudget.presentingBundleID, presenting != bundleID {
                overlay.pinCover(for: bundleID)
                return
            }
            guard promptBudget.allowAutomaticPrompt(for: bundleID) else {
                fallBackToManualUnlock(bundleID, reason: "too many prompts, waiting for Unlock")
                return
            }
        }

        authInFlight.insert(bundleID)
        promptBudget.recordPresented(bundleID)
        defer {
            if !Task.isCancelled {
                authInFlight.remove(bundleID)
                promptBudget.clearPresented(for: bundleID)
            }
        }

        overlay.pinCover(for: bundleID)
        visibility.startKeeping(bundleID)
        await armHostForTouchID(preserving: bundleID)

        guard !Task.isCancelled else { return }
        let result = await auth.authenticate(reason: "unlock \(app.name)")
        guard !Task.isCancelled else { return }
        let latest = configProvider()
        guard let current = latest.protectedApp(for: bundleID), current.isEnabled else {
            clearSecuringUI(for: bundleID)
            return
        }
        resolve(result, for: current, config: latest, authenticatedPID: pid)
    }
}
