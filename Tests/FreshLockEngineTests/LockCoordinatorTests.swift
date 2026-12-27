import Foundation
import FreshLockCore
import Testing
@testable import FreshLockEngine

@MainActor
struct LockCoordinatorTests {
    private let app = ProtectedApp(bundleIdentifier: "test.freshlock.session", name: "Test", path: "")
    private let overlay = RecordingOverlay()
    private let store = UnlockStateStore()

    private func coordinator() -> LockCoordinator {
        LockCoordinator(
            monitor: AppMonitorService(),
            auth: LocalAuthenticationService(),
            overlay: overlay,
            accessibility: AccessibilityService(),
            store: store,
            configProvider: { .empty }
        )
    }

    @Test func failureOnlySpendsOnePrompt() {
        let coordinator = coordinator()
        defer { coordinator.stop() }
        for index in 1 ... AuthPromptBudget.maxAutomaticPrompts {
            let allowed = coordinator.promptBudget.allowAutomaticPrompt(for: app.id)
            #expect(allowed)
            let failure: AuthError = index == 1 ? .systemCancel : .authenticationFailed
            coordinator.resolve(.failure(failure), for: app, config: .empty, authenticatedPID: 42)
            #expect(coordinator.awaitingManualUnlock
                .contains(app.id) == (index == AuthPromptBudget.maxAutomaticPrompts))
        }
    }

    @Test func nextSessionCancellationWaitsForExplicitUnlock() {
        let coordinator = coordinator()
        defer { coordinator.stop() }
        store.grantUnlock(app.id, scope: .untilSleep, sessionPID: 42)
        coordinator.reconcile(config: .empty, liveByBundle: [:], frontID: nil, frontPID: nil)
        #expect(!store.hasGrant(app.id))
        coordinator.resolve(.cancelled, for: app, config: .empty, authenticatedPID: 43)
        #expect(coordinator.awaitingManualUnlock.contains(app.id))
    }

    @Test func backgroundOverlayDoesNotStealFocus() {
        let coordinator = coordinator()
        defer { coordinator.stop() }
        overlay.pidByBundleID[app.id] = 42
        coordinator.reconcile(
            config: Configuration(protectedApps: [app]),
            liveByBundle: [app.id: [42]],
            frontID: "test.unrelated",
            frontPID: 43
        )
        #expect(coordinator.securing.isEmpty)
        #expect(overlay.pidByBundleID[app.id] == 42)
    }

    @Test func switchingToLibraryImmediatelyCoversEvenDuringGrace() {
        let coordinator = coordinator()
        defer { coordinator.stop() }
        let config = Configuration(protectedApps: [app])
        store.grantUnlock(app.id, scope: .untilSleep, sessionPID: 42)
        coordinator.reconcile(config: config, liveByBundle: [app.id: [42]], frontID: app.id, frontPID: 42)
        coordinator.reconcile(
            config: config, liveByBundle: [app.id: [42]], frontID: FreshLockIdentity.mainBundleID, frontPID: 43
        )
        #expect(store.hasGrant(app.id))
        #expect(overlay.pidByBundleID[app.id] == 42)
        #expect(coordinator.securing.isEmpty)
        coordinator.reconcile(config: config, liveByBundle: [app.id: [42]], frontID: app.id, frontPID: 42)
        #expect(overlay.pidByBundleID.isEmpty)
        #expect(coordinator.securing.isEmpty)
        #expect(store.hasGrant(app.id))
    }

    @Test func expiredGraceKeepsCoverUntilAuthentication() {
        let coordinator = coordinator()
        defer { coordinator.stop() }
        var config = Configuration(protectedApps: [app])
        store.grantUnlock(app.id, scope: .untilSleep, sessionPID: 42)
        coordinator.reconcile(config: config, liveByBundle: [app.id: [42]], frontID: app.id, frontPID: 42)
        coordinator.reconcile(config: config, liveByBundle: [app.id: [42]], frontID: "other", frontPID: 43)
        config.settings.gracePeriodSeconds = 0
        coordinator.reconcile(config: config, liveByBundle: [app.id: [42]], frontID: "other", frontPID: 43)
        #expect(!store.hasGrant(app.id))
        #expect(overlay.pidByBundleID[app.id] == 42)
        #expect(coordinator.securing.isEmpty)
        coordinator.reconcile(config: config, liveByBundle: [app.id: [42]], frontID: app.id, frontPID: 42)
        #expect(coordinator.securing[app.id] != nil)
    }

    @Test func switchAwayRespectsManualOnlyAndExplicitLock() {
        let coordinator = coordinator()
        defer { coordinator.stop() }
        var rule = app
        rule.relockPolicy = .manualOnly
        let config = Configuration(protectedApps: [rule])
        store.grantUnlock(app.id, scope: .untilLogout, sessionPID: 42)
        coordinator.reconcile(config: config, liveByBundle: [app.id: [42]], frontID: app.id, frontPID: 42)
        coordinator.reconcile(config: config, liveByBundle: [app.id: [42]], frontID: "other", frontPID: 43)
        #expect(overlay.pidByBundleID.isEmpty)
        store.lock(app.id)
        coordinator.reconcile(config: config, liveByBundle: [app.id: [42]], frontID: "other", frontPID: 43)
        #expect(overlay.pidByBundleID[app.id] == 42)
        #expect(coordinator.securing.isEmpty)
    }

    @Test func missedRelaunchReplacesStaleManualCover() {
        let coordinator = coordinator()
        defer { coordinator.stop() }
        overlay.pidByBundleID[app.id] = 42
        coordinator.awaitingManualUnlock.insert(app.id)
        coordinator.reconcile(
            config: Configuration(protectedApps: [app]),
            liveByBundle: [app.id: [43]],
            frontID: app.id,
            frontPID: 43
        )
        #expect(overlay.pidByBundleID.isEmpty)
        #expect(coordinator.awaitingManualUnlock.isEmpty)
        #expect(coordinator.securing[app.id] != nil)
    }

    @Test func disablingProtectionTearsDownEvenWithoutGrant() {
        let coordinator = coordinator()
        defer { coordinator.stop() }
        overlay.pidByBundleID[app.id] = 42
        coordinator.awaitingManualUnlock.insert(app.id)
        coordinator.reconcile(config: .empty, liveByBundle: [:], frontID: nil, frontPID: nil)
        #expect(overlay.pidByBundleID.isEmpty)
        #expect(coordinator.awaitingManualUnlock.isEmpty)
    }

    @Test func lockNowCancelsPendingWorkAndPreservesOtherSessions() throws {
        let coordinator = coordinator()
        defer { coordinator.stop() }
        coordinator.beginSecuring(app, config: .empty, pid: 42)
        let task = try #require(coordinator.securing[app.id])
        let bulk = Task<Void, Never> {}
        coordinator.bulkUnlock = bulk
        store.grantUnlock(app.id, scope: .untilLogout, sessionPID: 42)
        store.grantUnlock("test.other", scope: .untilSleep, sessionPID: 43)
        coordinator.lockNow(app.id)
        #expect(task.isCancelled)
        #expect(bulk.isCancelled)
        #expect(coordinator.securing[app.id] == nil)
        #expect(!store.hasGrant(app.id))
        #expect(store.hasGrant("test.other"))
    }

    @Test func stopCancelsPendingWorkAndRevokesGrants() async throws {
        let coordinator = coordinator()
        coordinator.beginSecuring(app, config: .empty, pid: 42)
        let task = try #require(coordinator.securing[app.id])
        store.grantUnlock(app.id, scope: .untilLogout, sessionPID: 42)
        coordinator.stop()
        await task.value
        #expect(task.isCancelled)
        #expect(coordinator.securing.isEmpty)
        #expect(store.grants.isEmpty)
    }
}

@MainActor
private final class RecordingOverlay: OverlayServiceProtocol {
    var pidByBundleID: [String: pid_t] = [:]
    func isShowingOverlay(for bundleID: String) -> Bool {
        pidByBundleID[bundleID] != nil
    }

    func isCovering(for _: String) -> Bool {
        false
    }

    func showOverlay(_ request: OverlayRequest) {
        pidByBundleID[request.bundleID] = request.pid
    }

    func waitUntilCovering(for _: String, timeout _: Duration) async -> Bool {
        false
    }

    func pinCover(for _: String) {}
    func unpinCover(for _: String) {}
    func dismissOverlay(for bundleID: String) {
        pidByBundleID[bundleID] = nil
    }

    func dismissAll() {
        pidByBundleID.removeAll()
    }
}
