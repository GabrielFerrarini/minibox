import AppKit
import Carbon.HIToolbox
import MiniBoxCore
import SwiftUI

@MainActor
public final class PrismMiniApp: MiniApp {
    public static let clipboardActionID = "prism.clipboard"
    public static let sendToTickerActionID = "prism.send-to-ticker"
    public static let audioBriefActionID = "prism.audiobrief"
    public static let audioToggleActionID = "prism.audiobrief.toggle"
    public static let reopenHistoryActionID = "prism.history"
    public static let tickerTTLDefaultsKey = "minibox.prism.tickerStreamTTLMinutes"
    public static let defaultTickerTTLMinutes = 45

    public let id = "prism"
    public let name = "Prism"
    public let tagline = "Interactive AI studio: instant summary card, Vision, De-Slop, 30s neural Audio Briefs & per-item memory."
    public let symbolName = "diamond.fill"
    /// Prism's own signature accent (Electric Indigo) — expresses its own identity while converging on MiniBoxContainer.
    public let accentColor = Color(red: 0.36, green: 0.44, blue: 0.96)
    public let category: MiniAppCategory = .text
    public let defaultHotkey: HotkeyDescriptor? = HotkeyDescriptor(
        keyCode: UInt32(kVK_ANSI_E),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )
    /// Global shortcut ⌘⇧E opens the floating Prism Card directly instead of popping a duplicate standalone window.
    public let supportsStandaloneWindow = false

    public let audioConfig: AudioBriefConfigStore
    public let speechEngine: SpeechEngine
    public let audioHUDController: AudioBriefPlayerHUDController

    private let cardController = PrismFloatingCardController()
    private var pendingAudioSessionID: UUID?
    private var audioRecordSessionMap: [UUID: UUID] = [:]

    public private(set) var lastHandledImage: IngestedText?
    public private(set) var lastHandledImageInstruction: String?

    public init(
        audioConfig: AudioBriefConfigStore = .shared
    ) {
        self.audioConfig = audioConfig
        let engine = SpeechEngine()
        self.speechEngine = engine
        self.audioHUDController = AudioBriefPlayerHUDController(
            speechEngine: engine,
            config: audioConfig
        )

        _ = PrismConfigStore.shared
        _ = PrismSessionStore.shared

        cardController.onTriggerAudioBrief = { [weak self] text, source, sessionID in
            self?.briefText(text, source: source, sessionID: sessionID)
        }

        audioHUDController.onBriefRecorded = { [weak self] record in
            guard let self else { return }
            if let existingSessionID = self.pendingAudioSessionID {
                self.audioRecordSessionMap[record.id] = existingSessionID
            } else {
                let saved = PrismSessionStore.shared.recordAudioBriefSession(
                    originalText: record.originalText,
                    sourceAppName: record.sourceAppName,
                    spokenScript: record.script,
                    audioFilePath: record.audioFilePath,
                    languageBadge: record.languageBadge
                )
                self.audioRecordSessionMap[record.id] = saved.id
            }
        }

        audioHUDController.onBriefAudioSaved = { [weak self] record, url in
            guard let self else { return }
            if let sessionID = self.audioRecordSessionMap[record.id] ?? self.pendingAudioSessionID {
                PrismSessionStore.shared.attachAudioFile(url, toSessionID: sessionID)
            }
        }

        MiniBoxHandoff.shared.onImageForAnalysis = { [weak self] payload in
            self?.analyzeImage(payload)
        }

        MiniBoxHandoff.shared.onTextForPrism = { [weak self] entity in
            let text = entity.combinedText
            guard !text.isEmpty else { return }
            self?.presentCard(for: text, source: entity.sourceName)
        }

        MiniBoxHandoff.shared.onTextForAudioBrief = { [weak self] entity in
            let text = entity.combinedText
            guard !text.isEmpty else { return }
            self?.briefText(text, source: entity.sourceName)
        }

        MiniBoxHandoff.shared.registerEntityAction(
            MiniBoxEntityAction(
                id: "prism.open",
                targetAppID: "prism",
                title: "Ask Prism",
                symbolName: "diamond.fill",
                acceptedKinds: [.text, .link]
            ) { [weak self] entity in
                let text = entity.combinedText
                guard !text.isEmpty else { return }
                self?.presentCard(for: text, source: entity.sourceName)
            }
        )

        MiniBoxHandoff.shared.registerEntityAction(
            MiniBoxEntityAction(
                id: "prism.vision",
                targetAppID: "prism",
                title: "Ask Prism Vision",
                symbolName: "sparkles",
                acceptedKinds: [.image]
            ) { [weak self] entity in
                guard let png = entity.pngData, !png.isEmpty else { return }
                self?.analyzeImage(
                    ImageHandoffPayload(
                        pngData: png,
                        pixelWidth: entity.pixelWidth ?? 0,
                        pixelHeight: entity.pixelHeight ?? 0,
                        sourceName: entity.sourceName
                    )
                )
            }
        )

        MiniBoxHandoff.shared.registerEntityAction(
            MiniBoxEntityAction(
                id: "prism.audiobrief",
                targetAppID: "prism",
                title: "Listen (Audio Brief)",
                symbolName: "waveform",
                acceptedKinds: [.text, .link]
            ) { [weak self] entity in
                let text = entity.combinedText
                guard !text.isEmpty else { return }
                self?.briefText(text, source: entity.sourceName)
            }
        )

        registerMCPTools()
        registerSearchProvider()
    }

