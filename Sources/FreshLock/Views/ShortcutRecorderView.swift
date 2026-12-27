//
//  ShortcutRecorderView.swift
//  FreshLock
//

import AppKit
import FreshLockCore
import SwiftUI

/// Use a native button for keyboard focus, VoiceOver and the AppKit responder chain.
struct ShortcutRecorderView: NSViewRepresentable {
    @Binding var shortcut: GlobalShortcut?
    let label: String

    func makeNSView(context _: Context) -> RecorderButton {
        RecorderButton(frame: .zero)
    }

    func updateNSView(_ button: RecorderButton, context _: Context) {
        button.shortcut = shortcut
        button.setAccessibilityLabel("\(label) shortcut")
        button.onChange = { shortcut = $0 }
    }

    func sizeThatFits(_: ProposedViewSize, nsView _: RecorderButton, context _: Context) -> CGSize? {
        CGSize(width: 148, height: 30)
    }
}

final class RecorderButton: NSButton {
    var shortcut: GlobalShortcut? {
        didSet { refreshTitle() }
    }

    var onChange: ((GlobalShortcut?) -> Void)?

    private var isRecording = false {
        didSet { refreshTitle() }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        target = self
        action = #selector(toggleRecording)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        font = .systemFont(ofSize: 12, weight: .medium)
        refreshTitle()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    @objc private func toggleRecording() {
        guard window?.makeFirstResponder(self) == true else { return }
        isRecording.toggle()
    }

    private func refreshTitle() {
        title = isRecording ? "Type shortcut…" : (shortcut?.displayString ?? "Record shortcut")
        setAccessibilityValue(title)
    }

    /// A Command combination would otherwise reach the app menu before keyDown.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, window?.firstResponder === self, event.type == .keyDown else {
            return super.performKeyEquivalent(with: event)
        }
        keyDown(with: event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 {
            stopRecording()
        } else if [51, 117].contains(event.keyCode),
                  event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
        {
            stopRecording()
            onChange?(nil)
        } else if let captured = GlobalShortcut(event: event) {
            stopRecording()
            onChange?(captured)
        } else {
            NSSound.beep()
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        stopRecording()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        if let newWindow {
            center.addObserver(
                self,
                selector: #selector(stopRecording),
                name: NSWindow.didResignKeyNotification,
                object: newWindow
            )
        }
    }

    @objc private func stopRecording() {
        isRecording = false
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }
}
