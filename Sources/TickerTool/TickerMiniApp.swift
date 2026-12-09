import AppKit
import Carbon.HIToolbox
import MiniBoxCore
import SwiftUI

@MainActor
public final class TickerMiniApp: MiniApp {
    public static let quickPostActionID = "ticker.post"

    public let id = "ticker"
    public let name = "Ticker"
    public let tagline = "Live right-to-left scrolling desktop news HUD with an embedded MCP board for you and external AI agents."
    public let symbolName = "dot.radiowaves.left.and.right"
    public let accentColor = TickerTheme.accent
    public let category: MiniAppCategory = .productivity
    public let defaultHotkey: HotkeyDescriptor? = HotkeyDescriptor(
        keyCode: UInt32(kVK_ANSI_T),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )
    /// Global shortcut ⌘⇧T toggles the live scrolling desktop HUD directly without opening a duplicate window.
    public let supportsStandaloneWindow = false

    public let store: TickerStore
    public let config: TickerConfigStore
    public let hudController: TickerHUDController
    public let mcpHandler: TickerMCPHandler
    public let mcpServer: TickerMCPServer

    public init(
        store: TickerStore = .shared,
        config: TickerConfigStore = .shared,
        startServerAutomatically: Bool = true
    ) {
        self.store = store
        self.config = config
        let hud = TickerHUDController(store: store, config: config)
        self.hudController = hud

        let handler = TickerMCPHandler(
            store: store,
            config: config,
            onSetHUDVisible: { visible in
                if visible {
                    hud.showHUD()
                } else {
                    hud.hideHUD()
                }
            },
            onIncomingItem: { item in
                if item.priority == .breaking {
                    ToastHUD.shared.show(
                        title: "Breaking · \(item.source)",
                        subtitle: item.text,
                        symbolName: "dot.radiowaves.left.and.right",
                        accent: TickerTheme.breaking
                    )
                }
            }
        )
        self.mcpHandler = handler
        self.mcpServer = TickerMCPServer(handler: handler)

        // Start embedded MCP server only when running inside the live macOS app (not headless tests)
        if startServerAutomatically && NSApp != nil {
            if config.mcpEnabled {
                mcpServer.start(port: config.mcpPort, allowExternalBind: config.allowExternalBind)
            }
            if config.isHUDVisible {
                hud.showHUD()
            }
        }
    }

    public var additionalShortcuts: [MiniAppShortcutAction] {
        [
            MiniAppShortcutAction(
                id: Self.quickPostActionID,
                title: "Quick Post to Ticker HUD",
                symbolName: "plus.bubble.fill",
                defaultHotkey: nil
            ) { [weak self] in
                self?.openQuickPost()
            }
        ]
    }

    public var menuActions: [MiniAppMenuAction] {
        [
            MiniAppMenuAction(
                id: "ticker.toggle",
                title: hudController.isVisible ? "Hide News Ticker HUD" : "Show News Ticker HUD",
                symbolName: "dot.radiowaves.left.and.right",
                shortcutHint: "⌘⇧T"
            ) { [weak self] in
                self?.triggerPrimaryAction()
            },
            MiniAppMenuAction(
                id: Self.quickPostActionID,
                title: "Quick Post Headline",
                symbolName: "plus.bubble.fill"
            ) { [weak self] in
                self?.openQuickPost()
            },
            MiniAppMenuAction(
                id: "ticker.copymcp",
                title: "Copy MCP Endpoint URL",
                symbolName: "doc.on.clipboard"
            ) { [weak self] in
                guard let self else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(self.config.mcpEndpointURL, forType: .string)
                ToastHUD.shared.show(
                    title: "MCP URL Copied",
                    subtitle: self.config.mcpEndpointURL,
                    symbolName: "doc.on.clipboard.fill",
                    accent: TickerTheme.accent
                )
            }
        ]
    }

    public func triggerPrimaryAction() {
        hudController.toggleHUD()
    }

    public func openQuickPost() {
        hudController.presentQuickPost()
    }

    public func restartServer() {
        if config.mcpEnabled {
            mcpServer.start(port: config.mcpPort, allowExternalBind: config.allowExternalBind)
        } else {
            mcpServer.stop()
        }
    }

    public func makeMainView() -> AnyView? {
        AnyView(
            TickerMainView(
                store: store,
                config: config,
                server: mcpServer,
                onToggleHUD: { [weak self] in self?.hudController.toggleHUD() },
                onPositionChanged: { [weak self] in self?.hudController.refreshLayout() },
                onRestartServer: { [weak self] in self?.restartServer() }
            )
        )
    }

    public func makeSettingsView() -> AnyView? {
        AnyView(
            TickerSettingsView(
                config: config,
                server: mcpServer,
                onPositionChanged: { [weak self] in self?.hudController.refreshLayout() },
                onRestartServer: { [weak self] in self?.restartServer() }
            )
        )
    }
}
