import FreshLockCore
import SwiftUI

struct AppRowView: View {
    @ObservedObject var viewModel: ProtectionViewModel
    let app: InstalledApp
    let grid: Bool
    let installed: Bool
    @State private var hovering = false

    private var isProtected: Bool {
        viewModel.isProtected(app.id)
    }

    private var isFavorite: Bool {
        viewModel.isFavorite(app.id)
    }

    private var showOptions: Binding<Bool> {
        Binding(get: { viewModel.optionsPresentedFor == app.id }, set: { value in
            if value {
                viewModel.optionsPresentedFor = app.id
            } else if viewModel.optionsPresentedFor == app.id {
                viewModel.optionsPresentedFor = nil
            }
        })
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
        Group {
            if grid {
                VStack(spacing: 7) {
                    icon
                    name
                    protection
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .overlay(alignment: .topLeading) { favorite.padding(6) }
                .overlay(alignment: .topTrailing) { options.padding(6) }
            } else {
                HStack(spacing: 12) {
                    icon
                    VStack(alignment: .leading, spacing: 3) {
                        name
                        Text(installed ? app.id : "Not found on this Mac")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                    favorite
                    options
                    protection
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .background(Theme.accent.opacity(isProtected ? 0.065 : 0), in: shape)
        .background(Theme.cardFill, in: shape)
        .overlay(shape.strokeBorder(isProtected || hovering ? Theme.accent.opacity(0.45) : Theme.cardStroke)
            .allowsHitTesting(false))
        .onHover { hovering = $0 }
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
    }

    private var name: some View {
        Text(app.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            .truncationMode(.middle).padding(.horizontal, grid ? 10 : 0)
            .help("\(app.name)\n\(app.id)")
    }

    @ViewBuilder private var icon: some View {
        let size: CGFloat = grid ? 60 : 40
        if installed {
            app.iconImage.resizable().frame(width: size, height: size).accessibilityHidden(true)
        } else {
            Image(systemName: "app.dashed").font(.largeTitle).foregroundStyle(.secondary)
                .frame(width: size, height: size).help("Not found on this Mac")
        }
    }

    private var protection: some View {
        Toggle(isOn: Binding(get: { isProtected }, set: { viewModel.setProtection($0, for: app) })) {
            Text(isProtected ? "Protected" : "Protect")
                .font(.callout.weight(.medium))
                .frame(width: 62, alignment: .leading)
                .foregroundStyle(isProtected ? Theme.accent : .secondary)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .fixedSize()
        .accessibilityLabel("Protect \(app.name)")
    }

    private var favorite: some View {
        Button { viewModel.toggleFavorite(for: app) } label: {
            Image(systemName: isFavorite ? "star.fill" : "star")
                .foregroundStyle(isFavorite ? Color.orange : .secondary)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .help(isFavorite ? "Remove from favorites" : "Add to favorites")
        .accessibilityLabel(isFavorite ? "Remove \(app.name) from favorites" : "Favorite \(app.name)")
    }

    private var options: some View {
        Button { showOptions.wrappedValue = true } label: {
            Image(systemName: "ellipsis").fontWeight(.bold).foregroundStyle(.secondary)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .help("App options")
        .accessibilityLabel("Options for \(app.name)")
        .popover(isPresented: showOptions) { AppOptionsPopover(viewModel: viewModel, app: app) }
    }
}

private struct AppOptionsPopover: View {
    @ObservedObject var viewModel: ProtectionViewModel
    let app: InstalledApp
    private var entry: ProtectedApp? {
        viewModel.protectedApp(for: app.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.title3.bold())
                Text(app.id).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Divider()
            Picker("Category", selection: Binding(
                get: { entry?.category ?? .other }, set: { viewModel.setCategory($0, for: app) }
            )) {
                ForEach(AppCategory.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            Picker("Auto Relock", selection: policyKind) {
                Text("Default (\(viewModel.defaultRelockPolicy.editorLabel))").tag(PolicyKind.useDefault)
                ForEach(PolicyKind.explicitCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            if policyKind.wrappedValue.needsMinutes {
                Stepper("After \(minutes.wrappedValue) min", value: minutes, in: 1 ... 240)
            }
            Toggle("Quit after repeated failures", isOn: terminateEnabled)
            if entry?.terminateAfterFailures != nil {
                Stepper("After \(terminateLimit.wrappedValue) attempts", value: terminateLimit, in: 1 ... 10)
            }
        }
        .frame(width: 300).padding(20)
    }

    private var policyKind: Binding<PolicyKind> {
        .init(
            get: { PolicyKind(from: entry?.relockPolicy) },
            set: { viewModel.setRelockPolicy($0.makePolicy(minutes: minutes.wrappedValue), for: app) }
        )
    }

    private var minutes: Binding<Int> {
        .init(
            get: { entry?.relockPolicy?.minutes ?? 5 },
            set: { viewModel.setRelockPolicy(PolicyKind(from: entry?.relockPolicy).makePolicy(minutes: $0), for: app) }
        )
    }

    private var terminateEnabled: Binding<Bool> {
        .init(
            get: { entry?.terminateAfterFailures != nil },
            set: { viewModel.setTerminateAfterFailures($0 ? 3 : nil, for: app) }
        )
    }

    private var terminateLimit: Binding<Int> {
        .init(
            get: { entry?.terminateAfterFailures ?? 3 },
            set: { viewModel.setTerminateAfterFailures($0, for: app) }
        )
    }
}
