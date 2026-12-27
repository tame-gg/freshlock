import AppKit
import FreshLockCore
import SwiftUI

extension InstalledApp {
    @MainActor private static let icons: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 256
        return cache
    }()

    @MainActor var iconImage: Image {
        let key = "\(path)|\(version ?? "")" as NSString
        if let cached = Self.icons.object(forKey: key) {
            return Image(nsImage: cached)
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        Self.icons.setObject(icon, forKey: key)
        return Image(nsImage: icon)
    }
}
