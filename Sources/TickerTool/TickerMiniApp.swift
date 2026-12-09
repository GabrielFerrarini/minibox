import AppKit
import Carbon.HIToolbox
import MiniBoxCore
import SwiftUI

@MainActor
public final class TickerMiniApp: MiniApp {
    public static let quickPostActionID = "ticker.post"

    public let id = "ticker"
    public let name = "Ticker"
    public let tagline = "Customizable macOS desktop news HUD with live RSS/Atom feeds and an embedded MCP board for you and external AI agents."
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
    public let feedPoller: TickerFeedPoller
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
        let poller = TickerFeedPoller(store: store)
        self.feedPoller = poller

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

        MiniBoxHandoff.shared.onBroadcastToTicker = { [weak self] entity in
            self?.receiveBroadcastEntity(entity)
        }

        MiniBoxHandoff.shared.registerEntityAction(
            MiniBoxEntityAction(
                id: "ticker.broadcast",
                targetAppID: "ticker",
                title: "Broadcast to Ticker HUD",
                symbolName: "dot.radiowaves.left.and.right",
                acceptedKinds: [.text, .link]
            ) { [weak self] entity in
                self?.receiveBroadcastEntity(entity)
            }
        )

        // Start embedded MCP server & feed poller only when running inside the live macOS app (not headless tests)
        if startServerAutomatically && NSApp != nil {
            if config.mcpEnabled {
                mcpServer.start(port: config.mcpPort, allowExternalBind: config.allowExternalBind)
            }
            poller.start()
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
                title: hudController.isVisible ? "Hide Ticker HUD" : "Show Ticker HUD",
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
                id: "ticker.refreshfeeds",
                title: "Refresh Feeds Now",
                symbolName: "arrow.clockwise"
            ) { [weak self] in
                guard let self else { return }
                Task { @MainActor in
                    await self.feedPoller.refreshAllFeeds()
                    ToastHUD.shared.show(
                        title: "Feeds Refreshed",
                        subtitle: "\(self.store.feeds.count) subscribed feed(s) checked",
                        symbolName: "arrow.clockwise.circle.fill",
                        accent: TickerTheme.accent
                    )
                }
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

    public func receiveBroadcastEntity(_ entity: MiniBoxEntity) {
        let headline = (entity.title ?? entity.text ?? entity.combinedText)
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !headline.isEmpty else { return }
        let cappedHeadline = headline.count > 180 ? String(headline.prefix(177)) + "…" : headline
        let details = entity.details ?? (headline.count > 180 ? entity.text : nil)
        store.post(
            text: cappedHeadline,
            details: details,
            source: entity.sourceName,
            channel: entity.sourceAppID,
            priority: .normal,
            urlString: entity.urlString
        )
        if config.autoShowOnIncoming && NSApp != nil {
            hudController.showHUD()
        }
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
                feedPoller: feedPoller,
                onToggleHUD: { [weak self] in self?.hudController.toggleHUD() },
                onLayoutChanged: { [weak self] in self?.hudController.refreshLayout() },
                onResetFloatingPosition: { [weak self] in self?.hudController.resetFloatingPosition() },
                onRestartServer: { [weak self] in self?.restartServer() }
            )
        )
    }

    public func makeSettingsView() -> AnyView? {
        AnyView(
            TickerSettingsView(
                config: config,
                server: mcpServer,
                onLayoutChanged: { [weak self] in self?.hudController.refreshLayout() },
                onResetFloatingPosition: { [weak self] in self?.hudController.resetFloatingPosition() },
                onRestartServer: { [weak self] in self?.restartServer() }
            )
        )
    }
}
