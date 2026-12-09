import AppKit
import MiniBoxCore
import SnapShotTool
import SwiftUI

private enum HubDestination: Hashable {
    case tool(String)
    case screenshotsLibrary
}

struct LauncherHubView: View {
    let registry: MiniAppRegistry
    let onOpenSettings: () -> Void
    let onPopOutTool: (any MiniApp) -> Void

    @Bindable private var snapShotStorage = SnapShotStorage.shared
    @State private var selection: HubDestination = .tool("snapshot")
    @State private var hasScreenPermission = Permissions.hasScreenRecordingPermission
    @State private var hoveredShotID: String?
    @State private var thumbCache: [String: NSImage] = [:]

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 214)

            Rectangle()
                .fill(MiniBoxTheme.hairline)
                .frame(width: 1)

            detailStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(MiniBoxTheme.canvasBackground)
        }
        .frame(minWidth: 780, minHeight: 520)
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

    // MARK: - Translucent Native Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Brand header (clears native macOS traffic lights cleanly)
            HStack(spacing: 10) {
                MiniBoxLogoMark(size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text("MiniBox")
                        .font(.system(size: 14, weight: .bold))
                        .tracking(-0.3)
                    Text("Utility Suite")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.top, 38)
            .padding(.horizontal, 16)
            .padding(.bottom, 18)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // TOOLS Section
                    VStack(alignment: .leading, spacing: 4) {
                        sidebarSectionHeader("TOOLS")
                        ForEach(registry.apps, id: \.id) { app in
                            sidebarToolRow(app)
                        }
                    }

                    // LIBRARY Section
                    VStack(alignment: .leading, spacing: 4) {
                        sidebarSectionHeader("LIBRARY")
                        sidebarRow(
                            title: "Screenshots",
                            symbol: "photo.stack",
                            badge: snapShotStorage.items.isEmpty ? nil : "\(snapShotStorage.items.count)",
                            isSelected: selection == .screenshotsLibrary
                        ) {
                            selection = .screenshotsLibrary
                            snapShotStorage.reload()
                        }
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer(minLength: 8)

            Rectangle()
                .fill(MiniBoxTheme.hairline)
                .frame(height: 1)

            // Sidebar footer: permission indicator + Settings
            VStack(spacing: 6) {
                if !hasScreenPermission {
                    Button {
                        _ = Permissions.requestScreenRecordingPermission()
                        Permissions.openScreenRecordingSettings()
                    } label: {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(MiniBoxTheme.signalAmber)
                                .frame(width: 7, height: 7)
                            Text("Grant Screen Access")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(MiniBoxTheme.signalAmber.opacity(0.14))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    onOpenSettings()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("Preferences")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        KeycapPill("⌘,", compact: true)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(10)
        }
        .background(VisualEffectBlur(material: .sidebar, blendingMode: .behindWindow))
    }

    private func sidebarSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary.opacity(0.75))
            .padding(.horizontal, 10)
            .padding(.bottom, 2)
    }

    private func sidebarToolRow(_ app: any MiniApp) -> some View {
        let isSelected = selection == .tool(app.id)
        let hotkey = registry.hotkey(for: app)?.displayString
        return sidebarRow(
            title: app.name,
            symbol: app.symbolName,
            accentTint: isSelected ? MiniBoxTheme.vermilion : nil,
            keycap: hotkey,
            isSelected: isSelected
        ) {
            selection = .tool(app.id)
        }
    }

    private func sidebarRow(
        title: String,
        symbol: String,
        accentTint: Color? = nil,
        badge: String? = nil,
        keycap: String? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(accentTint ?? (isSelected ? MiniBoxTheme.vermilion : .secondary))
                    .frame(width: 18)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.84))

                Spacer(minLength: 4)

                if let badge {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                } else if let keycap {
                    Text(keycap)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary.opacity(0.8))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.085) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail Stage

    @ViewBuilder
    private var detailStage: some View {
        switch selection {
        case .screenshotsLibrary:
            if let snapShot = registry.app(withID: "snapshot") as? SnapShotMiniApp {
                SnapShotGalleryView(
                    storage: snapShotStorage,
                    embedded: true,
                    onNewCapture: {
                        snapShot.captureRegion()
                    },
                    onReannotate: { item in
                        snapShot.annotateExisting(item)
                    }
                )
            }
        case .tool(let id):
            if let snapShot = registry.app(withID: id) as? SnapShotMiniApp {
                snapShotStage(snapShot)
            } else if let app = registry.app(withID: id) {
                genericMiniAppStage(app)
            } else if let first = registry.apps.first as? SnapShotMiniApp {
                snapShotStage(first)
            }
        }
    }

    // MARK: - SnapShot Studio Stage

    private func snapShotStage(_ app: SnapShotMiniApp) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Header row
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(app.name)
                                    .font(.system(size: 22, weight: .bold))
                                    .tracking(-0.4)
                                Circle()
                                    .fill(hasScreenPermission ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                                    .frame(width: 7, height: 7)
                                    .help(hasScreenPermission ? "Screen Recording active" : "Screen Recording permission needed")
                            }
                            Text("Freeze any screen region, annotate live, and copy crisp Retina PNGs.")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        HStack(spacing: 8) {
                            Button {
                                app.captureFullScreen()
                            } label: {
                                Text("Full Screen")
                                    .font(.system(size: 12, weight: .medium))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(MiniBoxTheme.subtleFill)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
                                    )
                            }
                            .buttonStyle(.plain)

                            Button {
                                app.captureRegion()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "viewfinder")
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text("Capture")
                                        .font(.system(size: 12.5, weight: .semibold))
                                    if let hk = registry.hotkey(for: app)?.displayString {
                                        Text(hk)
                                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                    .fill(Color.white.opacity(0.20))
                                            )
                                    }
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                        .fill(MiniBoxTheme.accentGradient)
                                )
                                .shadow(color: MiniBoxTheme.vermilion.opacity(0.28), radius: 6, y: 2)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Recent Captures Filmstrip
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("RECENT CAPTURES")
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !snapShotStorage.items.isEmpty {
                                Button {
                                    selection = .screenshotsLibrary
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("All \(snapShotStorage.items.count)")
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 9.5, weight: .semibold))
                                    }
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if snapShotStorage.items.isEmpty {
                            emptyRecentFilmstrip(app)
                        } else {
                            recentFilmstripGrid(app)
                        }
                    }

                    // Precision Global Shortcuts Table
                    VStack(alignment: .leading, spacing: 10) {
                        Text("GLOBAL SHORTCUTS")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)

                        VStack(spacing: 0) {
                            shortcutTableRow(
                                title: "Capture Region & Annotate",
                                subtitle: "Freeze screen, drag corners, draw, hit Enter to copy",
                                symbol: "crop",
                                hotkey: registry.hotkey(for: app),
                                defaultHotkey: app.defaultHotkey,
                                onChange: { registry.setHotkey($0, for: app.id) },
                                onReset: { registry.resetHotkey(for: app.id) }
                            )

                            ForEach(app.additionalShortcuts) { action in
                                Rectangle()
                                    .fill(MiniBoxTheme.hairline)
                                    .frame(height: 1)
                                    .padding(.leading, 42)

                                shortcutTableRow(
                                    title: action.title,
                                    subtitle: action.id == SnapShotMiniApp.pasteLastActionID
                                        ? "Copies newest screenshot and pastes directly into active app"
                                        : "Opens your full screenshot history with search & re-annotate",
                                    symbol: action.symbolName,
                                    hotkey: registry.hotkey(for: action),
                                    defaultHotkey: action.defaultHotkey,
                                    onChange: { registry.setHotkey($0, for: action.id) },
                                    onReset: { registry.resetHotkey(for: action.id) }
                                )
                            }
                        }
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(MiniBoxTheme.subtleFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
                        )
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 32)
                .padding(.bottom, 22)
            }

            // Clean Storage Bar at bottom
            Rectangle()
                .fill(MiniBoxTheme.hairline)
                .frame(height: 1)

            HStack(spacing: 10) {
                Image(systemName: "folder")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Text(abbreviatedHomePath(snapShotStorage.folderURL.path))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Change…") {
                    pickScreenshotsFolder()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

                Button {
                    snapShotStorage.openFolderInFinder()
                } label: {
                    HStack(spacing: 4) {
                        Text("Open in Finder")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(MiniBoxTheme.subtleFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 10)
        }
    }

    private func emptyRecentFilmstrip(_ app: SnapShotMiniApp) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(MiniBoxTheme.subtleFill)
                    .frame(width: 44, height: 44)
                Image(systemName: "viewfinder")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("No screenshots captured yet")
                    .font(.system(size: 13, weight: .semibold))
                HStack(spacing: 5) {
                    Text("Press")
                        .foregroundStyle(.secondary)
                    KeycapPill(registry.hotkey(for: app)?.displayString ?? "⌘⇧X", compact: true)
                    Text("anywhere to take your first capture.")
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
            }
            Spacer()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(MiniBoxTheme.subtleFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
        )
    }

    private func recentFilmstripGrid(_ app: SnapShotMiniApp) -> some View {
        let recent = Array(snapShotStorage.items.prefix(4))
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: min(4, max(1, recent.count))),
            spacing: 10
        ) {
            ForEach(recent) { item in
                let hovering = hoveredShotID == item.id
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .topTrailing) {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.black.opacity(0.22))

                        if let img = thumbnail(for: item) {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 84, maxHeight: 84)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }

                        if hovering {
                            HStack(spacing: 4) {
                                miniOverlayIcon("doc.on.doc.fill", help: "Copy to Clipboard") {
                                    copyShot(item)
                                }
                                miniOverlayIcon("pencil", help: "Annotate Again") {
                                    app.annotateExisting(item)
                                }
                            }
                            .padding(5)
                            .transition(.opacity)
                        }
                    }
                    .frame(height: 84)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(hovering ? MiniBoxTheme.vermilion.opacity(0.8) : MiniBoxTheme.hairline, lineWidth: hovering ? 1.5 : 0.8)
                    )

                    HStack {
                        Text(item.dimensionsLabel)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(item.createdAt, style: .relative)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
                .onHover { isOver in
                    withAnimation(.easeInOut(duration: 0.12)) {
                        hoveredShotID = isOver ? item.id : (hoveredShotID == item.id ? nil : hoveredShotID)
                    }
                }
                .onTapGesture {
                    copyShot(item)
                }
                .contextMenu {
                    Button("Copy to Clipboard") { copyShot(item) }
                    Button("Annotate Again") { app.annotateExisting(item) }
                    Button("Reveal in Finder") { snapShotStorage.revealInFinder(item) }
                    Divider()
                    Button("Move to Trash", role: .destructive) { snapShotStorage.delete(item) }
                }
            }
        }
    }

    private func miniOverlayIcon(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.black.opacity(0.75)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func shortcutTableRow(
        title: String,
        subtitle: String,
        symbol: String,
        hotkey: HotkeyDescriptor?,
        defaultHotkey: HotkeyDescriptor?,
        onChange: @escaping (HotkeyDescriptor?) -> Void,
        onReset: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 10)

            ShortcutRecorderView(
                hotkey: hotkey,
                defaultHotkey: defaultHotkey,
                onChange: onChange,
                onReset: onReset
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - Generic Host Stage for Future Mini-Apps

    @ViewBuilder
    private func genericMiniAppStage(_ app: any MiniApp) -> some View {
        if let mainView = app.makeMainView() {
            VStack(spacing: 0) {
                HStack {
                    Text(app.name)
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button {
                        onPopOutTool(app)
                    } label: {
                        Label("Pop Out", systemImage: "macwindow.on.rectangle")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 20)
                .padding(.top, 26)
                .padding(.bottom, 10)

                Rectangle().fill(MiniBoxTheme.hairline).frame(height: 1)
                mainView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.name)
                            .font(.system(size: 22, weight: .bold))
                        Text(app.tagline)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Launch \(app.name)") {
                        registry.launch(app.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MiniBoxTheme.vermilion)
                }
                Spacer()
            }
            .padding(28)
        }
    }

    // MARK: - Helpers

    private func thumbnail(for item: SavedScreenshot) -> NSImage? {
        if let cached = thumbCache[item.id] {
            return cached
        }
        if let loaded = snapShotStorage.loadThumbnail(for: item, maxPixelSize: 360) {
            Task { @MainActor in
                thumbCache[item.id] = loaded
            }
            return loaded
        }
        return nil
    }

    private func copyShot(_ item: SavedScreenshot) {
        guard let cg = snapShotStorage.loadCGImage(for: item) else { return }
        ScreenCaptureService.copyToClipboard(cg)
        ToastHUD.shared.show(
            title: "Copied to Clipboard",
            subtitle: item.filename,
            symbolName: "doc.on.clipboard.fill",
            accent: MiniBoxTheme.signalGreen
        )
    }

    private func abbreviatedHomePath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func pickScreenshotsFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = snapShotStorage.folderURL
        if panel.runModal() == .OK, let url = panel.url {
            snapShotStorage.setFolder(url)
            thumbCache.removeAll()
        }
    }
}
