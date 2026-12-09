import AppKit
import MiniBoxCore
import Observation
import SwiftUI

@MainActor
public final class TickerHUDController: NSObject, NSWindowDelegate {
    private let store: TickerStore
    private let config: TickerConfigStore
    private var hudPanel: TickerHUDPanel?
    private var quickPostPanel: TickerQuickPostPanel?
    private var expiryTimer: Timer?

    private static let barHeight: CGFloat = 38
    private static let floatingWidth: CGFloat = 780

    public init(store: TickerStore, config: TickerConfigStore) {
        self.store = store
        self.config = config
        super.init()
    }

    public var isVisible: Bool {
        hudPanel?.isVisible ?? false
    }

    public func toggleHUD() {
        if isVisible {
            hideHUD()
        } else {
            showHUD()
        }
    }

    public func showHUD() {
        config.isHUDVisible = true
        store.pruneExpired()
        startExpiryTimer()

        if let existing = hudPanel {
            applyLayout(to: existing, animate: true)
            existing.orderFrontRegardless()
            return
        }

        let initialFrame = computeTargetFrame(for: config.position)
        let panel = TickerHUDPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isMovableByWindowBackground = (config.position == .floating)
        panel.delegate = self

        let rootView = TickerHUDMarqueeBarView(
            store: store,
            config: config,
            onQuickPost: { [weak self] in self?.presentQuickPost() },
            onCycleSpeed: { [weak self] in
                guard let self else { return }
                self.config.speed = self.config.speed.next
            },
            onHide: { [weak self] in self?.hideHUD() }
        )
        panel.contentView = NSHostingView(rootView: rootView)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1
        }

        self.hudPanel = panel
    }

    public func hideHUD() {
        config.isHUDVisible = false
        stopExpiryTimer()
        guard let panel = hudPanel else { return }
        panel.orderOut(nil)
        panel.close()
        hudPanel = nil
    }

    public func refreshLayout() {
        guard let panel = hudPanel else { return }
        panel.isMovableByWindowBackground = (config.position == .floating)
        applyLayout(to: panel, animate: true)
    }

    public func presentQuickPost() {
        if let existing = quickPostPanel {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let size = NSSize(width: 440, height: 186)
        let screen = activeScreen() ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.maxY - size.height - 72
        )

        let panel = TickerQuickPostPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.onEscape = { [weak self] in self?.dismissQuickPost() }

        let view = TickerQuickPostView(
            onPost: { [weak self] text, source, priority, url in
                guard let self else { return }
                self.store.post(
                    text: text,
                    source: source,
                    priority: priority,
                    urlString: url.isEmpty ? nil : url
                )
                self.showHUD()
                self.dismissQuickPost()
                ToastHUD.shared.show(
                    title: "Posted to Ticker HUD",
                    subtitle: text,
                    symbolName: "dot.radiowaves.left.and.right",
                    accent: TickerTheme.accent
                )
            },
            onCancel: { [weak self] in self?.dismissQuickPost() }
        )
        panel.contentView = NSHostingView(rootView: view)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        quickPostPanel = panel
    }

    public func dismissQuickPost() {
        quickPostPanel?.orderOut(nil)
        quickPostPanel?.close()
        quickPostPanel = nil
    }

    // MARK: - Window Geometry

    private func applyLayout(to panel: NSPanel, animate: Bool) {
        let target = computeTargetFrame(for: config.position)
        panel.setFrame(target, display: true, animate: animate)
    }

    private func computeTargetFrame(for position: TickerPosition) -> NSRect {
        let screen = activeScreen() ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        switch position {
        case .top:
            let inset: CGFloat = 12
            return NSRect(
                x: visible.minX + inset,
                y: visible.maxY - Self.barHeight - 6,
                width: max(480, visible.width - inset * 2),
                height: Self.barHeight
            )
        case .bottom:
            let inset: CGFloat = 12
            return NSRect(
                x: visible.minX + inset,
                y: visible.minY + 8,
                width: max(480, visible.width - inset * 2),
                height: Self.barHeight
            )
        case .floating:
            let width = min(Self.floatingWidth, visible.width - 40)
            return NSRect(
                x: visible.midX - width / 2,
                y: visible.maxY - Self.barHeight - 24,
                width: width,
                height: Self.barHeight
            )
        }
    }

    private func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
    }

    private func startExpiryTimer() {
        guard expiryTimer == nil else { return }
        expiryTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.store.pruneExpired()
            }
        }
    }

    private func stopExpiryTimer() {
        expiryTimer?.invalidate()
        expiryTimer = nil
    }
}

