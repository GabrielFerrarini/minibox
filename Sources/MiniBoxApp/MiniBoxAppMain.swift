import AppKit
import MiniBoxCore
import SnapShotTool
import SwiftUI

@main
@MainActor
final class MiniBoxApplicationDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let registry = MiniAppRegistry()
    private let commandPalette = CommandPaletteController()
    private let settingsNavigation = SettingsNavigationModel()
    private var statusItem: NSStatusItem?
    private var hubWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var standaloneWindows: [String: NSWindow] = [:]

    // Retain action callbacks for dynamic NSMenuItems
    private var menuActionMap: [Int: @MainActor () -> Void] = [:]

    static func main() {
        let app = NSApplication.shared
        let delegate = MiniBoxApplicationDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppPreferences.registerDefaults()
        applyDockPolicy(showInDock: UserDefaults.standard.bool(forKey: AppPreferences.showInDockKey))
        setupMainMenuBar()

        registry.onOpenStandaloneWindow = { [weak self] app in
            self?.openStandaloneWindow(for: app)
        }
        registry.registerSystemShortcut(
            MiniAppShortcutAction(
                id: MiniAppRegistry.openHubActionID,
                title: "Open / Toggle MiniBox Hub",
                symbolName: "square.grid.2x2.fill",
                defaultHotkey: MiniAppRegistry.defaultOpenHubHotkey
            ) { [weak self] in
                self?.toggleHubWindow()
            }
        )
        registry.registerSystemShortcut(
            MiniAppShortcutAction(
                id: MiniBoxCommandSearch.openPaletteActionID,
                title: "Command Palette",
                symbolName: "magnifyingglass",
                defaultHotkey: .cmdShiftK
            ) { [weak self] in
                self?.toggleCommandPalette()
            }
        )
        AppRegistration.registerAll(into: registry)
        registerShellCommandSearchProviders()
        setupStatusItem()

        if UserDefaults.standard.bool(forKey: AppPreferences.openHubOnLaunchKey) {
            showHubWindow()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the top Menu Bar after closing Hub/Gallery/Settings windows.
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            _ = registry.handleURL(url)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showHubWindow()
        }
        return true
    }

    // MARK: - Top Menu Bar Status Item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.isVisible = true
        item.autosaveName = "com.tiago.minibox.statusitem"
        self.statusItem = item
        refreshStatusItemAppearance()

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func refreshStatusItemAppearance() {
        guard let button = statusItem?.button else { return }
        let showTitle = UserDefaults.standard.bool(forKey: AppPreferences.showMenuBarTitleKey)
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        let image = NSImage(
            systemSymbolName: "camera.viewfinder",
            accessibilityDescription: "MiniBox"
        )?.withSymbolConfiguration(config)
        image?.isTemplate = true
        button.image = image
        button.imagePosition = showTitle ? .imageLeading : .imageOnly
        button.title = showTitle ? " MiniBox" : ""
        button.toolTip = "MiniBox — Click for SnapShot, Gallery & Mini-Apps"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menuActionMap.removeAll()
        var nextTag = 100

        let headerItem = NSMenuItem(title: "MiniBox Suite", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        menu.addItem(.separator())

        for app in registry.enabledApps {
            let hotkey = registry.hotkey(for: app)
            let sectionTitle = hotkey.map { "\(app.name)  (\($0.displayString))" } ?? app.name
            let titleItem = NSMenuItem(title: sectionTitle, action: nil, keyEquivalent: "")
            titleItem.isEnabled = false
            menu.addItem(titleItem)

            let actions = app.menuActions
            if actions.isEmpty {
                let launchItem = NSMenuItem(
                    title: "Open \(app.name)",
                    action: #selector(handleDynamicMenuAction(_:)),
                    keyEquivalent: ""
                )
                launchItem.target = self
                launchItem.tag = nextTag
                launchItem.image = NSImage(systemSymbolName: app.symbolName, accessibilityDescription: nil)
                let appID = app.id
                menuActionMap[nextTag] = { [weak self] in self?.registry.launch(appID) }
                nextTag += 1
                menu.addItem(launchItem)
            } else {
                for (index, action) in actions.enumerated() {
                    let matchedShortcut: HotkeyDescriptor?
                    if index == 0 {
                        matchedShortcut = hotkey
                    } else if let extra = app.additionalShortcuts.first(where: { $0.id == action.id }) {
                        matchedShortcut = registry.hotkey(for: extra)
                    } else {
                        matchedShortcut = nil
                    }

                    let menuItem = NSMenuItem(
                        title: action.title,
                        action: #selector(handleDynamicMenuAction(_:)),
                        keyEquivalent: matchedShortcut?.keyEquivalent ?? ""
                    )
                    if let matchedShortcut {
                        menuItem.keyEquivalentModifierMask = matchedShortcut.modifierFlags
                    }
                    menuItem.target = self
                    menuItem.tag = nextTag
                    menuItem.image = NSImage(systemSymbolName: action.symbolName, accessibilityDescription: nil)
                    menuActionMap[nextTag] = action.perform
                    nextTag += 1
                    menu.addItem(menuItem)
                }
            }

            // Recent screenshots submenu for SnapShot directly in the top bar
            if app.id == "snapshot" {
                SnapShotStorage.shared.reload()
                let recent = Array(SnapShotStorage.shared.items.prefix(8))
                if !recent.isEmpty {
                    let recentMenuItem = NSMenuItem(title: "Recent Screenshots", action: nil, keyEquivalent: "")
                    recentMenuItem.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
                    let submenu = NSMenu(title: "Recent Screenshots")
                    for shot in recent {
                        let sub = NSMenuItem(
                            title: "\(shot.filename) (\(shot.dimensionsLabel))",
                            action: #selector(handleDynamicMenuAction(_:)),
                            keyEquivalent: ""
                        )
                        sub.target = self
                        sub.tag = nextTag
                        menuActionMap[nextTag] = {
                            if let cg = SnapShotStorage.shared.loadCGImage(for: shot) {
                                ScreenCaptureService.copyToClipboard(cg)
                                ToastHUD.shared.show(
                                    title: "Copied to Clipboard",
                                    subtitle: shot.filename,
                                    symbolName: "doc.on.clipboard.fill",
                                    accent: .green
                                )
                            }
                        }
                        nextTag += 1
                        submenu.addItem(sub)
                    }
                    recentMenuItem.submenu = submenu
                    menu.addItem(recentMenuItem)
                }
            }

            menu.addItem(.separator())
        }

        let paletteShortcut = registry.hotkey(
            forActionID: MiniBoxCommandSearch.openPaletteActionID,
            defaultHotkey: .cmdShiftK
        )
        let paletteItem = NSMenuItem(
            title: "Command Palette…",
            action: #selector(toggleCommandPalette),
            keyEquivalent: paletteShortcut?.keyEquivalent ?? ""
        )
        if let paletteShortcut {
            paletteItem.keyEquivalentModifierMask = paletteShortcut.modifierFlags
        }
        paletteItem.target = self
        paletteItem.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        menu.addItem(paletteItem)

        let hubShortcut = registry.hotkey(
            forActionID: MiniAppRegistry.openHubActionID,
            defaultHotkey: MiniAppRegistry.defaultOpenHubHotkey
        )
        let hubItem = NSMenuItem(
            title: "Open MiniBox Hub…",
            action: #selector(showHubWindow),
            keyEquivalent: hubShortcut?.keyEquivalent ?? ""
        )
        if let hubShortcut {
            hubItem.keyEquivalentModifierMask = hubShortcut.modifierFlags
        }
        hubItem.target = self
        hubItem.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        menu.addItem(hubItem)

        let shortcutsItem = NSMenuItem(title: "Change Shortcut & Settings…", action: #selector(showSettingsWindow), keyEquivalent: ",")
        shortcutsItem.target = self
        shortcutsItem.image = NSImage(systemSymbolName: "command.square", accessibilityDescription: nil)
        menu.addItem(shortcutsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit MiniBox", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func handleDynamicMenuAction(_ sender: NSMenuItem) {
        menuActionMap[sender.tag]?()
    }

    // MARK: - Command Palette & Search Providers

    @objc func toggleCommandPalette() {
        commandPalette.toggle()
    }

    private func registerShellCommandSearchProviders() {
        MiniBoxCommandSearch.shared.registerProvider(id: "minibox.shell.actions") { [weak self] query in
            guard let self else { return [] }
            var results: [MiniBoxSearchResult] = []

            // 1. Enabled mini-app primary actions + menu actions with live hotkeys
            for app in self.registry.enabledApps {
                let appID = app.id
                let primaryHotkey = self.registry.hotkey(for: app)?.displayString
                let primaryTitle = app.name
                let primarySubtitle = app.tagline

                if let score = MiniBoxCommandSearch.matchScore(
                    query: query,
                    title: primaryTitle,
                    subtitle: primarySubtitle,
                    extra: "\(app.id) \(app.category.rawValue) open launch"
                ) {
                    results.append(
                        MiniBoxSearchResult(
                            id: "action.app.\(appID)",
                            title: primaryTitle,
                            subtitle: primarySubtitle,
                            category: .action,
                            symbolName: app.symbolName,
                            accent: app.accentColor,
                            badge: primaryHotkey,
                            score: score + 10
                        ) { [weak self] in
                            self?.registry.launch(appID)
                        }
                    )
                }

                for (index, action) in app.menuActions.enumerated() {
                    let liveHotkey: String?
                    if index == 0 {
                        liveHotkey = primaryHotkey ?? action.shortcutHint
                    } else if let extra = app.additionalShortcuts.first(where: { $0.id == action.id }) {
                        liveHotkey = self.registry.hotkey(for: extra)?.displayString ?? action.shortcutHint
                    } else {
                        liveHotkey = action.shortcutHint
                    }

                    if let score = MiniBoxCommandSearch.matchScore(
                        query: query,
                        title: action.title,
                        subtitle: app.name,
                        extra: "\(app.id) \(app.tagline) \(action.id)"
                    ) {
                        results.append(
                            MiniBoxSearchResult(
                                id: "action.menu.\(appID).\(action.id)",
                                title: action.title,
                                subtitle: "\(app.name) · \(app.category.rawValue)",
                                category: .action,
                                symbolName: action.symbolName,
                                accent: app.accentColor,
                                badge: liveHotkey,
                                score: score + (index == 0 ? 4 : 0),
                                perform: action.perform
                            )
                        )
                    }
                }
            }

            // 2. Shell actions
            let hubHotkey = self.registry.hotkey(
                forActionID: MiniAppRegistry.openHubActionID,
                defaultHotkey: MiniAppRegistry.defaultOpenHubHotkey
            )?.displayString ?? "⌘⇧M"

            let hubTitle = "Open MiniBox Hub (\(hubHotkey))"
            if let score = MiniBoxCommandSearch.matchScore(
                query: query,
                title: hubTitle,
                subtitle: "Show or focus the MiniBox Hub window",
                extra: "hub home launcher dashboard window"
            ) {
                results.append(
                    MiniBoxSearchResult(
                        id: "action.shell.hub",
                        title: hubTitle,
                        subtitle: "Show or focus the MiniBox Hub window",
                        category: .action,
                        symbolName: "square.grid.2x2.fill",
                        accent: MiniBoxTheme.vermilion,
                        badge: hubHotkey,
                        score: score + 6
                    ) { [weak self] in
                        self?.showHubWindow()
                    }
                )
            }

            if let score = MiniBoxCommandSearch.matchScore(
                query: query,
                title: "Open MiniBox Settings",
                subtitle: "Configure shortcuts, installed mini-apps, and general preferences",
                extra: "preferences shortcuts hotkeys config"
            ) {
                results.append(
                    MiniBoxSearchResult(
                        id: "action.shell.settings",
                        title: "Open MiniBox Settings",
                        subtitle: "Configure shortcuts, installed mini-apps, and general preferences",
                        category: .action,
                        symbolName: "gearshape.fill",
                        accent: MiniBoxTheme.vermilion,
                        badge: "⌘,",
                        score: score + 4
                    ) { [weak self] in
                        self?.openSettingsWindow(pane: .shortcuts)
                    }
                )
            }

            if let score = MiniBoxCommandSearch.matchScore(
                query: query,
                title: "Configure AI Providers & Fallback",
                subtitle: "Manage shared cloud API keys and automatic Local → Cloud fallback",
                extra: "ai openai anthropic claude gemini openrouter splash ollama lm studio fallback key vault"
            ) {
                results.append(
                    MiniBoxSearchResult(
                        id: "action.shell.ai-providers",
                        title: "Configure AI Providers & Fallback",
                        subtitle: "Manage shared cloud API keys and automatic Local → Cloud fallback",
                        category: .action,
                        symbolName: "key.horizontal.fill",
                        accent: Color(red: 0.36, green: 0.44, blue: 0.96),
                        badge: "AI",
                        score: score + 4
                    ) { [weak self] in
                        self?.openSettingsWindow(pane: .aiProviders)
                    }
                )
            }

            return results
        }

        MiniBoxCommandSearch.shared.registerProvider(id: "minibox.shell.screenshots") { query in
            let shots = Array(SnapShotStorage.shared.items.prefix(25))
            var results: [MiniBoxSearchResult] = []
            for shot in shots {
                let subtitle = "\(shot.fileSizeLabel) · Click or press Return to copy PNG"
                if let score = MiniBoxCommandSearch.matchScore(
                    query: query,
                    title: shot.filename,
                    subtitle: shot.dimensionsLabel,
                    extra: "screenshot capture png snapshot image"
                ) {
                    results.append(
                        MiniBoxSearchResult(
                            id: "screenshot.\(shot.id)",
                            title: shot.filename,
                            subtitle: subtitle,
                            category: .screenshot,
                            symbolName: "photo.fill",
                            accent: Color(red: 1.0, green: 0.34, blue: 0.25),
                            badge: shot.dimensionsLabel,
                            score: score
                        ) {
                            if let cg = SnapShotStorage.shared.loadCGImage(for: shot) {
                                ScreenCaptureService.copyToClipboard(cg)
                                ToastHUD.shared.show(
                                    title: "Copied to Clipboard",
                                    subtitle: shot.filename,
                                    symbolName: "doc.on.clipboard.fill",
                                    accent: MiniBoxTheme.signalGreen
                                )
                            }
                        }
                    )
                }
            }
            return results
        }
    }

    // MARK: - Windows

    @objc func toggleHubWindow() {
        if let existing = hubWindow, existing.isVisible, NSApp.isActive, existing.isKeyWindow {
            existing.orderOut(nil)
            return
        }
        showHubWindow()
    }

    @objc func showHubWindow() {
        if let existing = hubWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let view = LauncherHubView(
            registry: registry,
            onOpenSettings: { [weak self] in self?.showSettingsWindow() },
            onOpenCommandPalette: { [weak self] in self?.toggleCommandPalette() },
            onPopOutTool: { [weak self] app in self?.openStandaloneWindow(for: app) }
        )

        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let defaultWidth = min(1160, max(980, visible.width * 0.88))
        let defaultHeight = min(740, max(640, visible.height * 0.86))

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: defaultWidth, height: defaultHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "MiniBox"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 980, height: 640)
        window.center()
        window.setFrameAutosaveName("MiniBoxHubWindowV2")
        window.contentView = NSHostingView(rootView: view)

        self.hubWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc func showSettingsWindow() {
        openSettingsWindow(pane: .shortcuts)
    }

    func openSettingsWindow(pane: SettingsPane) {
        settingsNavigation.selectedPane = pane

        if let existing = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let view = SettingsView(
            registry: registry,
            navigation: settingsNavigation,
            onDockPolicyChanged: { [weak self] showInDock in
                self?.applyDockPolicy(showInDock: showInDock)
            },
            onMenuBarStyleChanged: { [weak self] in
                self?.refreshStatusItemAppearance()
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 560),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MiniBox Settings"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 660, height: 520)
        window.center()
        window.contentView = NSHostingView(rootView: view)

        self.settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func openStandaloneWindow(for app: any MiniApp) {
        guard let view = app.makeMainView() else { return }

        if let existing = standaloneWindows[app.id] {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = min(980, max(820, visible.width * 0.80))
        let height = min(680, max(560, visible.height * 0.80))

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(app.name) — MiniBox"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 820, height: 560)
        window.center()
        window.contentView = NSHostingView(rootView: view)

        standaloneWindows[app.id] = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func applyDockPolicy(showInDock: Bool) {
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
    }

    @objc private func quitApp() {
        HotkeyManager.shared.unregisterAll()
        NSApp.terminate(nil)
    }

    /// Standard AppKit Edit/Window menu so Cmd+C/V/X/A/Z work inside text fields in Hub & Settings.
    private func setupMainMenuBar() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "MiniBox")
        appMenu.addItem(withTitle: "Command Palette…", action: #selector(toggleCommandPalette), keyEquivalent: "k").target = self
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettingsWindow), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit MiniBox", action: #selector(quitApp), keyEquivalent: "q").target = self
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
