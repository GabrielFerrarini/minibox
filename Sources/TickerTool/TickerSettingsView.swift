import AppKit
import MiniBoxCore
import SwiftUI

@MainActor
public struct TickerSettingsView: View {
    @Bindable private var config: TickerConfigStore
    let server: TickerMCPServer
    let onPositionChanged: () -> Void
    let onRestartServer: () -> Void

    public init(
        config: TickerConfigStore = .shared,
        server: TickerMCPServer,
        onPositionChanged: @escaping () -> Void,
        onRestartServer: @escaping () -> Void
    ) {
        self.config = config
        self.server = server
        self.onPositionChanged = onPositionChanged
        self.onRestartServer = onRestartServer
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: MiniBoxTheme.spaceLG) {
                hudAppearanceSection
                mcpServerSection

                HStack {
                    Spacer()
                    MiniAppActionButton(
                        "Reset Ticker Defaults",
                        symbolName: "arrow.counterclockwise",
                        variant: .ghost,
                        size: .compact
                    ) {
                        config.resetDefaults()
                        onPositionChanged()
                        onRestartServer()
                    }
                }
            }
            .padding(22)
        }
        .background(MiniBoxTheme.canvasBackground)
        .environment(\.miniAppAccent, TickerTheme.accent)
    }

    private var hudAppearanceSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Scrolling News HUD")

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("HUD Placement")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text("Top docks beneath the menu bar, Bottom above Dock, Floating can be dragged anywhere.")
                                .font(MiniBoxTheme.fontRowSubtitle)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { config.position },
                            set: { newPos in
                                config.position = newPos
                                onPositionChanged()
                            }
                        )) {
                            ForEach(TickerPosition.allCases) { pos in
                                Text(pos.displayName).tag(pos)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 225)
                    }

                    hairline

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Scroll Speed")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text("Right-to-left marquee velocity (\(Int(config.speed.pointsPerSecond)) pt/s).")
                                .font(MiniBoxTheme.fontMonoCaption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: $config.speed) {
                            ForEach(TickerSpeed.allCases) { spd in
                                Text(spd.displayName).tag(spd)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 210)
                    }

                    hairline

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Glass Opacity")
                                .font(MiniBoxTheme.fontRowTitle)
                            Spacer()
                            Text("\(Int(config.opacity * 100))%")
                                .font(MiniBoxTheme.fontMonoCaption)
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $config.opacity, in: 0.35...1.0, step: 0.05)
                            .tint(TickerTheme.accent)
                    }

                    hairline

                    Toggle("Pause scrolling while hovering pointer over HUD", isOn: $config.pauseOnHover)
                        .font(MiniBoxTheme.fontRowTitle)

                    Toggle("Automatically show HUD when an AI agent posts a new headline", isOn: $config.autoShowOnIncoming)
                        .font(MiniBoxTheme.fontRowTitle)
                }
            }
        }
    }

    private var mcpServerSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("MCP Server & External Access") {
                MiniAppActionButton(
                    "Apply & Restart",
                    symbolName: "arrow.clockwise",
                    variant: .secondary,
                    size: .compact
                ) {
                    onRestartServer()
                }
            }

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Toggle("Enable Embedded MCP Board Server", isOn: Binding(
                            get: { config.mcpEnabled },
                            set: { val in
                                config.mcpEnabled = val
                                onRestartServer()
                            }
                        ))
                        .font(MiniBoxTheme.fontRowTitle)
                        Spacer()
                        Text(server.status.isRunning ? "ACTIVE" : "OFF")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(server.status.isRunning ? MiniBoxTheme.signalGreen : .secondary)
                    }

                    hairline

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Port")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text("Endpoint: \(config.mcpEndpointURL)")
                                .font(MiniBoxTheme.fontMonoCaption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        TextField("4789", value: $config.mcpPort, format: .number.grouping(.never))
                            .textFieldStyle(.roundedBorder)
                            .font(MiniBoxTheme.fontMonoMeta)
                            .frame(width: 84)
                    }

                    hairline

                    Toggle("Allow external machines on LAN / Tailscale (bind 0.0.0.0)", isOn: Binding(
                        get: { config.allowExternalBind },
                        set: { val in
                            config.allowExternalBind = val
                            onRestartServer()
                        }
                    ))
                    .font(MiniBoxTheme.fontRowTitle)

                    Toggle("Require Authorization: Bearer token", isOn: $config.requireAuthToken)
                        .font(MiniBoxTheme.fontRowTitle)

                    if config.requireAuthToken {
                        HStack(spacing: 8) {
                            Text(config.authToken)
                                .font(MiniBoxTheme.fontMonoCaption)
                                .textSelection(.enabled)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(MiniBoxTheme.subtleFill))
                            Spacer()
                            MiniAppActionButton("Copy", symbolName: "doc.on.doc", variant: .secondary, size: .compact) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(config.authToken, forType: .string)
                                ToastHUD.shared.show(title: "Bearer Token Copied", symbolName: "key.fill", accent: TickerTheme.accent)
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

    private var hairline: some View {
        Rectangle()
            .fill(MiniBoxTheme.hairline)
            .frame(height: 1)
    }
}