// MARK: - Non-Activating Borderless Panels

private final class TickerHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class TickerQuickPostPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

// MARK: - 60fps Right-to-Left Marquee HUD View

private struct TickerHUDMarqueeBarView: View {
    @Bindable var store: TickerStore
    @Bindable var config: TickerConfigStore
    let onQuickPost: () -> Void
    let onCycleSpeed: () -> Void
    let onHide: () -> Void

    @State private var isHovering = false
    @State private var isManuallyPaused = false
    @State private var trackWidth: CGFloat = 0
    @State private var scrollOffset: CGFloat = 0
    @State private var lastTick: Date?

    private var isPaused: Bool {
        isManuallyPaused || (config.pauseOnHover && isHovering)
    }

    private var items: [TickerItem] {
        store.activeItems
    }

    private var hasBreaking: Bool {
        items.contains(where: { $0.priority == .breaking })
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Live Broadcast Pill
            liveBadge
                .padding(.leading, 10)
                .padding(.trailing, 8)

            Rectangle()
                .fill(Color.white.opacity(0.14))
                .frame(width: 1, height: 18)

            // Seamless Right-to-Left Scrolling Track
            marqueeViewport
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Compact Controls (fade stronger on hover)
            controlCluster
                .padding(.trailing, 8)
                .padding(.leading, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                VisualEffectBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                Color.black.opacity(max(0.18, config.opacity * 0.68))
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    hasBreaking
                        ? TickerTheme.breaking.opacity(0.55)
                        : Color.white.opacity(isHovering ? 0.24 : 0.14),
                    lineWidth: hasBreaking ? 1.1 : 0.8
                )
        )
        .preferredColorScheme(.dark)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovering = hovering
            }
        }
    }

    // MARK: - Live Badge

    private var liveBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(hasBreaking ? TickerTheme.breaking : (isPaused ? TickerTheme.urgent : TickerTheme.accent))
                .frame(width: 7, height: 7)
                .shadow(
                    color: (hasBreaking ? TickerTheme.breaking : TickerTheme.accent).opacity(0.8),
                    radius: 4
                )

            Text(isPaused ? "PAUSED" : (hasBreaking ? "BREAKING" : "LIVE"))
                .font(.system(size: 9.5, weight: .black, design: .monospaced))
                .tracking(0.9)
                .foregroundStyle(.white.opacity(0.94))

            if !items.isEmpty {
                Text("\(items.count)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(TickerTheme.accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(TickerTheme.accent.opacity(0.18)))
            }
        }
    }

    // MARK: - Infinite Right-to-Left Marquee Viewport

    private var marqueeViewport: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isPaused || items.isEmpty)) { timeline in
            GeometryReader { geo in
                Group {
                    if items.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .font(.system(size: 11))
                                .foregroundStyle(TickerTheme.accent.opacity(0.85))
                            Text("Ticker MCP board ready on :\(config.mcpPort)/mcp — send news via any AI agent or click + to post.")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.65))
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .frame(maxHeight: .infinity)
                    } else {
                        let gap: CGFloat = 44
                        let cycleWidth = max(trackWidth + gap, geo.size.width + gap)

                        HStack(spacing: gap) {
                            tickerRibbon
                                .background(
                                    GeometryReader { contentGeo in
                                        Color.clear
                                            .preference(key: TickerTrackWidthKey.self, value: contentGeo.size.width)
                                    }
                                )
                            tickerRibbon
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .offset(x: -scrollOffset)
                        .frame(maxHeight: .infinity, alignment: .leading)
                        .onChange(of: timeline.date) { _, now in
                            guard !isPaused else {
                                lastTick = now
                                return
                            }
                            if let prev = lastTick {
                                let dt = min(0.08, max(0, now.timeIntervalSince(prev)))
                                let delta = CGFloat(config.speed.pointsPerSecond * dt)
                                var nextOffset = scrollOffset + delta
                                if cycleWidth > 0, nextOffset >= cycleWidth {
                                    nextOffset.formTruncatingRemainder(dividingBy: cycleWidth)
                                }
                                scrollOffset = nextOffset
                            }
                            lastTick = now
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                .clipped()
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.02),
                            .init(color: .black, location: 0.98),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            }
            .onPreferenceChange(TickerTrackWidthKey.self) { newWidth in
                if newWidth > 0 && abs(newWidth - trackWidth) > 1 {
                    trackWidth = newWidth
                }
            }
        }
        .onChange(of: isPaused) { _, paused in
            if paused {
                lastTick = nil
            }
        }
    }

    private var tickerRibbon: some View {
        HStack(spacing: 24) {
            ForEach(items) { item in
                tickerHeadlineChip(item)

                Circle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 3.5, height: 3.5)
            }
        }
        .padding(.leading, 12)
    }

    private func tickerHeadlineChip(_ item: TickerItem) -> some View {
        Button {
            if let url = item.url {
                NSWorkspace.shared.open(url)
            } else {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("[\(item.source)] \(item.text)", forType: .string)
                ToastHUD.shared.show(
                    title: "Headline Copied",
                    subtitle: item.source,
                    symbolName: "doc.on.clipboard.fill",
                    accent: TickerTheme.accent
                )
            }
        } label: {
            HStack(spacing: 7) {
                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(TickerTheme.accent)
                }

                if let priorityBadge = item.priority.badgeLabel {
                    Text(priorityBadge)
                        .font(.system(size: 8.5, weight: .black, design: .monospaced))
                        .tracking(0.6)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(item.priority.accentColor))
                }

                Text(item.source.uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(item.priority == .normal ? TickerTheme.accent : item.priority.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(
                            (item.priority == .normal ? TickerTheme.accent : item.priority.accentColor).opacity(0.16)
                        )
                    )

                Text(item.text)
                    .font(.system(size: 12.5, weight: item.priority == .breaking ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)

                if item.url != nil {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.5))
                }

                Text(item.shortAgeLabel)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.42))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Copy Headline") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.text, forType: .string)
            }
            if let url = item.url {
                Button("Open Link") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button(item.isPinned ? "Unpin" : "Pin to Front") {
                store.togglePin(id: item.id)
            }
            Divider()
            Button("Dismiss") {
                store.dismiss(id: item.id)
            }
        }
    }

    // MARK: - Right-Side Hover Controls

    private var controlCluster: some View {
        HStack(spacing: 4) {
            hudMiniButton(
                symbol: isManuallyPaused ? "play.fill" : "pause.fill",
                help: isManuallyPaused ? "Resume scrolling" : "Pause scrolling"
            ) {
                isManuallyPaused.toggle()
            }

            Button(action: onCycleSpeed) {
                Text(config.speed.shortLabel)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.84))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .help("Cycle scroll speed")

            hudMiniButton(symbol: "plus", help: "Quick post to Ticker") {
                onQuickPost()
            }

            hudMiniButton(symbol: "xmark", help: "Hide Ticker HUD (⌘⇧T)") {
                onHide()
            }
        }
        .opacity(isHovering ? 1.0 : 0.42)
    }

    private func hudMiniButton(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.82))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.white.opacity(0.09)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct TickerTrackWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

// MARK: - Quick Post Floating Sheet

private struct TickerQuickPostView: View {
    let onPost: (String, String, TickerPriority, String) -> Void
    let onCancel: () -> Void

    @State private var headline = ""
    @State private var source = "Tiago"
    @State private var priority: TickerPriority = .normal
    @State private var linkURL = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(TickerTheme.accent)
                Text("Quick Post to Ticker HUD")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            TextField("Type breaking news, reminder, or status…", text: $headline)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13))
                .onSubmit(submitIfValid)

            HStack(spacing: 8) {
                TextField("Source", text: $source)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)

                Picker("", selection: $priority) {
                    ForEach(TickerPriority.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            HStack(spacing: 8) {
                TextField("Optional https:// link…", text: $linkURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))

                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Button("Broadcast") {
                    submitIfValid()
                }
                .buttonStyle(.borderedProminent)
                .tint(TickerTheme.accent)
                .disabled(headline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 440)
        .miniAppFloatingCard(cornerRadius: MiniBoxTheme.radiusLG, showsDragHandle: false, darkChrome: true)
        .preferredColorScheme(.dark)
    }

    private func submitIfValid() {
        let trimmed = headline.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onPost(trimmed, source, priority, linkURL)
    }
}
