//
//  AboutView.swift
//  FreshLock
//

import SwiftUI

struct AboutView: View {
    var embedded = false

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                AppBrandIcon(size: 96)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                Text("FreshLock")
                    .font(.system(size: 26, weight: .bold))
                Text("Version \(version)")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .textSelection(.enabled)
                Text("Protect your apps with Touch ID, Apple Watch, or your Mac password.")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 310)
                    .padding(.top, 8)
            }
            .padding(.vertical, 12)
            SettingsCard {
                projectLink("FreshLock website", symbol: "globe", url: "https://tame.gg/projects/freshlock")
                CardDivider()
                projectLink(
                    "Source code on GitHub",
                    symbol: "chevron.left.forwardslash.chevron.right",
                    url: "https://github.com/tame-gg/freshlock"
                )
            }
            Text("Made by Andrew and Kyle at tame.gg")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(embedded ? 0 : 22)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func projectLink(_ title: LocalizedStringKey, symbol: String, url: String) -> some View {
        if let destination = URL(string: url) {
            Link(destination: destination) {
                SettingsRow(symbol: symbol, title: title) {
                    Image(systemName: "arrow.up.right")
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
