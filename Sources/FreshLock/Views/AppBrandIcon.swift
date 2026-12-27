//
//  AppBrandIcon.swift
//  FreshLock
//
//  Shows the bundled app icon so About / onboarding / chrome match the Dock mark.
//  Falls back to a quiet SF symbol when no app icon is available (e.g. bare `swift run`).
//

import AppKit
import SwiftUI

struct AppBrandIcon: View {
    var size: CGFloat = 64

    var body: some View {
        Group {
            if let nsImage = Self.resolvedIcon {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
            } else {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: size * 0.72))
                    .foregroundStyle(Theme.brand)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: size, height: size)
            }
        }
        .accessibilityHidden(true)
    }

    /// A bare SwiftPM executable has a generic system icon.
    private static let resolvedIcon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) }
}
