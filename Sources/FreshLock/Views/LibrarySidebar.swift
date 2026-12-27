import FreshLockCore
import FreshLockEngine
import SwiftUI

struct LibrarySidebar: View {
    @Binding var selection: SidebarItem
    let library: AppLibrary
    let policy: RelockPolicy
    @State private var trusted = AccessibilityPermission.isTrusted
    @State private var hover: SidebarItem?

    var body: some View {
        GeometryReader { geometry in
            sidebar(compact: geometry.size.height < 615)
        }
        .frame(width: Theme.sidebarWidth)
    }

    private func sidebar(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                AppBrandIcon(size: 36)
                Text("FreshLock").font(.system(size: 19, weight: .bold))
            }
            .padding(.leading, 6)
            .padding(.vertical, compact ? 6 : 14)
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 0 : 2) {
                    heading("Library")
                    row(.all, count: library.installed.count)
                    row(.protected, count: library.protected.count)
                    row(.favorites, count: library.favorites.count)
                    heading("Settings").padding(.top, compact ? 7 : 14)
                    ForEach(SettingsPane.allCases) { pane in row(.settings(pane)) }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .scrollBounceBehavior(.basedOnSize)
            footer(compact: compact).padding(.vertical, compact ? 8 : 14)
        }
        .padding(.horizontal, 14)
        .frame(width: Theme.sidebarWidth)
        .background(.thinMaterial, ignoresSafeAreaEdges: .all)
        .overlay(alignment: .trailing) { Theme.cardStroke.frame(width: 1).ignoresSafeArea() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AccessibilityPermission.isTrusted
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.leading, 10).padding(.bottom, 5)
    }

    private func row(_ item: SidebarItem, count: Int? = nil) -> some View {
        let selected = selection == item || (item == .all && isCategory)
        return Button {
            selection = item
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Theme.accent : .secondary)
                Text(item.title).font(.system(size: 14, weight: selected ? .semibold : .regular))
                Spacer()
                if let count {
                    Text("\(count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 11).frame(height: 36)
            .background(
                selected ? Theme.sidebarSelection : Color.primary.opacity(hover == item ? 0.05 : 0),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in hover = inside ? item : nil }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var isCategory: Bool {
        if case .category = selection {
            return true
        }
        return false
    }

    private func footer(compact: Bool) -> some View {
        Button {
            if trusted {
                selection = .settings(.locking)
            } else {
                AccessibilityPermission.openSystemSettings()
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                if !compact {
                    Image(systemName: trusted ? "touchid" : "exclamationmark.triangle.fill")
                        .font(.title2)
                        .padding(.bottom, 5)
                }
                Text(trusted ? "Auto Relock" : "Permission needed").font(.headline)
                Text(trusted ? policy.editorLabel : "Enable Accessibility ↗")
                    .font(.callout).foregroundStyle(.white.opacity(0.86))
            }
            .padding(compact ? 9 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background(alignment: .trailing) {
                Image(systemName: "touchid").resizable().scaledToFit().frame(width: 118)
                    .rotationEffect(.degrees(-26)).offset(x: 38, y: -12).foregroundStyle(.white.opacity(0.13))
            }
            .background(LinearGradient(
                colors: [Color(hex: 0x104442), Color(hex: 0x117A6C)],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            ))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}
