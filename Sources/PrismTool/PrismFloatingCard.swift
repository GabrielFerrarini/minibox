import AppKit
import MiniBoxCore
import Observation
import SwiftUI

private let prismAccent = Color(red: 0.36, green: 0.44, blue: 0.96)
private let prismAccentNS = NSColor(srgbRed: 0.36, green: 0.44, blue: 0.96, alpha: 1)

public struct PrismConversationTurn: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let prompt: String?
    public var markdown: String
    public var visualArtifact: PrismVisualArtifact?
    public var status: String
    public var metrics: String?
    public var error: String?
    public var isRunning: Bool
    public let tier: PrismTier

    public init(
        id: UUID = UUID(),
        prompt: String?,
        markdown: String = "",
        visualArtifact: PrismVisualArtifact? = nil,
        status: String = "",
        metrics: String? = nil,
        error: String? = nil,
        isRunning: Bool = true,
        tier: PrismTier
    ) {
        self.id = id
        self.prompt = prompt
        self.markdown = markdown
        self.visualArtifact = visualArtifact
        self.status = status
        self.metrics = metrics
        self.error = error
        self.isRunning = isRunning
        self.tier = tier
    }

    public var firstCodeBlock: String? {
        let lines = markdown.components(separatedBy: .newlines)
        var i = 0
        while i < lines.count {
            if lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                i += 1
                var code: [String] = []
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[i])
                    i += 1
                }
                let joined = code.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                return joined.isEmpty ? nil : joined
            }
            i += 1
        }
        return nil
    }
}

@MainActor
@Observable
public final class PrismCardSession {
    public static let glassModeDefaultsKey = "minibox.prism.glassMode"

    public var ingested: IngestedText
    public var selectedTier: PrismTier = .quickSummary
    public var commandText: String = ""
    public var turns: [PrismConversationTurn] = []
    public var activeVisualArtifact: PrismVisualArtifact?
    public var showVisualTab: Bool = false
    public var isPinned: Bool = false
    public var showSourcePreview: Bool = false
    public var isTranslucent: Bool {
        didSet {
            UserDefaults.standard.set(isTranslucent, forKey: Self.glassModeDefaultsKey)
        }
    }

    public var isRunning: Bool {
        turns.contains(where: \.isRunning)
    }

