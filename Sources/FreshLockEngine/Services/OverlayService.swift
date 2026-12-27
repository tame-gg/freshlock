// A foreground cover can float while the protected app owns focus. Background
// covers must instead sit directly above each real window in the WindowServer
// stack. That leaves unrelated windows in front of the blur.

import AppKit
import FreshLockCore
import SwiftUI

/// Inputs for presenting a lock overlay over a protected app.
struct OverlayRequest {
    let bundleID: String
    let pid: pid_t
    let appName: String
    let icon: NSImage
    let method: AuthMethod
    let style: OverlayStyle
    let onUnlock: () -> Void
    let onQuit: () -> Void
}

@MainActor
protocol OverlayServiceProtocol: AnyObject {
    var pidByBundleID: [String: pid_t] { get }
    func isShowingOverlay(for bundleID: String) -> Bool
    /// True when at least one overlay panel is ordered in for this app.
    func isCovering(for bundleID: String) -> Bool
    func showOverlay(_ request: OverlayRequest)
    /// Wait until the overlay is covering real windows, or `timeout` elapses.
    func waitUntilCovering(for bundleID: String, timeout: Duration) async -> Bool
    /// Keep covering even when the protected app is not yet frontmost (launch).
    func pinCover(for bundleID: String)
    /// End the launch/auth handoff. Background windows retain their own covers.
    func unpinCover(for bundleID: String)
    func dismissOverlay(for bundleID: String)
    func dismissAll()
}

/// A borderless, non-activating panel. It intercepts mouse events over the
/// covered app but deliberately does **not** take key focus — stealing focus
/// fights Apple's Touch ID sheet and prevents authentication from completing.
private final class OverlayPanel: NSPanel {
    var backgroundTarget: Int?
    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}

@MainActor
final class OverlayService: OverlayServiceProtocol {
    private let accessibility: AccessibilityServiceProtocol

    /// Cadence for the brief window right after an overlay is requested, while
    /// the protected app may not have created its windows yet. Covering fast
    /// here is security-critical.
    private static let settleInterval: TimeInterval = 0.1
    private static let settleDuration: TimeInterval = 1.5
    /// Steady-state backstop once the app has settled. With Accessibility
    /// trusted, AX notifications drive repositioning and this only catches what
    /// they miss; without it there are no events, so poll a little faster.
    private static let axBackstopInterval: TimeInterval = 1.0
    private static let unobservedBackstopInterval: TimeInterval = 0.5

    private var contentByBundleID: [String: LockOverlayView] = [:]
    private(set) var pidByBundleID: [String: pid_t] = [:]
    private var windowsByBundleID: [String: [OverlayPanel]] = [:]
    private var trackTimers: [String: Timer] = [:]
    private var settleDeadlines: [String: Date] = [:]
    /// Frontmost PID at the last placement, so the cover is only re-raised when
    /// the window stack could actually have changed underneath it.
    private var lastFrontmostPID: [String: pid_t] = [:]
    /// Bundle IDs that must stay covered through the launch→auth handoff, even
    /// when `frontmostApplication` has not yet caught up to the protected app.
    private var pinnedBundleIDs: Set<String> = []
    /// Last known window frames per bundle — used when the process momentarily
    /// has no enumerable windows, instead of blanketing every display (which
    /// covered FreshLock's own picker UI).
    private var lastFramesByBundleID: [String: [NSRect]] = [:]
    /// Change panel levels synchronously with the app switch
    /// itself. Waiting for the backstop timer left a cover on screen for up to a
    /// second after the user moved to another app.
    private var activationObserver: NSObjectProtocol?

    init(accessibility: AccessibilityServiceProtocol) {
        self.accessibility = accessibility
    }

