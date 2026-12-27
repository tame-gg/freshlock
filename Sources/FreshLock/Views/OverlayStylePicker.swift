//
//  OverlayStylePicker.swift
//  FreshLock
//

import FreshLockCore
import SwiftUI

struct OverlayStylePicker: View {
    @Binding var selection: OverlayStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ForEach(OverlayStyle.allCases, id: \.self) { style in
                    tile(style)
                }
            }
            if reduceTransparency {
                Text("Reduce Transparency is on. Both styles use a solid background.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func tile(_ style: OverlayStyle) -> some View {
        let selected = selection == style
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button {
            selection = style
        } label: {
            VStack(spacing: 8) {
                preview(style)
                    .frame(height: 76)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 6) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Theme.accent : Color.secondary)
                    Text(style.displayName)
                        .font(.callout.weight(.medium))
                }
            }
            .padding(6)
            .padding(.bottom, 3)
            .background(Theme.accent.opacity(selected ? 0.07 : 0), in: shape)
            .overlay(shape.strokeBorder(selected ? Theme.accent : Theme.cardStroke, lineWidth: selected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.displayName)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Miniature lock prompt over a sample desktop, never live window content.
    private func preview(_ style: OverlayStyle) -> some View {
        ZStack {
            if style == .blur, !reduceTransparency {
                LinearGradient(
                    colors: [Color(hex: 0x163956), Color(hex: 0x26978B), Color(hex: 0xA7E6BF)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay {
                    Ellipse()
                        .fill(.white.opacity(0.32))
                        .offset(x: -36, y: 30)
                        .blur(radius: 12)
                }
            } else {
                Color(nsColor: .windowBackgroundColor)
            }
            VStack(spacing: 5) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.accent)
                Capsule().fill(.secondary.opacity(0.5)).frame(width: 34, height: 3)
                Capsule().fill(Theme.accent).frame(width: 22, height: 5)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.11), radius: 4, y: 2)
        }
    }
}
