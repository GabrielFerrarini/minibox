import AppKit
import MiniBoxCore
import Observation
import SwiftUI

private let prismAccent = Color(red: 0.36, green: 0.44, blue: 0.96)

@MainActor
@Observable
public final class PrismCardSession {
    public static let glassModeDefaultsKey = "minibox.prism.glassMode"

    public var ingested: IngestedText
    public var selectedTier: PrismTier = .quickSummary
    public var commandText: String = ""
    public var activeQuestion: String?
    public var streamedMarkdown: String = ""
    public var liveStatus: String = ""
    public var visualArtifact: PrismVisualArtifact?
    public var showVisualTab: Bool = false
    public var isRunning: Bool = false
    public var errorMessage: String?
    public var lastMetrics: String?
    public var isPinned: Bool = false
    public var showSourcePreview: Bool = false
    public var isTranslucent: Bool {
        didSet {
            UserDefaults.standard.set(isTranslucent, forKey: Self.glassModeDefaultsKey)
        }
    }

    private var activeTask: Task<Void, Never>?

    public init(ingested: IngestedText) {
        self.ingested = ingested
        if UserDefaults.standard.object(forKey: Self.glassModeDefaultsKey) == nil {
            self.isTranslucent = true
        } else {
            self.isTranslucent = UserDefaults.standard.bool(forKey: Self.glassModeDefaultsKey)
        }
    }