    private func installActivationObserverIfNeeded() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for bundleID in self.contentByBundleID.keys {
                    self.placeOrUpdate(bundleID)
                }
            }
        }
    }

    private func removeActivationObserverIfIdle() {
        guard contentByBundleID.isEmpty, let activationObserver else { return }
        NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        self.activationObserver = nil
    }

    func isShowingOverlay(for bundleID: String) -> Bool {
        contentByBundleID[bundleID] != nil
    }

    func isCovering(for bundleID: String) -> Bool {
        guard let windows = windowsByBundleID[bundleID] else { return false }
        return windows.contains { $0.isVisible }
    }

    func showOverlay(_ request: OverlayRequest) {
        let bundleID = request.bundleID
        if contentByBundleID[bundleID] != nil {
            pinnedBundleIDs.insert(bundleID)
            updateWatchedPID(bundleID: bundleID, pid: request.pid)
            placeOrUpdate(bundleID)
            return
        }

        contentByBundleID[bundleID] = LockOverlayView(
            appName: request.appName,
            icon: Image(nsImage: request.icon),
            method: request.method,
            style: request.style,
            onUnlock: request.onUnlock,
            onQuit: request.onQuit
        )
        pidByBundleID[bundleID] = request.pid
        pinnedBundleIDs.insert(bundleID)
        installActivationObserverIfNeeded()

        placeOrUpdate(bundleID)
        startTracking(bundleID)
        startWatchingPID(bundleID: bundleID, pid: request.pid)
        Log.overlay.info("Overlay engaged for \(bundleID, privacy: .public)")
    }

    /// Restart AX watching when the live process for a bundle changes (relaunch).
    private func updateWatchedPID(bundleID: String, pid: pid_t) {
        guard pid > 0 else { return }
        let previous = pidByBundleID[bundleID]
        guard previous != pid else { return }
        if let previous {
            accessibility.stopWatching(pid: previous)
        }
        lastFramesByBundleID[bundleID] = nil
        pidByBundleID[bundleID] = pid
        startWatchingPID(bundleID: bundleID, pid: pid)
    }

    private func startWatchingPID(bundleID: String, pid: pid_t) {
        guard pid > 0 else { return }
        accessibility.startWatching(pid: pid) { [weak self] in
            self?.placeOrUpdate(bundleID)
        }
    }

    func waitUntilCovering(for bundleID: String, timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !Task.isCancelled, ContinuousClock.now < deadline {
            if isCovering(for: bundleID) {
                return true
            }
            placeOrUpdate(bundleID)
            if isCovering(for: bundleID) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
        return isCovering(for: bundleID)
    }

    func pinCover(for bundleID: String) {
        pinnedBundleIDs.insert(bundleID)
        placeOrUpdate(bundleID)
    }

    func unpinCover(for bundleID: String) {
        pinnedBundleIDs.remove(bundleID)
        placeOrUpdate(bundleID)
    }

    func dismissOverlay(for bundleID: String) {
        stopTracking(bundleID)
        lastFrontmostPID[bundleID] = nil
        if let pid = pidByBundleID[bundleID] {
            accessibility.stopWatching(pid: pid)
        }
        windowsByBundleID[bundleID]?.forEach { $0.orderOut(nil) }
        windowsByBundleID[bundleID] = nil
        contentByBundleID[bundleID] = nil
        pidByBundleID[bundleID] = nil
        lastFramesByBundleID[bundleID] = nil
        pinnedBundleIDs.remove(bundleID)
        removeActivationObserverIfIdle()
        Log.overlay.info("Overlay dismissed for \(bundleID, privacy: .public)")
    }

    func dismissAll() {
        for bundleID in Array(contentByBundleID.keys) {
            dismissOverlay(for: bundleID)
        }
    }

    // MARK: - Tracking

    private func placeOrUpdate(_ bundleID: String) {
        guard let content = contentByBundleID[bundleID], let pid = pidByBundleID[bundleID] else { return }

        let frontmost = NSWorkspace.shared.frontmostApplication
        var windows = windowsByBundleID[bundleID] ?? []
        let foreground = frontmost?.processIdentifier == pid
        let stack = foreground ? [] : Self.visibleWindows(pid: pid)
        let frames = foreground ? foregroundFrames(pid: pid, bundleID: bundleID) : stack.map(\.frame)

        guard !frames.isEmpty else {
            windows.forEach { $0.orderOut(nil) }
            lastFrontmostPID[bundleID] = nil
            return
        }

        // Only touch the window server when something actually moved. This runs
        // on a timer, and unconditional setFrame/orderFront churn was a large
        // share of idle CPU while an overlay was up.
        var changed = false
        if windows.count != frames.count {
            windows.forEach { $0.orderOut(nil) }
            windows = frames.map { Self.makeOverlayWindow(frame: $0, content: content) }
            windowsByBundleID[bundleID] = windows
            changed = true
        } else {
            for (window, frame) in zip(windows, frames) where window.frame != frame {
                window.setFrame(frame, display: true)
                changed = true
            }
        }

        if !foreground {
            lastFrontmostPID[bundleID] = nil
            for (panel, target) in zip(windows, stack) {
                placeBehindForeground(panel, target: target, content: content, pid: pid, bundleID: bundleID)
            }
            return
        }
        for panel in windows where panel.backgroundTarget != nil {
            panel.backgroundTarget = nil
            panel.level = .floating
            (panel.contentView as? NSHostingView<LockOverlayView>)?.rootView = content
            changed = true
        }

        // Re-raise when the stack could have shifted: geometry changed, a panel
        // is not on screen, or a different app came forward.
        let frontPID = frontmost?.processIdentifier
        if changed || lastFrontmostPID[bundleID] != frontPID || windows.contains(where: { !$0.isVisible }) {
            // Order front WITHOUT becoming key, so LocalAuthentication keeps focus.
            windows.forEach { $0.orderFrontRegardless() }
        }
        lastFrontmostPID[bundleID] = frontPID
    }

    private func foregroundFrames(pid: pid_t, bundleID: String) -> [NSRect] {
        var frames = framesForPID(pid)

        if !frames.isEmpty {
            lastFramesByBundleID[bundleID] = frames
        } else if pinnedBundleIDs.contains(bundleID) {
            // Prefer last known app frames over blanketing a display.
            frames = lastFramesByBundleID[bundleID] ?? []
        }

        // Last resort: the protected app owns the screen but exposes no
        // enumerable windows. That happens with no Accessibility trust, or when
        // its windows live on another Space (CGWindowList only reports the
        // active one). Leaving it uncovered means no protection at all, so cover
        // the displays — gated on the protected app actually being frontmost,
        // which is what previously made a blanket cover blank FreshLock's own UI.
        if frames.isEmpty {
            frames = NSScreen.screens.map(\.frame)
            Log.overlay.notice(
                "No window frames for \(bundleID, privacy: .public) — covering displays"
            )
        }

        return frames
    }

    private func framesForPID(_ pid: pid_t) -> [NSRect] {
        let axFrames = accessibility.windowFrames(pid: pid)
        if !axFrames.isEmpty {
            return axFrames
        }
        return Self.visibleWindows(pid: pid).map(\.frame)
    }

    private func startTracking(_ bundleID: String) {
        settleDeadlines[bundleID] = Date().addingTimeInterval(Self.settleDuration)
        scheduleTracking(bundleID, interval: Self.settleInterval)
    }

    private var backstopInterval: TimeInterval {
        accessibility.isTrusted ? Self.axBackstopInterval : Self.unobservedBackstopInterval
    }

    private func scheduleTracking(_ bundleID: String, interval: TimeInterval) {
        trackTimers[bundleID]?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated {
                self.trackingTick(bundleID, interval: interval)
            }
        }
        timer.tolerance = interval * 0.3
        trackTimers[bundleID] = timer
    }

    private func trackingTick(_ bundleID: String, interval: TimeInterval) {
        guard contentByBundleID[bundleID] != nil else {
            stopTracking(bundleID)
            return
        }
        placeOrUpdate(bundleID)

        // Once the app's windows have settled, drop to the backstop cadence and
        // let AX notifications carry subsequent moves/resizes.
        guard interval == Self.settleInterval else { return }
        if let deadline = settleDeadlines[bundleID], Date() >= deadline {
            settleDeadlines[bundleID] = nil
            scheduleTracking(bundleID, interval: backstopInterval)
        }
    }

    private func stopTracking(_ bundleID: String) {
        trackTimers[bundleID]?.invalidate()
        trackTimers[bundleID] = nil
        settleDeadlines[bundleID] = nil
    }

    private func placeBehindForeground(
        _ panel: OverlayPanel,
        target: WindowAnchor,
        content: LockOverlayView,
        pid: pid_t,
        bundleID: String
    ) {
        let reordering = panel.backgroundTarget != target.number
        if reordering {
            panel.backgroundTarget = target.number
            panel.level = .normal
            var privacyCover = content
            privacyCover.onReturn = {
                guard let app = NSRunningApplication(processIdentifier: pid),
                      app.bundleIdentifier == bundleID else { return }
                app.activate()
            }
            (panel.contentView as? NSHostingView<LockOverlayView>)?.rootView = privacyCover
        }
        // Recheck relative order even when geometry is unchanged. A window
        // can move up in the stack without moving a single pixel.
        if reordering || !panel.isVisible || target.above != panel.windowNumber {
            panel.order(.above, relativeTo: target.number)
        }
    }

    private static func visibleWindows(pid: pid_t) -> [WindowAnchor] {
        guard let height = NSScreen.screens.first?.frame.height,
              let rows = CGWindowListCopyWindowInfo(
                  [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
              ) as? [[String: Any]] else { return [] }
        return WindowAnchor.targets(in: rows, pid: pid, primaryHeight: height)
    }

    private static func makeOverlayWindow(frame: NSRect, content: LockOverlayView) -> OverlayPanel {
        let window = OverlayPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        window.contentView = hosting
        window.setFrame(frame, display: true)
        // Above ordinary app windows, below LocalAuthentication system UI.
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // Mouse is fine on the cover; never take keyboard / key status from LA.
        window.ignoresMouseEvents = false
        // Deliberately not `.canJoinAllSpaces`: the cover belongs to one app's
        // windows on one Space, and following the user to every Space put the
        // blur on top of unrelated desktops.
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        return window
    }
}
