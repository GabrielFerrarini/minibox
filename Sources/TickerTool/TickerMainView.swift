import AppKit
import MiniBoxCore
import SwiftUI

@MainActor
public struct TickerMainView: View {
    @Bindable private var store: TickerStore
    @Bindable private var config: TickerConfigStore
    let server: TickerMCPServer
    let onToggleHUD: () -> Void
    let onPositionChanged: () -> Void
    let onRestartServer: () -> Void

    @State private var activeTab: TickerTab = .board
    @State private var draftText = ""
    @State private var draftSource = "Tiago"
    @State private var draftPriority: TickerPriority = .normal
    @State private var draftURL = ""
    @State private var draftTTLMinutes: Int = 0
    @State private var draftPinned = false
    @State private var selectedSourceFilter: String? = nil

    public init(
        store: TickerStore = .shared,
        config: TickerConfigStore = .shared,
        server: TickerMCPServer,
        onToggleHUD: @escaping () -> Void,
        onPositionChanged: @escaping () -> Void,
        onRestartServer: @escaping () -> Void
    ) {
        self.store = store
        self.config = config
        self.server = server
        self.onToggleHUD = onToggleHUD
        self.onPositionChanged = onPositionChanged
        self.onRestartServer = onRestartServer
    }

    private var filteredItems: [TickerItem] {
        let base = store.activeItems
        guard let filter = selectedSourceFilter else { return base }
        return base.filter { $0.source == filter }
    }

