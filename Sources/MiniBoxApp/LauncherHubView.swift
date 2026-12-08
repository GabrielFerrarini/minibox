import MiniBoxCore
import SnapShotTool
import SwiftUI

struct LauncherHubView: View {
    let registry: MiniAppRegistry
    let onOpenSettings: () -> Void

    @Bindable private var snapShotStorage = SnapShotStorage.shared
    @State private var searchText = ""
    @State private var selectedCategory: MiniAppCategory? = nil
    @State private var hasScreenPermission = Permissions.hasScreenRecordingPermission

    private var filteredApps: [any MiniApp] {
        registry.apps.filter { app in
            if let selectedCategory, app.category != selectedCategory {
                return false
            }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !query.isEmpty else { return true }
            return app.name.lowercased().contains(query)
                || app.tagline.lowercased().contains(query)
                || app.category.rawValue.lowercased().contains(query)
        }
    }

    private let columns = [
        GridItem(.adaptive(minimum: 270, maximum: 380), spacing: 14)
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !hasScreenPermission {
                        permissionBanner
                    }

                    categoryBar

                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(filteredApps, id: \.id) { app in
                            miniAppCard(app)
                        }
                        if selectedCategory == nil {
                            futureSlotCard
                        }
                    }

                    if filteredApps.isEmpty {
                        emptyCategoryCard
                    }
                }
                .padding(20)
            }

            Divider()
            footer
        }
        .frame(minWidth: 660, minHeight: 460)
        .task {
            hasScreenPermission = await Permissions.checkScreenRecordingAccess()
            snapShotStorage.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                hasScreenPermission = await Permissions.checkScreenRecordingAccess()
                snapShotStorage.reload()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(MiniBoxTheme.accentGradient)
                    .frame(width: 38, height: 38)
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("MiniBox")
                    .font(.system(size: 17, weight: .bold))
                Text("\(registry.enabledApps.count) mini-app\(registry.enabledApps.count == 1 ? "" : "s") active • Always in your top Menu Bar")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                TextField("Search mini-apps…", text: $searchText)
                    .textFieldStyle(.plain)
                    .frame(width: 160)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.secondary.opacity(0.12))
            )

            Button {
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.secondary.opacity(0.12))
                    )
            }
            .buttonStyle(.plain)
            .help("MiniBox Settings (⌘,)")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var permissionBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 20))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Screen Recording Permission Needed for SnapShot")
                    .font(.system(size: 13, weight: .semibold))
                Text("Grant Screen Recording once in System Settings so SnapShot can capture your display.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Grant Access") {
                _ = Permissions.requestScreenRecordingPermission()
                Permissions.openScreenRecordingSettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button("Check") {
                Task {
                    hasScreenPermission = await Permissions.checkScreenRecordingAccess()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
                )
        )
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip(
                    title: "All (\(registry.apps.count))",
                    isSelected: selectedCategory == nil
                ) {
                    selectedCategory = nil
                }
                ForEach(MiniAppCategory.allCases) { category in
                    let count = registry.apps.filter { $0.category == category }.count
                    categoryChip(
                        title: count > 0 ? "\(category.rawValue) (\(count))" : category.rawValue,
                        isSelected: selectedCategory == category
                    ) {
                        selectedCategory = (selectedCategory == category) ? nil : category
                    }
                }
            }
        }
    }

    private func categoryChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.12))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var emptyCategoryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No mini-apps in \(selectedCategory?.rawValue ?? "this filter") yet")
                .font(.system(size: 14, weight: .semibold))
            Text("Want to add one? Scaffold it with ./scripts/new-miniapp.sh or ask your AI coding agent — MiniBox handles the menu bar, shortcut, hub card, and CI checks automatically.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Button("Show All Mini-Apps") {
                selectedCategory = nil
                searchText = ""
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
    }

    private func miniAppCard(_ app: any MiniApp) -> some View {
        let enabled = registry.isEnabled(app.id)
        let hotkey = registry.hotkey(for: app)
        let snapShotApp = app as? SnapShotMiniApp

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(app.accentColor.opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: app.symbolName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(app.accentColor)
                }

                Spacer()

                // Inline Global Shortcut Recorder right on the card!
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Shortcut")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    ShortcutRecorderView(
                        hotkey: hotkey,
                        defaultHotkey: app.defaultHotkey,
                        onChange: { newHotkey in
                            registry.setHotkey(newHotkey, for: app.id)
                        },
                        onReset: {
                            registry.resetHotkey(for: app.id)
                        }
                    )
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.system(size: 15, weight: .bold))
                    if !enabled {
                        Text("Disabled")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                    }
                }

                Text(app.tagline)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !app.additionalShortcuts.isEmpty {
                VStack(spacing: 6) {
                    ForEach(app.additionalShortcuts) { action in
                        HStack(spacing: 6) {
                            Image(systemName: action.symbolName)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .frame(width: 14)
                            Text(action.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            ShortcutRecorderView(
                                hotkey: registry.hotkey(for: action),
                                defaultHotkey: action.defaultHotkey,
                                onChange: { newHotkey in
                                    registry.setHotkey(newHotkey, for: action.id)
                                },
                                onReset: {
                                    registry.resetHotkey(for: action.id)
                                }
                            )
                        }
                    }
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Button {
                    registry.launch(app.id)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 11))
                        Text(snapShotApp != nil ? "Capture" : "Launch")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(app.accentColor)
                .disabled(!enabled)

                if let snapShotApp {
                    Button {
                        snapShotApp.openGallery()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "photo.stack")
                                .font(.system(size: 11))
                            Text("Gallery (\(snapShotStorage.items.count))")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        snapShotStorage.openFolderInFinder()
                    } label: {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 12))
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .help("Open Screenshots Folder in Finder (\(snapShotStorage.folderURL.path))")
                } else if app.menuActions.count > 1 {
                    Menu {
                        ForEach(app.menuActions) { action in
                            Button {
                                action.perform()
                            } label: {
                                Label(action.title, systemImage: action.symbolName)
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 28, height: 26)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
                )
        )
        .opacity(enabled ? 1.0 : 0.6)
    }

    private var futureSlotCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .foregroundStyle(.secondary.opacity(0.45))
                    .frame(width: 40, height: 40)
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            Text("Ready for More Mini-Apps")
                .font(.system(size: 14, weight: .semibold))

            Text("Conform to MiniApp and register in AppRegistration.swift — MiniBox wires the menu bar, hotkey, hub card, URL scheme, and settings tab automatically.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 5]))
                .foregroundStyle(.secondary.opacity(0.28))
        )
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("Screenshots saved in: \(snapShotStorage.folderURL.path)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button {
                pickScreenshotsFolder()
            } label: {
                Text("Change…")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.borderless)

            Button {
                snapShotStorage.openFolderInFinder()
            } label: {
                Label("Open in Finder", systemImage: "arrow.up.forward.square")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func pickScreenshotsFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = snapShotStorage.folderURL
        if panel.runModal() == .OK, let url = panel.url {
            snapShotStorage.setFolder(url)
        }
    }
}
