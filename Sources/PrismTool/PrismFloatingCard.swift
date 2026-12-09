import AppKit
import MiniBoxCore
import Observation
import SwiftUI

@MainActor
@Observable
public final class PrismCardSession {
    public var ingested: IngestedText
    public var selectedTier: PrismTier = .quickSummary
    public var commandText: String = ""
    public var streamedMarkdown: String = ""
    public var visualArtifact: PrismVisualArtifact?
    public var showVisualTab: Bool = false
    public var isRunning: Bool = false
    public var errorMessage: String?
    public var lastMetrics: String?
    public var isPinned: Bool = false
    public var showSourcePreview: Bool = false

    private var activeTask: Task<Void, Never>?

    public init(ingested: IngestedText) {
        self.ingested = ingested
    }

    public func run(tier: PrismTier? = nil, instruction: String? = nil) {
        activeTask?.cancel()
        let effectiveTier = tier ?? selectedTier
        selectedTier = effectiveTier
        let profile = PrismConfigStore.shared.routing[effectiveTier]

        isRunning = true
        errorMessage = nil
        streamedMarkdown = ""
        if effectiveTier == .visualCanvas {
            visualArtifact = nil
        }

        let sourceText = ingested.text
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await PrismHarnessRunner.shared.run(
                    tier: effectiveTier,
                    profile: profile,
                    selectedText: sourceText,
                    instruction: instruction
                ) { partial in
                    Task { @MainActor [weak self] in
                        self?.streamedMarkdown = partial
                    }
                }
                guard !Task.isCancelled else { return }
                self.streamedMarkdown = result.cleanedMarkdown
                self.visualArtifact = result.visualArtifact
                if result.visualArtifact != nil {
                    self.showVisualTab = true
                }
                self.lastMetrics = "\(result.profile.badgeLabel) · TTFT \(result.ttftMs)ms · \(result.totalMs)ms"
                self.isRunning = false
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.isRunning = false
            }
        }
    }

    public func cancel() {
        activeTask?.cancel()
        activeTask = nil
        isRunning = false
    }
}

@MainActor
public final class PrismFloatingCardController {
    private var panel: PrismCardPanel?
    private var session: PrismCardSession?

    public init() {}

    public func present(ingested: IngestedText) {
        session?.cancel()
        panel?.orderOut(nil)

        let newSession = PrismCardSession(ingested: ingested)
        self.session = newSession

        let width: CGFloat = 600
        let height: CGFloat = 470
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = mouse.x - width / 2
        var y = mouse.y - height - 24
        if y < visible.minY + 24 {
            y = min(visible.maxY - height - 24, visible.midY - height / 2)
        }
        x = max(visible.minX + 18, min(visible.maxX - width - 18, x))

        let cardPanel = PrismCardPanel(
            contentRect: NSRect(x: x, y: y, width: width, height: height),
            styleMask: [.borderless, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        cardPanel.isOpaque = false
        cardPanel.backgroundColor = .clear
        cardPanel.hasShadow = true
        cardPanel.level = .floating
        cardPanel.isMovableByWindowBackground = true
        cardPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        cardPanel.minSize = NSSize(width: 480, height: 340)
        cardPanel.onEscape = { [weak self] in
            self?.dismiss()
        }

        let rootView = PrismFloatingCardView(
            session: newSession,
            onTogglePin: { [weak cardPanel] pinned in
                cardPanel?.level = pinned ? .statusBar : .floating
            },
            onClose: { [weak self] in
                self?.dismiss()
            }
        )

        cardPanel.contentView = NSHostingView(rootView: rootView)
        self.panel = cardPanel

        NSApp.activate(ignoringOtherApps: true)
        cardPanel.makeKeyAndOrderFront(nil)

        // Immediately kick off L1 Quick Summary!
        newSession.run(tier: .quickSummary, instruction: nil)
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
        onEscape?()
    }
}

private struct PrismFloatingCardView: View {
    @Bindable var session: PrismCardSession
    let onTogglePin: (Bool) -> Void
    let onClose: () -> Void

    private let quickChips: [(title: String, symbol: String, tier: PrismTier, prompt: String)] = [
        ("Diagram", "point.3.connected.trianglepath.dotted", .visualCanvas, "Create a clear Mermaid diagram explaining the architecture, flow, or relationships in this text."),
        ("Visual Card", "sparkles.rectangle.stack", .visualCanvas, "Create a clean, scannable HTML visual comparison/overview card summarizing the key points and structure of this text."),
        ("Explain Simply", "lightbulb", .quickSummary, "Explain this in plain, simple language with a crisp analogy if helpful."),
        ("Action Items", "checklist", .quickSummary, "Extract concrete action items, owners (if mentioned), and open questions as a crisp checklist."),
        ("PT ↔ EN", "globe", .quickSummary, "Translate cleanly: if Portuguese translate to natural English; if English translate to natural Brazilian Portuguese.")
    ]

    var body: some View {
        VStack(spacing: 0) {
            topBar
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
        .miniAppFloatingCard(cornerRadius: 14, showsDragHandle: true, darkChrome: true)
        .preferredColorScheme(.dark)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(MiniBoxTheme.vermilion)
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
                .foregroundStyle(.white.opacity(0.72))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)

            Spacer()

            if session.visualArtifact != nil {
                HStack(spacing: 2) {
                    tabPill("Summary", active: !session.showVisualTab) {
                        session.showVisualTab = false
                    }
                    tabPill("Visual", active: session.showVisualTab) {
                        session.showVisualTab = true
                    }
                }
                .padding(2)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(session.streamedMarkdown, forType: .string)
                ToastHUD.shared.show(title: "Copied Prism Output", symbolName: "doc.on.clipboard.fill")
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .disabled(session.streamedMarkdown.isEmpty)
            .help("Copy Markdown")

            Button {
                session.isPinned.toggle()
                onTogglePin(session.isPinned)
            } label: {
                Image(systemName: session.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11.5))
                    .foregroundStyle(session.isPinned ? MiniBoxTheme.vermilion : .white.opacity(0.75))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Pin on top")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func tabPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(active ? .white : .white.opacity(0.65))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(active ? MiniBoxTheme.vermilion : Color.clear))
        }
        .buttonStyle(.plain)
    }

    private var sourceDrawer: some View {
        ScrollView {
            Text(session.ingested.text)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.70))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(12)
        }
        .frame(maxHeight: 96)
        .background(Color.black.opacity(0.22))
    }

