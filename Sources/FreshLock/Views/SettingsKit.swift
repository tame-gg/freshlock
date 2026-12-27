//
//  SettingsKit.swift
//  FreshLock
//

import SwiftUI

struct PageHeader: View {
    let symbol: String
    let title: String
    var subtitle: String?

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 26, weight: .bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 46, height: 46)
                .background(Theme.accent.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 26)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct SettingsPageBody<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                content
            }
            .padding(.horizontal, 26)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .toggleStyle(.switch)
    }
}

struct SettingsSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .padding(.leading, 2)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

struct SettingsFootnote: View {
    let text: LocalizedStringKey
    var isError = false

    var body: some View {
        Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle")
        }
        .font(.callout)
        .foregroundStyle(isError ? Color.red : Color.secondary)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.cardStroke, lineWidth: 1).allowsHitTesting(false))
    }
}

struct CardDivider: View {
    var body: some View {
        Divider().padding(.leading, SettingsRowMetrics.textInset)
    }
}

private enum SettingsRowMetrics {
    static let glyphColumn: CGFloat = 30
    static let spacing: CGFloat = 12
    static let horizontalPadding: CGFloat = 16
    static var textInset: CGFloat {
        horizontalPadding + glyphColumn + spacing
    }
}

struct SettingsRow<Control: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: SettingsRowMetrics.spacing) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: SettingsRowMetrics.glyphColumn, height: SettingsRowMetrics.glyphColumn)
                .background(Theme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .padding(.horizontal, SettingsRowMetrics.horizontalPadding)
        .padding(.vertical, 14)
    }
}

extension SettingsRow where Control == EmptyView {
    init(symbol: String, title: LocalizedStringKey, subtitle: LocalizedStringKey? = nil) {
        self.init(symbol: symbol, title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct SettingsSwitch: View {
    let symbol: String
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(symbol: symbol, title: title, subtitle: subtitle) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .accessibilityHint(Text(subtitle))
        }
    }
}

struct SettingsActionRow: View {
    let symbol: String
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            SettingsRow(symbol: symbol, title: title, subtitle: subtitle) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(hovering ? Theme.accent : Color.secondary)
            }
            .background(Theme.accent.opacity(hovering ? 0.07 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct CardContinuation<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, SettingsRowMetrics.textInset)
            .padding(.trailing, SettingsRowMetrics.horizontalPadding)
            .padding(.bottom, 16)
    }
}
