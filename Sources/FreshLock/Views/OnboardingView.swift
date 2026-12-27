import AppKit
import FreshLockCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var viewModel: OnboardingViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.preferLiquidGlass) private var preferGlass

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 22) {
                    emblem
                    title
                    options
                        .frame(maxWidth: 400)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .id(viewModel.step)
            .transition(pageTransition)
            .clipped()
            footer
        }
        .background {
            RadialGradient(
                colors: [.mint.opacity(0.15), .clear],
                center: UnitPoint(x: 0.5, y: 0.24),
                startRadius: 0,
                endRadius: 290
            )
            .background(Theme.windowBackground)
            .ignoresSafeArea()
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: viewModel.step)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            viewModel.handleReactivation()
        }
        // Tie the poll to this page and window, including title-bar dismissal during replay.
        .task(id: viewModel.step) {
            while viewModel.step == .accessibility, !Task.isCancelled {
                viewModel.refreshAccessibilityStatus()
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
            }
        }
    }

    private var pageTransition: AnyTransition {
        guard !reduceMotion else { return .identity }
        let offset: CGFloat = viewModel.navigationDirection == .forward ? 18 : -18
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: offset)),
            removal: .opacity.combined(with: .offset(x: -offset))
        )
    }

    private var header: some View {
        HStack(spacing: 8) {
            AppBrandIcon(size: 28)
                .accessibilityHidden(true)
            Text("FreshLock").font(.headline)
            Spacer()
            let count = OnboardingViewModel.Step.allCases.count
            let current = viewModel.step.rawValue + 1
            HStack(spacing: 4) {
                ForEach(1 ... count, id: \.self) { index in
                    Capsule()
                        .fill(index <= current ? Theme.accent : Color.secondary.opacity(0.2))
                        .frame(width: 18, height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(current) of \(count)")
        }
        .padding(.horizontal, 26)
        .padding(.top, 10)
    }

    private var emblem: some View {
        let large = viewModel.step == .welcome || viewModel.isLastStep
        let size: CGFloat = large ? 110 : 82
        return ZStack {
            Circle().stroke(.mint.opacity(0.22), lineWidth: 1)
            Circle()
                .fill(.mint.opacity(0.12))
                .freshLockGlass(enabled: preferGlass, in: Circle())
                .padding(7)
            Circle()
                .fill(LinearGradient(
                    colors: [Color(hex: 0x30C8A6), Color(hex: 0x00726A)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .shadow(color: .teal.opacity(0.23), radius: 10, y: 5)
                .padding(14)
            Image(systemName: viewModel.step.symbol)
                .font(.system(size: large ? 45 : 27, weight: .medium))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var title: some View {
        VStack(spacing: 10) {
            Text(viewModel.step.heading)
                .font(.system(size: 28, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(viewModel.step.detail)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .lineSpacing(2)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 420)
        .multilineTextAlignment(.center)
    }

    @ViewBuilder private var options: some View {
        switch viewModel.step {
        case .welcome:
            panel {
                infoRow(
                    "lock.shield",
                    "FreshLock covers windows after an app opens. It can’t prevent the app from launching."
                )
                Divider()
                infoRow("touchid", "macOS handles authentication. FreshLock never sees your password.")
            }
        case .accessibility:
            accessibilityOptions
        case .launchAtLogin:
            panel {
                HStack {
                    Text("Launch at login").font(.headline)
                    Spacer()
                    Toggle("Launch at login", isOn: Binding(
                        get: { viewModel.launchAtLoginEnabled },
                        set: viewModel.setLaunchAtLogin
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                if let error = viewModel.loginItemError {
                    infoRow("exclamationmark.triangle", error)
                }
            }
        case .gracePeriod:
            panel {
                HStack(alignment: .firstTextBaseline) {
                    Text("Time after unlock").font(.headline)
                    Spacer()
                    GracePeriodEditor(seconds: Binding(
                        get: { viewModel.gracePeriodSeconds },
                        set: viewModel.setGracePeriodSeconds
                    ))
                }
                if let error = viewModel.gracePeriodError {
                    infoRow("exclamationmark.triangle", error)
                }
            }
        case .done:
            panel {
                infoRow(
                    viewModel.accessibilityTrusted ? "checkmark.circle" : "exclamationmark.triangle",
                    viewModel.accessibilityTrusted ? "Accessibility enabled" : "Accessibility required"
                )
                Divider()
                infoRow("power", viewModel.launchAtLoginEnabled ? "Launch at login enabled" : "Launch at login off")
            }
        }
    }

    private var accessibilityOptions: some View {
        panel {
            if viewModel.accessibilityTrusted {
                infoRow("checkmark.circle", "Accessibility is enabled for FreshLock.")
            } else {
                HStack {
                    infoRow("gearshape", "Turn on FreshLock under Privacy & Security → Accessibility, then come back.")
                    Button("Check Again", action: viewModel.refreshAccessibilityStatus)
                }
                Divider()
                DisclosureGroup("Already enabled?") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Check that the entry matches the copy running here.")
                        Text(viewModel.runningBundlePath)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                }
            }
        }
    }

    private func panel(@ViewBuilder content: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 12, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.cardFill, in: shape)
            .overlay(shape.strokeBorder(Theme.cardStroke))
    }

    private func infoRow(_ symbol: String, _ message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3.weight(.medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button(viewModel.isReplay ? "Close" : "Quit", action: viewModel.quit)
                .buttonStyle(.borderless)
            Spacer()
            if viewModel.canGoBack {
                Button("Back", action: viewModel.back)
            }
            Group {
                if viewModel.isLastStep {
                    Button(viewModel.accessibilityTrusted ? "Choose Apps" : "Review Access", action: viewModel.finish)
                } else if viewModel.step == .accessibility, !viewModel.canContinue {
                    Button("Open System Settings…", action: viewModel.requestAccessibility)
                } else {
                    Button(viewModel.step == .welcome ? "Get Started" : "Continue", action: viewModel.next)
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
    }
}

private extension OnboardingViewModel.Step {
    var heading: String {
        switch self {
        case .welcome: "Keep your apps private"
        case .accessibility: "Allow Accessibility"
        case .launchAtLogin: "Start with your Mac"
        case .gracePeriod: "Set a grace period"
        case .done: "Ready to choose your apps"
        }
    }

    var detail: String {
        switch self {
        case .welcome: "Choose which apps need Touch ID, Apple Watch, or your Mac password to unlock."
        case .accessibility: "FreshLock needs this permission to find and cover protected windows as they open."
        case .launchAtLogin: "Start protection automatically by running FreshLock’s helper each time you sign in."
        case .gracePeriod: "After unlocking, how long should you be able to switch away without locking the app again?"
        case .done: "Use the FreshLock menu bar icon to lock your apps or change your settings at any time."
        }
    }

    var symbol: String {
        switch self {
        case .welcome: "touchid"
        case .accessibility: "accessibility"
        case .launchAtLogin: "power"
        case .gracePeriod: "timer"
        case .done: "checkmark"
        }
    }
}