    @ViewBuilder
    private var contentArea: some View {
        if let error = session.errorMessage {
            VStack(alignment: .leading, spacing: 10) {
                Label("Harness Error", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MiniBoxTheme.signalAmber)
                Text(error)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .textSelection(.enabled)
                Button("Retry") {
                    session.run(tier: session.selectedTier, instruction: session.commandText.isEmpty ? nil : session.commandText)
                }
                .buttonStyle(.borderedProminent)
                .tint(MiniBoxTheme.vermilion)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(16)
        } else if session.showVisualTab, let artifact = session.visualArtifact {
            PrismVisualCanvasView(artifact: artifact)
                .padding(12)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if session.streamedMarkdown.isEmpty && session.isRunning {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Running \(PrismConfigStore.shared.routing[session.selectedTier].badgeLabel)…")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                        .padding(.top, 8)
                    } else {
                        Text(attributedMarkdown(session.streamedMarkdown))
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let metrics = session.lastMetrics, !session.isRunning {
                        Text(metrics)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.45))
                            .padding(.top, 6)
                    }
                }
                .padding(16)
            }
        }
    }

    private var quickChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(quickChips, id: \.title) { chip in
                    Button {
                        session.commandText = ""
                        session.run(tier: chip.tier, instruction: chip.prompt)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: chip.symbol)
                                .font(.system(size: 10))
                            Text(chip.title)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.white.opacity(0.84))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.08))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isRunning)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
    }

    private var commandBar: some View {
        HStack(spacing: 8) {
            // Live Tier selector pill (L1 Fast / L2 Visual / L3 Agent)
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
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(session.selectedTier == .agentAction ? MiniBoxTheme.vermilion : Color.white.opacity(0.11))
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            TextField("Ask anything, diagram it, or run an MCP action…", text: $session.commandText)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(.white)
                .onSubmit {
                    submitCommand()
                }

            if session.isRunning {
                Button {
                    session.cancel()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(MiniBoxTheme.vermilion)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    submitCommand()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(session.commandText.isEmpty ? .white.opacity(0.28) : MiniBoxTheme.vermilion)
                }
                .buttonStyle(.plain)
                .disabled(session.commandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.26))
    }

    private func submitCommand() {
        let prompt = session.commandText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        // Auto-promote to L2 Visual if user asks for a diagram/chart while on L1
        let lower = prompt.lowercased()
        let wantsVisual = lower.contains("diagram") || lower.contains("mermaid") || lower.contains("fluxo") || lower.contains("chart") || lower.contains("visual")
        let targetTier: PrismTier = (wantsVisual && session.selectedTier == .quickSummary) ? .visualCanvas : session.selectedTier
        session.run(tier: targetTier, instruction: prompt)
    }

    private func attributedMarkdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}
