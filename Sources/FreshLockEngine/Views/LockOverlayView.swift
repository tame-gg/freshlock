//
//  LockOverlayView.swift
//  FreshLock
//
//  Lock overlay content: system blur or solid backdrop, unlock prompt. On
//  macOS 26+ the prompt panel can use Liquid Glass when the blur style is
//  selected; older systems keep NSVisualEffectView materials.
//  Cancelling LocalAuthentication returns here; Quit exits the protected app.
//

import FreshLockCore
import SwiftUI

struct LockOverlayView: View {
    let appName: String
    let icon: Image
    let method: AuthMethod
    let style: OverlayStyle
    /// Invoked when the user asks to authenticate (also triggered automatically).
    let onUnlock: () -> Void
    /// Invoked when the user explicitly quits the protected app from the overlay.
    let onQuit: () -> Void
    /// Corner radius matching the covered macOS window, so the overlay has the
    /// same rounded (continuous) corners rather than sharp rectangular ones.
    var cornerRadius: CGFloat = 10
    /// Background clicks bring the app forward without passing the click
    /// into its contents or invoking an obscured Unlock/Quit button.
    var onReturn: (() -> Void)?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color {
        colorScheme == .dark ? Color(red: 0.13, green: 0.77, blue: 0.66) : Color(red: 0, green: 0.45, blue: 0.41)
    }

    var body: some View {
        ZStack {
            backdrop
            if let onReturn {
                Button(action: onReturn) {
                    Image(systemName: "lock.fill")
                        .font(.title)
                        .padding(16)
                        .background(.regularMaterial, in: Circle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsWindowActivationEvents()
                .accessibilityLabel("Return to \(appName)")
            } else {
                // Small utility windows can be as little as 80 × 80. The cover must
                // fit their actual bounds, including both actions, at every size.
                ViewThatFits {
                    prompt
                    actions.padding(10)
                    compactActions
                }
                .tint(accent)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(appName) is locked")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    @ViewBuilder private var backdrop: some View {
        switch style {
        case .blur where !reduceTransparency:
            VisualEffectBlur(material: .fullScreenUI, blendingMode: .behindWindow)
        case .blur, .solid:
            Color(nsColor: .windowBackgroundColor)
        }
    }

    private var prompt: some View {
        VStack(spacing: 18) {
            icon.resizable()
                .frame(width: 90, height: 90)
                .shadow(color: .black.opacity(0.14), radius: 8, y: 5)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "lock.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(
                            LinearGradient(colors: [.teal, accent], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: Circle()
                        )
                        .overlay(Circle().stroke(.white.opacity(0.45)))
                }
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(appName)
                    .font(.system(size: 24, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 274)
                Text(instruction)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            actions.padding(.top, 6)
        }
        .padding(30)
        .modifier(OverlayPanelChrome(useGlass: style == .blur && !reduceTransparency))
        .padding(12)
    }

    private var instruction: String {
        switch method {
        case .touchID: "Use Touch ID to unlock"
        case .watch: "Use your Apple Watch to unlock"
        case .password: "Use your Mac password to unlock"
        case .unavailable: "Authentication unavailable"
        }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            quitButton
            unlockButton
        }
        .controlSize(.large)
    }

    private var compactActions: some View {
        VStack(spacing: 5) {
            unlockButton
            quitButton
        }
        .controlSize(.small)
        .labelStyle(.iconOnly)
    }

    private var unlockButton: some View {
        Button(action: onUnlock) {
            Label(method == .unavailable ? "Try Again" : "Unlock", systemImage: symbol)
                .padding(.horizontal, 7)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .accessibilityLabel("Unlock \(appName)")
        .accessibilityHint(instruction)
        .help("Unlock \(appName)")
    }

    private var quitButton: some View {
        Button(role: .destructive, action: onQuit) {
            Label("Quit", systemImage: "xmark")
                .padding(.horizontal, 7)
        }
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Quit \(appName)")
        .accessibilityHint("Closes the protected app")
        .help("Quit \(appName)")
    }

    private var symbol: String {
        switch method {
        case .touchID: "touchid"
        case .watch: "applewatch"
        case .password: "key.fill"
        case .unavailable: "arrow.clockwise"
        }
    }
}

/// Glass panel on macOS 26+ for blur overlays; material card otherwise.
private struct OverlayPanelChrome: ViewModifier {
    let useGlass: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), useGlass {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        } else if useGlass {
            content
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        } else {
            content
        }
    }
}

/// A SwiftUI wrapper around `NSVisualEffectView` for the blurred backdrop.
private struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context _: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context _: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