    public var latestMarkdown: String {
        turns.last(where: { !$0.markdown.isEmpty })?.markdown ?? ""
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
        let normalizedPrompt = (trimmedInstruction?.isEmpty == false) ? trimmedInstruction : nil

        // Capture completed prior turns for real multi-turn conversation context
        let priorContext: [(question: String, answer: String)] = turns.compactMap { turn in
            guard !turn.markdown.isEmpty, turn.error == nil else { return nil }
            let q = turn.prompt ?? "Summarize the selected text."
            return (q, turn.markdown)
        }

        let newTurn = PrismConversationTurn(
            prompt: normalizedPrompt,
            status: "Connecting to \(profile.badgeLabel)…",
            isRunning: true,
            tier: effectiveTier
        )
        let turnID = newTurn.id
        turns.append(newTurn)
        showVisualTab = false

        let sourceText = ingested.text
        activeTask = Task { @MainActor [weak self] in
            guard let strongSelf = self else { return }
            do {
                let result = try await PrismHarnessRunner.shared.run(
                    tier: effectiveTier,
                    profile: profile,
                    selectedText: sourceText,
                    instruction: normalizedPrompt,
                    priorTurns: priorContext,
                    onStatus: { [weak strongSelf] status in
                        Task { @MainActor in
                            strongSelf?.updateTurn(id: turnID) { $0.status = status }
                        }
                    },
                    onPartial: { [weak strongSelf] partial in
                        Task { @MainActor in
                            strongSelf?.updateTurn(id: turnID) { $0.markdown = partial }
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                strongSelf.updateTurn(id: turnID) { turn in
                    turn.markdown = result.cleanedMarkdown
                    turn.visualArtifact = result.visualArtifact
                    turn.status = ""
                    turn.metrics = "\(result.profile.badgeLabel) · TTFT \(result.ttftMs)ms · \(result.totalMs)ms"
                    turn.isRunning = false
                }
                if let artifact = result.visualArtifact {
                    strongSelf.activeVisualArtifact = artifact
                    strongSelf.showVisualTab = true
                }
            } catch {
                guard !Task.isCancelled else { return }
                strongSelf.updateTurn(id: turnID) { turn in
                    turn.status = ""
                    turn.error = error.localizedDescription
                    turn.isRunning = false
                }
            }
        }
    }

    public func retryTurn(_ turn: PrismConversationTurn) {
        turns.removeAll(where: { $0.id == turn.id })
        run(tier: turn.tier, instruction: turn.prompt)
    }

    public func cancel() {
        activeTask?.cancel()
        activeTask = nil
        for i in turns.indices where turns[i].isRunning {
            turns[i].isRunning = false
            turns[i].status = ""
        }
    }

    private func updateTurn(id: UUID, _ mutate: (inout PrismConversationTurn) -> Void) {
        guard let idx = turns.firstIndex(where: { $0.id == id }) else { return }
        mutate(&turns[idx])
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

        let width: CGFloat = 700
        let height: CGFloat = 560
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = mouse.x - width / 2
        var y = mouse.y - height - 24
        if y < visible.minY + 32 {
            y = min(visible.maxY - height - 32, visible.midY - height / 2)
        }
        x = max(visible.minX + 24, min(visible.maxX - width - 24, x))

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
        // CRITICAL: Keep false so dragging over text ALWAYS selects text cleanly!
        // Window dragging is handled explicitly by WindowDragHandleView in the top titlebar.
        cardPanel.isMovableByWindowBackground = false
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

    // MARK: - Native Draggable Titlebar

    private var titleBar: some View {
        HStack(spacing: 10) {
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

            if session.activeVisualArtifact != nil {
                HStack(spacing: 2) {
                    tabPill("Thread", active: !session.showVisualTab) {
                        session.showVisualTab = false
                    }
                    tabPill("Visual", active: session.showVisualTab) {
                        session.showVisualTab = true
                    }
                }
                .padding(2)
                .background(Capsule().fill(Color.white.opacity(0.09)))
            }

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

            headerIconButton(symbol: "doc.on.doc", help: "Copy latest response", disabled: session.latestMarkdown.isEmpty) {
                copyText(session.latestMarkdown, title: "Copied Latest Response")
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
            SelectableMarkdownView(markdown: "```\n\(session.ingested.text)\n```", accent: prismAccentNS)
                .padding(12)
        }
        .frame(maxHeight: 116)
        .background(Color.black.opacity(0.24))
    }

    // MARK: - Conversation Thread Area (Native NSTextView Selection!)

    @ViewBuilder
    private var contentArea: some View {
        if session.showVisualTab, let artifact = session.activeVisualArtifact {
            PrismVisualCanvasView(artifact: artifact)
                .padding(14)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(session.turns) { turn in
                            turnCard(turn)
                                .id(turn.id)
                        }
                    }
                    .padding(18)
                }
                .onChange(of: session.turns.count) { _, _ in
                    if let lastID = session.turns.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    private func turnCard(_ turn: PrismConversationTurn) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let prompt = turn.prompt {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "person.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(prismAccent)
                        .padding(.top, 3)
                    SelectableMarkdownView(markdown: prompt, accent: prismAccentNS)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(prismAccent.opacity(0.14))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(prismAccent.opacity(0.30), lineWidth: 0.75)
                )
            }

            if let error = turn.error {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Harness Error", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(MiniBoxTheme.signalAmber)
                    SelectableMarkdownView(markdown: error, accent: prismAccentNS)
                    Button("Retry") {
                        session.retryTurn(turn)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(prismAccent)
                    .controlSize(.small)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.orange.opacity(0.10)))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    if turn.markdown.isEmpty && turn.isRunning {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text(turn.status.isEmpty ? "Running…" : turn.status)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                        .padding(.vertical, 6)
                    } else {
                        SelectableMarkdownView(markdown: turn.markdown, accent: prismAccentNS)
                    }

                    // Per-turn footer: metrics + quick Copy Text / Copy Code / Open Visual buttons
                    if !turn.isRunning && !turn.markdown.isEmpty {
                        HStack(spacing: 8) {
                            if let metrics = turn.metrics {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(MiniBoxTheme.signalGreen)
                                        .frame(width: 5, height: 5)
                                    Text(metrics)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.48))
                                        .lineLimit(1)
                                }
                            }

                            Spacer(minLength: 8)

                            if let artifact = turn.visualArtifact {
                                turnActionPill("Open Visual", symbol: "sparkles.rectangle.stack") {
                                    session.activeVisualArtifact = artifact
                                    session.showVisualTab = true
                                }
                            }

                            if let code = turn.firstCodeBlock {
                                turnActionPill("Copy Code", symbol: "chevron.left.forwardslash.chevron.right") {
                                    copyText(code, title: "Copied Code Block")
                                }
                            }

                            turnActionPill("Copy", symbol: "doc.on.doc") {
                                copyText(turn.markdown, title: "Copied Response")
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(session.isTranslucent ? 0.045 : 0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7)
                )
            }
        }
    }

    private func turnActionPill(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.78))
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6))
        }
        .buttonStyle(.plain)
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

            TextField("Ask a follow-up, diagram it, or run an MCP action…", text: $session.commandText)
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

    private func copyText(_ text: String, title: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUD.shared.show(title: title, symbolName: "doc.on.clipboard.fill", accent: MiniBoxTheme.signalGreen)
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
