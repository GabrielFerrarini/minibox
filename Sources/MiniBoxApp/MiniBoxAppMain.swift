import AppKit
import MiniBoxCore
import SnapShotTool
import SwiftUI

@main
@MainActor
final class MiniBoxApplicationDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let registry = MiniAppRegistry()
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
        AppRegistration.registerAll(into: registry)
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
        if let existing = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let view = SettingsView(
            registry: registry,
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