    public func run(tier: PrismTier? = nil, instruction: String? = nil) {
        activeTask?.cancel()
        let effectiveTier = tier ?? selectedTier
        selectedTier = effectiveTier
        let profile = PrismConfigStore.shared.routing[effectiveTier]

        let trimmedInstruction = instruction?.trimmingCharacters(in: .whitespacesAndNewlines)
        activeQuestion = (trimmedInstruction?.isEmpty == false) ? trimmedInstruction : nil
        isRunning = true
        errorMessage = nil
        streamedMarkdown = ""
        liveStatus = "Connecting to \(profile.badgeLabel)…"
        showVisualTab = false
        if effectiveTier == .visualCanvas {
            visualArtifact = nil
        }

        let sourceText = ingested.text
        activeTask = Task { @MainActor [weak self] in
            guard let strongSelf = self else { return }
            do {
                let result = try await PrismHarnessRunner.shared.run(
                    tier: effectiveTier,
                    profile: profile,
                    selectedText: sourceText,
                    instruction: trimmedInstruction,
                    onStatus: { [weak strongSelf] status in
                        Task { @MainActor in
                            strongSelf?.liveStatus = status
                        }
                    },
                    onPartial: { [weak strongSelf] partial in
                        Task { @MainActor in
                            strongSelf?.streamedMarkdown = partial
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                strongSelf.streamedMarkdown = result.cleanedMarkdown
                strongSelf.visualArtifact = result.visualArtifact
                strongSelf.liveStatus = ""
                if result.visualArtifact != nil {
                    strongSelf.showVisualTab = true
                }
                strongSelf.lastMetrics = "\(result.profile.badgeLabel) · TTFT \(result.ttftMs)ms · \(result.totalMs)ms"
                strongSelf.isRunning = false
            } catch {
                guard !Task.isCancelled else { return }
                strongSelf.liveStatus = ""
                strongSelf.errorMessage = error.localizedDescription
                strongSelf.isRunning = false
            }
        }
    }

    public func cancel() {
        activeTask?.cancel()
        activeTask = nil
        liveStatus = ""
        isRunning = false
    }
}

@MainActor
public final class PrismFloatingCardController: NSObject, NSWindowDelegate {
    private var panel: PrismCardPanel?
    private var session: PrismCardSession?

    public override init() {
        super.init()
    }

    public func present(ingested: IngestedText) {
        session?.cancel()
        panel?.orderOut(nil)

        let newSession = PrismCardSession(ingested: ingested)
        self.session = newSession

        let width: CGFloat = 680
        let height: CGFloat = 530
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = mouse.x - width / 2
        var y = mouse.y - height - 24
        if y < visible.minY + 32 {
            y = min(visible.maxY - height - 32, visible.midY - height / 2)
        }
        x = max(visible.minX + 24, min(visible.maxX - width - 24, x))

        // Native macOS titled + resizable + zoomable window with transparent titlebar:
        // gives real traffic lights (Close, Minimize, Maximize), smooth titlebar drag, and edge resize.
        let cardPanel = PrismCardPanel(
            contentRect: NSRect(x: x, y: y, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        cardPanel.title = "Prism"
        cardPanel.titleVisibility = .hidden
        cardPanel.titlebarAppearsTransparent = true
        cardPanel.isOpaque = false
        cardPanel.backgroundColor = .clear
        cardPanel.hasShadow = true
        cardPanel.level = .floating
        cardPanel.isMovableByWindowBackground = true
        cardPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        cardPanel.minSize = NSSize(width: 520, height: 380)
        cardPanel.delegate = self
        cardPanel.onEscape = { [weak self] in
            self?.dismiss()
        }

        let rootView = PrismFloatingCardView(
            session: newSession,
            onTogglePin: { [weak cardPanel] pinned in
                cardPanel?.level = pinned ? .statusBar : .floating
            },
            onToggleZoom: { [weak cardPanel] in
                cardPanel?.zoom(nil)
            }
        )

        cardPanel.contentView = NSHostingView(rootView: rootView)
        self.panel = cardPanel

        NSApp.activate(ignoringOtherApps: true)
        cardPanel.makeKeyAndOrderFront(nil)

        // Immediately kick off L1 Quick Summary!
        newSession.run(tier: .quickSummary, instruction: nil)
    }

    public func windowWillClose(_ notification: Notification) {
        session?.cancel()
        panel = nil
        session = nil
    }

    public func dismiss() {
        session?.cancel()
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        session = nil
    }
}

private final class PrismCardPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        // Only dismiss on Escape if not actively typing in a text field (first Esc resigns field)
        if firstResponder is NSTextView {
            makeFirstResponder(nil)
        } else {
            onEscape?()
        }
    }
}

private struct PrismFloatingCardView: View {
    @Bindable var session: PrismCardSession
    let onTogglePin: (Bool) -> Void
    let onToggleZoom: () -> Void

    private let quickChips: [(title: String, symbol: String, tier: PrismTier, prompt: String)] = [
        ("Diagram", "point.3.connected.trianglepath.dotted", .visualCanvas, "Create a clear Mermaid diagram explaining the architecture, flow, or relationships in this text."),
        ("Visual Card", "sparkles.rectangle.stack", .visualCanvas, "Create a clean, scannable HTML visual comparison/overview card summarizing the key points and structure of this text."),
        ("Explain Simply", "lightbulb", .quickSummary, "Explain this in plain, simple language with a crisp analogy if helpful."),
        ("Action Items", "checklist", .quickSummary, "Extract concrete action items, owners (if mentioned), and open questions as a crisp checklist."),
        ("PT ↔ EN", "globe", .quickSummary, "Translate cleanly: if Portuguese translate to natural English; if English translate to natural Brazilian Portuguese.")
    ]

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)

            if session.showSourcePreview {
                sourceDrawer
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            }

            contentArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
            quickChipsBar
            commandBar
        }
        .background(cardBackdrop)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(session.isTranslucent ? 0.16 : 0.12), lineWidth: 0.75)
                .allowsHitTesting(false)
        )
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var cardBackdrop: some View {
        if session.isTranslucent {
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                Color(red: 0.08, green: 0.09, blue: 0.11).opacity(0.32)
            }
        } else {
            Color(red: 0.10, green: 0.105, blue: 0.125)
        }
    }

    // MARK: - Titlebar (clears macOS native traffic lights on left; fully draggable!)

    private var titleBar: some View {
        HStack(spacing: 10) {
            // Leave room for native macOS Close / Minimize / Maximize traffic lights
            Color.clear.frame(width: 68, height: 1)

            HStack(spacing: 6) {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(prismAccent)
                Text("Prism")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    session.showSourcePreview.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Text("\(session.ingested.sourceAppName) · \(session.ingested.wordCount)w")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    Image(systemName: session.showSourcePreview ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                }
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Toggle original selected text preview")

            Spacer()

            if session.visualArtifact != nil {
                HStack(spacing: 2) {
                    tabPill("Text", active: !session.showVisualTab) {
                        session.showVisualTab = false
                    }
                    tabPill("Visual", active: session.showVisualTab) {
                        session.showVisualTab = true
                    }
                }
                .padding(2)
                .background(Capsule().fill(Color.white.opacity(0.09)))
            }

            // Glass / Solid transparency toggle
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    session.isTranslucent.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: session.isTranslucent ? "circle.lefthalf.filled" : "circle.fill")
                        .font(.system(size: 10.5))
                    Text(session.isTranslucent ? "Glass" : "Solid")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.8))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Toggle translucent glass vs solid background")

            headerIconButton(symbol: "doc.on.doc", help: "Copy Markdown", disabled: session.streamedMarkdown.isEmpty) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(session.streamedMarkdown, forType: .string)
                ToastHUD.shared.show(title: "Copied Prism Output", symbolName: "doc.on.clipboard.fill")
            }

            headerIconButton(
                symbol: session.isPinned ? "pin.fill" : "pin",
                tint: session.isPinned ? prismAccent : .white.opacity(0.78),
                help: session.isPinned ? "Unpin from top" : "Pin above all windows"
            ) {
                session.isPinned.toggle()
                onTogglePin(session.isPinned)
            }

            headerIconButton(
                symbol: "arrow.up.left.and.arrow.down.right",
                help: "Maximize / Restore window"
            ) {
                onToggleZoom()
            }
        }
        .padding(.trailing, 14)
        .frame(height: 44)
        .background(WindowDragHandleView())
    }

    private func headerIconButton(
        symbol: String,
        tint: Color = .white.opacity(0.78),
        help: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(disabled ? .white.opacity(0.25) : tint)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
    }

    private func tabPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(active ? .white : .white.opacity(0.68))
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(active ? prismAccent : Color.clear))
        }
        .buttonStyle(.plain)
    }

    private var sourceDrawer: some View {
        ScrollView {
            Text(session.ingested.text)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.74))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(14)
        }
        .frame(maxHeight: 110)
        .background(Color.black.opacity(0.24))
    }

    // MARK: - Main Content Area

    @ViewBuilder
    private var contentArea: some View {
        if let error = session.errorMessage {
            VStack(alignment: .leading, spacing: 12) {
                Label("Harness Error", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(MiniBoxTheme.signalAmber)
                Text(error)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.84))
                    .textSelection(.enabled)
                Button("Retry") {
                    session.run(tier: session.selectedTier, instruction: session.activeQuestion)
                }
                .buttonStyle(.borderedProminent)
                .tint(prismAccent)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(20)
        } else if session.showVisualTab, let artifact = session.visualArtifact {
            PrismVisualCanvasView(artifact: artifact)
                .padding(14)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let question = session.activeQuestion {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(prismAccent)
                            Text(question)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(prismAccent.opacity(0.14))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(prismAccent.opacity(0.32), lineWidth: 0.75)
                        )
                    }

                    if session.streamedMarkdown.isEmpty && session.isRunning {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text(session.liveStatus.isEmpty
                                ? "Running \(PrismConfigStore.shared.routing[session.selectedTier].badgeLabel)…"
                                : session.liveStatus)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                        .padding(.vertical, 12)
                    } else {
                        PrismMarkdownView(markdown: session.streamedMarkdown, accent: prismAccent)
                    }

                    if let metrics = session.lastMetrics, !session.isRunning {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(MiniBoxTheme.signalGreen)
                                .frame(width: 5.5, height: 5.5)
                            Text(metrics)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.50))
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(20)
            }
        }
    }

    // MARK: - Quick Chips & Command Input

    private var quickChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(quickChips, id: \.title) { chip in
                    Button {
                        session.commandText = ""
                        session.run(tier: chip.tier, instruction: chip.prompt)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: chip.symbol)
                                .font(.system(size: 10))
                            Text(chip.title)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.white.opacity(0.86))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.11), lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isRunning)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private var commandBar: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(PrismTier.allCases) { tier in
                    Button {
                        session.selectedTier = tier
                    } label: {
                        Text("\(tier.label) (\(PrismConfigStore.shared.routing[tier].badgeLabel))")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(session.selectedTier.shortLabel)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(session.selectedTier == .agentAction ? MiniBoxTheme.vermilion : prismAccent.opacity(0.28))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7)
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            TextField("Ask anything, diagram it, or run an MCP action…", text: $session.commandText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .onSubmit {
                    submitCommand()
                }

            if session.isRunning {
                Button {
                    session.cancel()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(MiniBoxTheme.vermilion)
                }
                .buttonStyle(.plain)
                .help("Stop generation")
            } else {
                Button {
                    submitCommand()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(session.commandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? .white.opacity(0.25)
                            : prismAccent)
                }
                .buttonStyle(.plain)
                .disabled(session.commandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("Send (Return)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color.black.opacity(session.isTranslucent ? 0.24 : 0.34))
    }

    private func submitCommand() {
        let prompt = session.commandText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        session.commandText = ""
        let lower = prompt.lowercased()
        let wantsVisual = lower.contains("diagram") || lower.contains("mermaid") || lower.contains("fluxo") || lower.contains("chart") || lower.contains("visual")
        let targetTier: PrismTier = (wantsVisual && session.selectedTier == .quickSummary) ? .visualCanvas : session.selectedTier
        session.run(tier: targetTier, instruction: prompt)
    }
}

// MARK: - Native Draggable Titlebar Surface

private struct WindowDragHandleView: NSViewRepresentable {
    func makeNSView(context: Context) -> DragRegionNSView { DragRegionNSView() }
    func updateNSView(_ nsView: DragRegionNSView, context: Context) {}

    final class DragRegionNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.zoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }
}

// MARK: - Clean Native Block Markdown Renderer

private enum MarkdownBlock: Identifiable {
    case tldr(String)
    case heading(level: Int, text: String)
    case bullet(String)
    case numbered(index: String, text: String)
    case codeBlock(lang: String, code: String)
    case paragraph(String)

    var id: String {
        switch self {
        case .tldr(let s): return "tldr:\(s)"
        case .heading(let l, let s): return "h\(l):\(s)"
        case .bullet(let s): return "b:\(s)"
        case .numbered(let i, let s): return "n\(i):\(s)"
        case .codeBlock(let l, let c): return "c\(l):\(c.prefix(32))"
        case .paragraph(let s): return "p:\(s)"
        }
    }
}

private struct PrismMarkdownView: View {
    let markdown: String
    let accent: Color

    var body: some View {
        let blocks = parseBlocks(markdown)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .tldr(let text):
                    VStack(alignment: .leading, spacing: 4) {
                        Text("TL;DR")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(accent)
                        Text(inlineMarkdown(text))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.95))
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(accent.opacity(0.35), lineWidth: 0.8)
                    )

                case .heading(let level, let text):
                    Text(inlineMarkdown(text))
                        .font(.system(size: level == 1 ? 16 : (level == 2 ? 14.5 : 13.5), weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.top, 4)
                        .textSelection(.enabled)

                case .bullet(let text):
                    HStack(alignment: .top, spacing: 9) {
                        Circle()
                            .fill(accent)
                            .frame(width: 5, height: 5)
                            .padding(.top, 7)
                        Text(inlineMarkdown(text))
                            .font(.system(size: 13.2))
                            .foregroundStyle(.white.opacity(0.90))
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                case .numbered(let idx, let text):
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(idx).")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(accent)
                            .frame(minWidth: 18, alignment: .trailing)
                            .padding(.top, 1)
                        Text(inlineMarkdown(text))
                            .font(.system(size: 13.2))
                            .foregroundStyle(.white.opacity(0.90))
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                case .codeBlock(let lang, let code):
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(lang.isEmpty ? "code" : lang)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.55))
                            Spacer()
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(code, forType: .string)
                                ToastHUD.shared.show(title: "Copied Code", symbolName: "doc.on.clipboard.fill")
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.05))

                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(code)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.88))
                                .textSelection(.enabled)
                                .padding(10)
                        }
                    }
                    .background(Color.black.opacity(0.32))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7)
                    )

                case .paragraph(let text):
                    Text(inlineMarkdown(text))
                        .font(.system(size: 13.2))
                        .foregroundStyle(.white.opacity(0.90))
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func inlineMarkdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }

    private func parseBlocks(_ raw: String) -> [MarkdownBlock] {
        let lines = raw.components(separatedBy: .newlines)
        var blocks: [MarkdownBlock] = []
        var idx = 0

        while idx < lines.count {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                idx += 1
                continue
            }

            // Fenced code block
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                idx += 1
                var codeLines: [String] = []
                while idx < lines.count && !lines[idx].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[idx])
                    idx += 1
                }
                if idx < lines.count { idx += 1 }
                blocks.append(.codeBlock(lang: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // TL;DR callout detection (handles "**TL;DR:** ...", "- **TL;DR:** ...", "TL;DR: ...")
            let strippedForTLDR = trimmed
                .replacingOccurrences(of: "^[-*•]\\s*", with: "", options: .regularExpression)
            if let range = strippedForTLDR.range(of: "^\\*{0,2}TL;?DR:?\\*{0,2}:?\\s*", options: [.regularExpression, .caseInsensitive]) {
                let body = String(strippedForTLDR[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !body.isEmpty {
                    blocks.append(.tldr(body))
                    idx += 1
                    continue
                }
            }

            // Headings
            if trimmed.hasPrefix("### ") {
                blocks.append(.heading(level: 3, text: String(trimmed.dropFirst(4))))
                idx += 1
                continue
            }
            if trimmed.hasPrefix("## ") {
                blocks.append(.heading(level: 2, text: String(trimmed.dropFirst(3))))
                idx += 1
                continue
            }
            if trimmed.hasPrefix("# ") {
                blocks.append(.heading(level: 1, text: String(trimmed.dropFirst(2))))
                idx += 1
                continue
            }

            // Bullets
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                blocks.append(.bullet(String(trimmed.dropFirst(2))))
                idx += 1
                continue
            }

            // Numbered list
            if let dot = trimmed.firstIndex(of: "."),
               dot > trimmed.startIndex,
               trimmed[..<dot].allSatisfy(\.isNumber),
               trimmed.index(after: dot) < trimmed.endIndex,
               trimmed[trimmed.index(after: dot)] == " " {
                let num = String(trimmed[..<dot])
                let rest = String(trimmed[trimmed.index(dot, offsetBy: 2)...])
                blocks.append(.numbered(index: num, text: rest))
                idx += 1
                continue
            }

            // Regular paragraph (merge consecutive plain lines)
            var paraLines = [trimmed]
            idx += 1
            while idx < lines.count {
                let next = lines[idx].trimmingCharacters(in: .whitespaces)
                if next.isEmpty || next.hasPrefix("#") || next.hasPrefix("- ") || next.hasPrefix("* ") || next.hasPrefix("```") {
                    break
                }
                paraLines.append(next)
                idx += 1
            }
            blocks.append(.paragraph(paraLines.joined(separator: " ")))
        }

        return blocks
    }
}