    private func registerMCPTools() {
        MiniBoxMCPRegistry.shared.register(
            MiniBoxMCPTool(
                name: "prism_open",
                ownerAppID: "prism",
                description: "Open a live floating Prism comprehension card on the user's screen with text or an AI report (optionally running an initial instruction like a diagram or De-Slop).",
                inputSchemaJSON: #"{"type":"object","properties":{"text":{"type":"string","description":"Text or report to open in Prism."},"source":{"type":"string","description":"Origin agent or app label (default: AI Agent)."},"instruction":{"type":"string","description":"Optional instruction to run immediately on the text."}},"required":["text"]}"#
            ) { [weak self] argsJSON in
                let args = MiniBoxMCPRegistry.decodeArguments(argsJSON)
                let text = (args["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !text.isEmpty else { return ("Error: 'text' is required.", true) }
                let source = (args["source"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let instruction = (args["instruction"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let self {
                    let ingested = IngestedText(
                        text: text,
                        sourceAppName: (source?.isEmpty == false ? source! : "AI Agent"),
                        method: "MCP"
                    )
                    if NSApp != nil {
                        self.cardController.present(
                            ingested: ingested,
                            initialInstruction: (instruction?.isEmpty == false ? instruction : nil)
                        )
                    }
                }
                return ("Opened Prism Card (\(text.count) chars).", false)
            }
        )

        MiniBoxMCPRegistry.shared.register(
            MiniBoxMCPTool(
                name: "prism_latest",
                ownerAppID: "prism",
                description: "List the user's recent Prism comprehension sessions (titles, IDs, source apps, and saved per-item memories) so agents can build on what the user was just reading.",
                inputSchemaJSON: #"{"type":"object","properties":{"limit":{"type":"integer","description":"Maximum sessions to return (default 5, max 20)."},"query":{"type":"string","description":"Optional search filter."}}}"#
            ) { argsJSON in
                let args = MiniBoxMCPRegistry.decodeArguments(argsJSON)
                let limit = min(20, max(1, (args["limit"] as? Int) ?? 5))
                let query = (args["query"] as? String) ?? ""
                let items = Array(PrismSessionStore.shared.filteredIndex(query: query).prefix(limit))
                let iso = ISO8601DateFormatter()
                let rows: [[String: Any]] = items.map { s in
                    [
                        "id": s.id.uuidString,
                        "title": s.title,
                        "source": s.sourceAppName,
                        "preview": s.preview,
                        "memory_summary": s.memorySummary,
                        "turns": s.turnCount,
                        "pinned": s.isPinned,
                        "updated_at": iso.string(from: s.updatedAt)
                    ]
                }
                let payload: [String: Any] = ["count": rows.count, "sessions": rows]
                if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]),
                   let str = String(data: data, encoding: .utf8) {
                    return (str, false)
                }
                return ("{\"sessions\":[]}", false)
            }
        )

        MiniBoxMCPRegistry.shared.register(
            MiniBoxMCPTool(
                name: "audiobrief_speak",
                ownerAppID: "prism",
                description: "Deliver a 30-second spoken neural Audio Brief directly on the user's Mac speakers (great for verbally summarizing a completed long-running agent task or report).",
                inputSchemaJSON: #"{"type":"object","properties":{"text":{"type":"string","description":"Text or report to condense and speak aloud."},"source":{"type":"string","description":"Sender/agent name (default: AI Agent)."},"direct_read":{"type":"boolean","description":"If true, speaks the exact text verbatim without LLM condensation (default: false)."}},"required":["text"]}"#
            ) { [weak self] argsJSON in
                let args = MiniBoxMCPRegistry.decodeArguments(argsJSON)
                let text = (args["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !text.isEmpty else { return ("Error: 'text' is required.", true) }
                let source = (args["source"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let direct = (args["direct_read"] as? Bool) ?? false
                self?.briefText(
                    text,
                    source: (source?.isEmpty == false ? source! : "AI Agent"),
                    directRead: direct
                )
                return ("Started Audio Brief (\(direct ? "direct read" : "condensed"), \(text.count) chars).", false)
            }
        )
    }

    private func registerSearchProvider() {
        MiniBoxCommandSearch.shared.registerProvider(id: "prism") { [weak self] query in
            var results: [MiniBoxSearchResult] = []
            let accent = Color(red: 0.36, green: 0.44, blue: 0.96)

            for item in PrismSessionStore.shared.index.prefix(30) {
                let extra = "\(item.sourceAppName) \(item.memorySummary) \(item.preview)"
                if let score = MiniBoxCommandSearch.matchScore(
                    query: query,
                    title: item.title,
                    subtitle: item.memorySummary.isEmpty ? item.preview : item.memorySummary,
                    extra: extra
                ) {
                    let sid = item.id
                    results.append(
                        MiniBoxSearchResult(
                            id: "prism.session.\(sid.uuidString)",
                            title: item.title,
                            subtitle: "\(item.sourceAppName) · \(item.turnCount) turn\(item.turnCount == 1 ? "" : "s")\(item.memorySummary.isEmpty ? "" : " · \(item.memorySummary)")",
                            category: .prism,
                            symbolName: item.hasImage ? "photo.fill" : (item.hasVisual ? "wand.and.stars" : "diamond.fill"),
                            accent: accent,
                            badge: item.isPinned ? "Pinned" : nil,
                            score: score + (item.isPinned ? 6 : 0)
                        ) { [weak self] in
                            self?.openSavedSession(id: sid)
                        }
                    )
                }
            }
            return results
        }
    }

    public var additionalShortcuts: [MiniAppShortcutAction] {
        [
            MiniAppShortcutAction(
                id: Self.clipboardActionID,
                title: "Analyze Clipboard with Prism",
                symbolName: "doc.on.clipboard",
                defaultHotkey: HotkeyDescriptor(
                    keyCode: UInt32(kVK_ANSI_E),
                    carbonModifiers: UInt32(controlKey | shiftKey)
                )
            ) { [weak self] in
                self?.analyzeClipboard()
            },
            MiniAppShortcutAction(
                id: Self.sendToTickerActionID,
                title: "Distill Selection → Ticker Stream",
                symbolName: "dot.radiowaves.left.and.right",
                defaultHotkey: HotkeyDescriptor(
                    keyCode: UInt32(kVK_ANSI_T),
                    carbonModifiers: UInt32(controlKey | shiftKey)
                )
            ) { [weak self] in
                self?.distillSelectionToTickerStream()
            },
            MiniAppShortcutAction(
                id: Self.audioBriefActionID,
                title: "Audio Brief Selected Text",
                symbolName: "waveform",
                defaultHotkey: HotkeyDescriptor(
                    keyCode: UInt32(kVK_ANSI_L),
                    carbonModifiers: UInt32(cmdKey | shiftKey)
                )
            ) { [weak self] in
                self?.briefSelectedText()
            },
            MiniAppShortcutAction(
                id: Self.audioToggleActionID,
                title: "Play / Pause Audio Brief",
                symbolName: "playpause.fill",
                defaultHotkey: nil
            ) { [weak self] in
                self?.toggleAudioPlayback()
            },
            MiniAppShortcutAction(
                id: Self.reopenHistoryActionID,
                title: "Reopen Last Prism Session",
                symbolName: "clock.arrow.circlepath",
                defaultHotkey: nil
            ) { [weak self] in
                _ = self?.reopenLastSession()
            }
        ]
    }

    public var menuActions: [MiniAppMenuAction] {
        [
            MiniAppMenuAction(
                id: "prism.selection",
                title: "Summarize Selected Text",
                symbolName: "diamond.fill",
                shortcutHint: "⌘⇧E"
            ) { [weak self] in
                self?.analyzeSelectedText()
            },
            MiniAppMenuAction(
                id: Self.sendToTickerActionID,
                title: "Distill Selection → Ticker Stream",
                symbolName: "dot.radiowaves.left.and.right",
                shortcutHint: "⌃⇧T"
            ) { [weak self] in
                self?.distillSelectionToTickerStream()
            },
            MiniAppMenuAction(
                id: Self.audioBriefActionID,
                title: "Audio Brief Selected Text",
                symbolName: "waveform",
                shortcutHint: "⌘⇧L"
            ) { [weak self] in
                self?.briefSelectedText()
            },
            MiniAppMenuAction(
                id: Self.clipboardActionID,
                title: "Analyze Clipboard",
                symbolName: "doc.on.clipboard",
                shortcutHint: "⌃⇧E"
            ) { [weak self] in
                self?.analyzeClipboard()
            },
            MiniAppMenuAction(
                id: Self.reopenHistoryActionID,
                title: "Reopen Last Prism Session",
                symbolName: "clock.arrow.circlepath"
            ) { [weak self] in
                _ = self?.reopenLastSession()
            },
            MiniAppMenuAction(
                id: "prism.open-file",
                title: "Open Transcript or File…",
                symbolName: "doc.text.magnifyingglass"
            ) { [weak self] in
                self?.openTranscriptOrFile()
            },
            MiniAppMenuAction(
                id: Self.audioToggleActionID,
                title: "Play / Pause Audio Brief",
                symbolName: "playpause.fill"
            ) { [weak self] in
                self?.toggleAudioPlayback()
            }
        ]
    }

    public func triggerPrimaryAction() {
        analyzeSelectedText()
    }

    // MARK: - Prism Card Actions

    public func analyzeSelectedText() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let selected = await SelectedTextIngestor.captureSelectedText() {
                self.presentSmartIngested(selected)
            } else if let clip = self.captureClipboardTextOrFile() {
                ToastHUD.shared.show(
                    title: "Using Clipboard",
                    subtitle: "No text selection detected — grant Accessibility for direct selection",
                    symbolName: "diamond.fill",
                    accent: MiniBoxTheme.vermilion
                )
                self.presentSmartIngested(clip)
            } else {
                ToastHUD.shared.show(
                    title: "No Text Selected",
                    subtitle: "Highlight text or copy a YouTube URL / transcript, then press ⌘⇧E",
                    symbolName: "text.cursor",
                    accent: MiniBoxTheme.signalAmber
                )
            }
        }
    }

    public func analyzeClipboard() {
        guard let clip = captureClipboardTextOrFile() else {
            ToastHUD.shared.show(
                title: "Clipboard Has No Text or File",
                subtitle: "Copy text, a YouTube link, or a .srt/.vtt/.txt file, then press ⌃⇧E",
                symbolName: "doc.on.clipboard",
                accent: MiniBoxTheme.signalAmber
            )
            return
        }
        presentSmartIngested(clip)
    }

    /// Captures selected text (or clipboard / YouTube URL), distills it silently via Prism L1 AI
    /// into a crisp headline + bullet details, and streams it to the live Ticker HUD with a temporary TTL.
    public func distillSelectionToTickerStream() {
        guard MiniBoxHandoff.shared.canBroadcastToTicker else {
            ToastHUD.shared.show(
                title: "Ticker Is Not Enabled",
                subtitle: "Enable Ticker in MiniBox Settings to stream distilled headlines",
                symbolName: "dot.radiowaves.left.and.right",
                accent: MiniBoxTheme.signalAmber
            )
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let captured: IngestedText?
            if let selected = await SelectedTextIngestor.captureSelectedText() {
                captured = selected
            } else {
                captured = self.captureClipboardTextOrFile()
            }

            guard var ingested = captured, !ingested.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                ToastHUD.shared.show(
                    title: "Nothing to Stream",
                    subtitle: "Select text or copy a link/note, then press ⌃⇧T",
                    symbolName: "text.cursor",
                    accent: MiniBoxTheme.signalAmber
                )
                return
            }

            let ttl = Self.configuredTickerTTLMinutes()
            ToastHUD.shared.show(
                title: "Distilling for Ticker…",
                subtitle: "Will stream for \(Self.formatTTL(ttl)) without opening a window",
                symbolName: "dot.radiowaves.left.and.right",
                accent: self.accentColor,
                duration: 2.2
            )

            // Resolve YouTube URLs automatically if copied/selected
            var sourceURLString: String?
            if let videoID = PrismYouTubeTranscriptFetcher.extractVideoID(from: ingested.text) {
                sourceURLString = "https://www.youtube.com/watch?v=\(videoID)"
                if let transcript = try? await PrismYouTubeTranscriptFetcher.fetchTranscript(for: videoID) {
                    ingested = IngestedText(
                        text: transcript.formattedForPrism,
                        sourceAppName: transcript.author.map { "YouTube · \($0)" } ?? "YouTube",
                        method: "YouTube Transcript"
                    )
                }
            }

            let profile = PrismConfigStore.shared.routing.summary
            let distilled = await PrismTickerDistiller.distill(
                text: ingested.text,
                sourceAppName: ingested.sourceAppName,
                profile: profile
            )

            let entity = MiniBoxEntity.text(
                distilled.details,
                title: distilled.headline,
                details: distilled.details,
                urlString: sourceURLString,
                sourceAppID: "prism",
                sourceName: "Prism · \(ingested.sourceAppName)",
                channel: distilled.channel,
                priority: distilled.priority,
                ttlMinutes: ttl
            )

            let delivered = MiniBoxHandoff.shared.broadcastToTicker(entity)

            // Always persist the distilled video/transcript/note into Prism history so nothing is lost
            PrismSessionStore.shared.recordTickerStreamSession(
                originalText: ingested.text,
                sourceAppName: ingested.sourceAppName,
                captureMethod: ingested.method,
                headline: distilled.headline,
                details: distilled.details,
                channel: distilled.channel,
                ttlMinutes: ttl
            )

            if delivered {
                ToastHUD.shared.show(
                    title: "Live on Ticker (\(Self.formatTTL(ttl)))",
                    subtitle: "\(distilled.headline) · saved to Prism",
                    symbolName: "dot.radiowaves.left.and.right",
                    accent: MiniBoxTheme.signalGreen,
                    duration: 3.5
                )
            }
        }
    }

    public static func configuredTickerTTLMinutes(defaults: UserDefaults = .standard) -> Int {
        let saved = defaults.integer(forKey: tickerTTLDefaultsKey)
        return saved > 0 ? saved : defaultTickerTTLMinutes
    }

    public static func formatTTL(_ minutes: Int) -> String {
        if minutes >= 60 && minutes % 60 == 0 {
            let h = minutes / 60
            return "\(h)h"
        }
        return "\(minutes)m"
    }

    public func presentCard(for text: String, source: String = "MiniBox") {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        presentSmartIngested(IngestedText(text: trimmed, sourceAppName: source, method: "Direct"))
    }

    public func openTranscriptOrFile() {
        let panel = NSOpenPanel()
        panel.title = "Open Transcript or Document in Prism"
        panel.prompt = "Analyze in Prism"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = PrismDocumentLoader.allowedContentTypes

        NSApp?.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openDocumentURL(url)
    }

    public func openDocumentURL(_ url: URL) {
        do {
            let ingested = try PrismDocumentLoader.loadIngestedText(from: url)
            guard !ingested.text.isEmpty else {
                ToastHUD.shared.show(
                    title: "Empty File",
                    subtitle: url.lastPathComponent,
                    symbolName: "doc",
                    accent: MiniBoxTheme.signalAmber
                )
                return
            }
            cardController.present(ingested: ingested)
        } catch {
            ToastHUD.shared.show(
                title: "Could Not Read File",
                subtitle: error.localizedDescription,
                symbolName: "exclamationmark.triangle.fill",
                accent: MiniBoxTheme.signalAmber
            )
        }
    }

    private func captureClipboardTextOrFile() -> IngestedText? {
        if let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self]) as? [URL],
           let fileURL = urls.first(where: { $0.isFileURL && PrismDocumentLoader.supportedExtensions.contains($0.pathExtension.lowercased()) }),
           let loaded = try? PrismDocumentLoader.loadIngestedText(from: fileURL),
           !loaded.text.isEmpty {
            return loaded
        }
        return SelectedTextIngestor.captureClipboardText()
    }

    private func presentSmartIngested(_ ingested: IngestedText, initialInstruction: String? = nil) {
        if let videoID = PrismYouTubeTranscriptFetcher.extractVideoID(from: ingested.text) {
            ToastHUD.shared.show(
                title: "Fetching YouTube Transcript…",
                subtitle: "Video ID: \(videoID)",
                symbolName: "play.rectangle.fill",
                accent: Color(red: 0.92, green: 0.24, blue: 0.22),
                duration: 3.0
            )
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let transcript = try await PrismYouTubeTranscriptFetcher.fetchTranscript(for: videoID)
                    let sourceLabel = transcript.author.map { "YouTube · \($0)" } ?? "YouTube"
                    let resolved = IngestedText(
                        text: transcript.formattedForPrism,
                        sourceAppName: sourceLabel,
                        method: "YouTube Transcript"
                    )
                    self.cardController.present(ingested: resolved, initialInstruction: initialInstruction)
                } catch {
                    ToastHUD.shared.show(
                        title: "Transcript Unavailable",
                        subtitle: error.localizedDescription,
                        symbolName: "exclamationmark.triangle.fill",
                        accent: MiniBoxTheme.signalAmber,
                        duration: 4.5
                    )
                    self.cardController.present(ingested: ingested, initialInstruction: initialInstruction)
                }
            }
            return
        }
        cardController.present(ingested: ingested, initialInstruction: initialInstruction)
    }

    public func openSavedSession(id: UUID) {
        cardController.presentSavedSession(id: id)
    }

    @discardableResult
    public func reopenLastSession() -> Bool {
        if cardController.reopenLastSession() {
            return true
        }
        ToastHUD.shared.show(
            title: "No Saved Prism Sessions",
            subtitle: "Select text and press ⌘⇧E to create your first session",
            symbolName: "clock.arrow.circlepath",
            accent: MiniBoxTheme.signalAmber
        )
        return false
    }

    public static func makeIngestedText(from payload: ImageHandoffPayload) -> IngestedText {
        let pixelSize: CGSize? = (payload.pixelWidth > 0 && payload.pixelHeight > 0)
            ? CGSize(width: payload.pixelWidth, height: payload.pixelHeight)
            : nil
        return IngestedText(
            text: "",
            sourceAppName: payload.sourceName,
            method: "SnapShot Vision",
            imagePNGData: payload.pngData,
            imagePixelSize: pixelSize
        )
    }

    public func analyzeImage(_ payload: ImageHandoffPayload) {
        let ingested = Self.makeIngestedText(from: payload)
        lastHandledImage = ingested
        lastHandledImageInstruction = payload.initialInstruction
        if NSApp != nil {
            cardController.present(ingested: ingested, initialInstruction: payload.initialInstruction)
        }
    }

    // MARK: - Audio Brief Actions

    public func briefSelectedText() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.pendingAudioSessionID = nil
            if let selected = await AudioBriefTextIngestor.captureSelectedText() {
                self.audioHUDController.startBriefing(input: selected, directRead: false)
            } else if let clip = AudioBriefTextIngestor.captureClipboardText() {
                ToastHUD.shared.show(
                    title: "Briefing Clipboard Text",
                    subtitle: "No selection detected — grant Accessibility for direct selection",
                    symbolName: "waveform",
                    accent: AudioBriefTheme.accent
                )
                self.audioHUDController.startBriefing(input: clip, directRead: false)
            } else {
                ToastHUD.shared.show(
                    title: "No Text Selected",
                    subtitle: "Highlight text anywhere and press ⌘⇧L",
                    symbolName: "waveform",
                    accent: MiniBoxTheme.signalAmber
                )
            }
        }
    }

    public func briefClipboard() {
        guard let clip = AudioBriefTextIngestor.captureClipboardText() else {
            ToastHUD.shared.show(
                title: "Clipboard Has No Text",
                subtitle: "Copy text first, then trigger Audio Brief",
                symbolName: "doc.on.clipboard",
                accent: MiniBoxTheme.signalAmber
            )
            return
        }
        pendingAudioSessionID = nil
        audioHUDController.startBriefing(input: clip, directRead: false)
    }

    public func briefText(
        _ text: String,
        source: String = "MiniBox",
        directRead: Bool = false,
        sessionID: UUID? = nil
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pendingAudioSessionID = sessionID
        let input = AudioBriefInput(
            text: trimmed,
            sourceAppName: source,
            captureMethod: sessionID != nil ? "Prism Session" : "Direct"
        )
        audioHUDController.startBriefing(input: input, directRead: directRead)
    }

    public func playAudioRecord(_ record: AudioBriefRecord) {
        audioHUDController.playRecord(record)
    }

    public func copyAudioFile(for record: AudioBriefRecord) {
        audioHUDController.copyAudioFile(for: record)
    }

    public func toggleAudioPlayback() {
        audioHUDController.togglePlayPause()
    }

    public func stopAudioPlayback() {
        audioHUDController.stopPlayback()
    }

    // MARK: - Views

    public func makeMainView() -> AnyView? {
        AnyView(
            PrismMainView(
                audioConfig: audioConfig,
                speechEngine: speechEngine,
                onLaunchWithText: { [weak self] text in
                    self?.presentCard(for: text)
                },
                onLaunchFromClipboard: { [weak self] in
                    self?.analyzeClipboard()
                },
                onOpenSession: { [weak self] id in
                    self?.openSavedSession(id: id)
                },
                onAudioBriefText: { [weak self] text, source, sessionID in
                    self?.briefText(text, source: source, sessionID: sessionID)
                },
                onPlayAudioRecord: { [weak self] record in
                    self?.playAudioRecord(record)
                },
                onCopyAudioRecord: { [weak self] record in
                    self?.copyAudioFile(for: record)
                },
                onToggleAudioPlayback: { [weak self] in
                    self?.toggleAudioPlayback()
                },
                onStopAudioPlayback: { [weak self] in
                    self?.stopAudioPlayback()
                }
            )
        )
    }

    public func makeSettingsView() -> AnyView? {
        AnyView(
            PrismSettingsView(
                audioConfig: audioConfig,
                speechEngine: speechEngine
            )
        )
    }
}