    public var body: some View {
        MiniAppStageContainer(
            title: "Ticker",
            subtitle: "Live right-to-left scrolling news HUD & MCP board for your agents, alerts, and broadcasts.",
            symbolName: "dot.radiowaves.left.and.right",
            statusColor: server.status.isRunning ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber,
            statusHelp: server.status.summaryText,
            accent: TickerTheme.accent,
            density: .regular,
            scrollable: true,
            showsHeaderDivider: true
        ) {
            HStack(spacing: 8) {
                Picker("", selection: $activeTab) {
                    ForEach(TickerTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 210)

                MiniAppActionButton(
                    config.isHUDVisible ? "Hide HUD" : "Show HUD",
                    symbolName: config.isHUDVisible ? "eye.slash" : "dot.radiowaves.left.and.right",
                    keycap: "⌘⇧T",
                    variant: config.isHUDVisible ? .secondary : .primary,
                    size: .compact
                ) {
                    onToggleHUD()
                }
            }
        } content: {
            switch activeTab {
            case .board:
                composerSection
                hudQuickControlsStrip
                liveQueueSection
            case .mcp:
                mcpOverviewSection
                mcpConfigCopySection
                mcpToolsReferenceSection
            }
        } footer: {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(server.status.isRunning ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                        .frame(width: 6, height: 6)
                    Text(server.status.isRunning ? "MCP · \(config.mcpEndpointURL)" : server.status.summaryText)
                        .font(MiniBoxTheme.fontMonoCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 6) {
                    Text("\(server.requestCount) MCP calls · Toggle HUD")
                        .font(MiniBoxTheme.fontRowSubtitle)
                        .foregroundStyle(.secondary)
                    KeycapPill("⌘⇧T", compact: true, accent: TickerTheme.accent)
                }
            }
        }
    }

    // MARK: - Board Tab: Composer

    private var composerSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Broadcast to Ticker HUD") {
                Button {
                    draftText = "MiniBox Ticker MCP live — any local or external AI agent can push headlines here."
                    draftSource = "MiniBox"
                    draftPriority = .breaking
                } label: {
                    Text("Sample Headline")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(MiniBoxTheme.subtleFill))
                        .overlay(Capsule().strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.7))
                }
                .buttonStyle(.plain)
            }

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField("Post breaking news, deploy alert, or status update…", text: $draftText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                            .onSubmit(submitPost)

                        MiniAppActionButton(
                            "Post",
                            symbolName: "paperplane.fill",
                            variant: .primary,
                            size: .compact,
                            isDisabled: draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ) {
                            submitPost()
                        }
                    }

                    HStack(spacing: 10) {
                        HStack(spacing: 5) {
                            Text("SOURCE")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                            TextField("Tiago", text: $draftSource)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5))
                                .frame(width: 96)
                        }

                        Picker("", selection: $draftPriority) {
                            ForEach(TickerPriority.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 210)

                        Picker("", selection: $draftTTLMinutes) {
                            Text("No expiry").tag(0)
                            Text("15m").tag(15)
                            Text("1h").tag(60)
                            Text("6h").tag(360)
                            Text("24h").tag(1440)
                        }
                        .labelsHidden()
                        .frame(width: 94)

                        Toggle("Pin", isOn: $draftPinned)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11.5, weight: .medium))
                    }

                    TextField("Optional link URL (https://...) — clicking the scrolling item opens it", text: $draftURL)
                        .textFieldStyle(.roundedBorder)
                        .font(MiniBoxTheme.fontMonoCaption)
                }
            }
        }
    }

    // MARK: - Board Tab: Quick HUD Placement & Speed Bar

    private var hudQuickControlsStrip: some View {
        MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 12) {
            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Text("DOCK")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    ForEach(TickerPosition.allCases) { pos in
                        compactPill(pos.displayName, selected: config.position == pos) {
                            config.position = pos
                            onPositionChanged()
                        }
                    }
                }

                Rectangle()
                    .fill(MiniBoxTheme.hairline)
                    .frame(width: 1, height: 18)

                HStack(spacing: 6) {
                    Text("SPEED")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    ForEach(TickerSpeed.allCases) { spd in
                        compactPill(spd.shortLabel, selected: config.speed == spd) {
                            config.speed = spd
                        }
                    }
                }

                Spacer()

                Toggle("Pause on Hover", isOn: $config.pauseOnHover)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
            }
        }
    }

    // MARK: - Board Tab: Live Queue

    private var liveQueueSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Live Headlines", count: filteredItems.count) {
                HStack(spacing: 6) {
                    if !store.distinctSources.isEmpty {
                        Menu {
                            Button("All Sources") { selectedSourceFilter = nil }
                            Divider()
                            ForEach(store.distinctSources, id: \.self) { src in
                                Button(src) { selectedSourceFilter = src }
                            }
                        } label: {
                            Text(selectedSourceFilter ?? "All Sources")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    if !store.activeItems.isEmpty {
                        MiniAppActionButton(
                            "Clear All",
                            symbolName: "trash",
                            variant: .ghost,
                            size: .compact
                        ) {
                            store.clear(keepPinned: false)
                        }
                    }
                }
            }

            if filteredItems.isEmpty {
                MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(TickerTheme.accent.opacity(0.85))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Ticker board is quiet")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text("Post a headline above, or connect any AI agent to \(config.mcpEndpointURL) using the MCP & Agents tab.")
                                .font(MiniBoxTheme.fontRowSubtitle)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(filteredItems) { item in
                        headlineRow(item)
                    }
                }
            }
        }
    }

    private func headlineRow(_ item: TickerItem) -> some View {
        MiniAppSurface(
            cornerRadius: MiniBoxTheme.radiusMD,
            padding: 12,
            elevated: false,
            highlighted: item.priority == .breaking
        ) {
            HStack(alignment: .top, spacing: 10) {
                Circle()
                    .fill(item.priority.accentColor)
                    .frame(width: 8, height: 8)
                    .padding(.top, 5)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if item.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(TickerTheme.accent)
                        }

                        if let badge = item.priority.badgeLabel {
                            Text(badge)
                                .font(.system(size: 9, weight: .black, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(item.priority.accentColor))
                        }

                        Text(item.source.uppercased())
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(TickerTheme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(TickerTheme.accent.opacity(0.14)))

                        if let category = item.category {
                            Text(category)
                                .font(MiniBoxTheme.fontMonoCaption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(item.shortAgeLabel)
                            .font(MiniBoxTheme.fontMonoCaption)
                            .foregroundStyle(.tertiary)
                    }

                    Text(item.text)
                        .font(.system(size: 12.5, weight: .medium))
                        .textSelection(.enabled)

                    if let urlStr = item.urlString {
                        Text(urlStr)
                            .font(MiniBoxTheme.fontMonoCaption)
                            .foregroundStyle(TickerTheme.accent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                HStack(spacing: 4) {
                    if let url = item.url {
                        MiniAppIconButton(symbolName: "arrow.up.right", help: "Open link", size: 24) {
                            NSWorkspace.shared.open(url)
                        }
                    }

                    MiniAppIconButton(
                        symbolName: item.isPinned ? "pin.slash" : "pin",
                        help: item.isPinned ? "Unpin" : "Pin to front",
                        size: 24,
                        tint: item.isPinned ? TickerTheme.accent : .secondary
                    ) {
                        store.togglePin(id: item.id)
                    }

                    MiniAppIconButton(symbolName: "doc.on.doc", help: "Copy headline", size: 24) {
                        copyText(item.text, toastTitle: "Headline Copied")
                    }

                    MiniAppIconButton(symbolName: "xmark", help: "Dismiss", size: 24, tint: .secondary) {
                        store.dismiss(id: item.id)
                    }
                }
            }
        }
    }

    // MARK: - MCP & Agents Tab

    private var mcpOverviewSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Live MCP Board Server") {
                MiniAppActionButton(
                    server.status.isRunning ? "Restart Server" : "Start Server",
                    symbolName: "arrow.clockwise",
                    variant: .secondary,
                    size: .compact
                ) {
                    onRestartServer()
                }
            }

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: server.status.isRunning ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(server.status.isRunning ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(server.status.summaryText)
                                .font(MiniBoxTheme.fontRowTitle)
                            Text("Streamable HTTP MCP (`POST /mcp`) + REST webhook (`POST /api/items`) — \(server.requestCount) total requests")
                                .font(MiniBoxTheme.fontMonoCaption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    Rectangle().fill(MiniBoxTheme.hairline).frame(height: 1)

                    HStack(spacing: 14) {
                        Toggle("Allow External Network (0.0.0.0)", isOn: Binding(
                            get: { config.allowExternalBind },
                            set: { newVal in
                                config.allowExternalBind = newVal
                                onRestartServer()
                            }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        Toggle("Require Bearer Token", isOn: $config.requireAuthToken)
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        Spacer()
                    }

                    if config.requireAuthToken {
                        HStack(spacing: 8) {
                            Text("TOKEN")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text(config.authToken)
                                .font(MiniBoxTheme.fontMonoCaption)
                                .textSelection(.enabled)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 5).fill(MiniBoxTheme.subtleFill))
                            MiniAppActionButton("Copy", symbolName: "doc.on.doc", variant: .secondary, size: .compact) {
                                copyText(config.authToken, toastTitle: "Bearer Token Copied")
                            }
                            MiniAppActionButton("Rotate", symbolName: "arrow.triangle.2.circlepath", variant: .ghost, size: .compact) {
                                config.regenerateToken()
                            }
                        }
                    }
                }
            }
        }
    }

    private var mcpConfigCopySection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Connect Claude Code, Codex, Cursor, T3 Code & External AIs") {
                HStack(spacing: 6) {
                    MiniAppActionButton("Copy MCP JSON", symbolName: "doc.on.doc", variant: .primary, size: .compact) {
                        copyText(config.mcpClientConfigJSON(), toastTitle: "MCP JSON Config Copied")
                    }
                    MiniAppActionButton("Copy curl", symbolName: "terminal", variant: .secondary, size: .compact) {
                        copyText(config.curlPostExample(), toastTitle: "curl Example Copied")
                    }
                }
            }

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(config.mcpClientConfigJSON())
                        .font(MiniBoxTheme.fontMonoCaption)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM).fill(MiniBoxTheme.subtleFill))

                    Text("Webhook / curl test:")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Text(config.curlPostExample())
                        .font(MiniBoxTheme.fontMonoCaption)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM).fill(MiniBoxTheme.subtleFill))
                }
            }
        }
    }

    private var mcpToolsReferenceSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Exposed MCP Tools", count: 6)

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    toolRow("ticker_post", "Post headline (text, source, priority, url, ttl_minutes, pinned)")
                    toolRow("ticker_list", "List active headlines on the board")
                    toolRow("ticker_dismiss", "Remove a headline by UUID")
                    toolRow("ticker_clear", "Clear board (optionally keeping pinned items)")
                    toolRow("ticker_set_visible", "Show or hide the live desktop HUD")
                    toolRow("ticker_status", "Read HUD status, speed, position, and connected sources")
                }
            }
        }
    }

    private func toolRow(_ name: String, _ desc: String) -> some View {
        HStack(spacing: 10) {
            Text(name)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(TickerTheme.accent)
                .frame(width: 145, alignment: .leading)
            Text(desc)
                .font(MiniBoxTheme.fontRowSubtitle)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    // MARK: - Helpers

    private func submitPost() {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.post(
            text: trimmed,
            source: draftSource,
            priority: draftPriority,
            urlString: draftURL.isEmpty ? nil : draftURL,
            ttlMinutes: draftTTLMinutes > 0 ? draftTTLMinutes : nil,
            pinned: draftPinned
        )
        draftText = ""
        draftURL = ""
        if !config.isHUDVisible {
            onToggleHUD()
        }
    }

    private func compactPill(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(selected ? .white : .primary.opacity(0.78))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM - 1, style: .continuous)
                        .fill(selected ? TickerTheme.accent : MiniBoxTheme.subtleFill)
                )
        }
        .buttonStyle(.plain)
    }

    private func copyText(_ text: String, toastTitle: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUD.shared.show(
            title: toastTitle,
            symbolName: "doc.on.clipboard.fill",
            accent: MiniBoxTheme.signalGreen
        )
    }
}
