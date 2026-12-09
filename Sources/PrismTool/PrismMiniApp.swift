import AppKit
import Carbon.HIToolbox
import MiniBoxCore
import SwiftUI

@MainActor
public final class PrismMiniApp: MiniApp {
    public static let clipboardActionID = "prism.clipboard"
    public static let audioBriefActionID = "prism.audiobrief"
    public static let audioToggleActionID = "prism.audiobrief.toggle"
    public static let digestDropActionID = "prism.digest.drop"
    public static let digestBriefingActionID = "prism.digest.briefing"
    public static let reopenHistoryActionID = "prism.history"

    public let id = "prism"
    public let name = "Prism"
    public let tagline = "Unified AI studio: summary card, Vision, De-Slop, neural Audio Briefs, silent Digest queue & per-item memory."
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
    public let digestStore: DigestStore
    public let digestEngine: DigestEngine

    private let cardController = PrismFloatingCardController()
    private var digestWindow: NSWindow?
    private var pendingAudioSessionID: UUID?
    private var audioRecordSessionMap: [UUID: UUID] = [:]

    public private(set) var lastHandledImage: IngestedText?
    public private(set) var lastHandledImageInstruction: String?

    public init(
        audioConfig: AudioBriefConfigStore = .shared,
        digestStore: DigestStore = .shared,
        digestEngine: DigestEngine = .shared
    ) {
        self.audioConfig = audioConfig
        self.digestStore = digestStore
        self.digestEngine = digestEngine
        let engine = SpeechEngine()
        self.speechEngine = engine
        self.audioHUDController = AudioBriefPlayerHUDController(
            speechEngine: engine,
            config: audioConfig
        )

        DigestPreferences.registerDefaults()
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

        MiniBoxHandoff.shared.onTextForDigest = { [weak self] payload in
            self?.enqueueDigestAndProcess(text: payload.text, source: payload.sourceName)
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

        MiniBoxHandoff.shared.registerEntityAction(
            MiniBoxEntityAction(
                id: "prism.digest",
                targetAppID: "prism",
                title: "Queue in Digest",
                symbolName: "tray.and.arrow.down.fill",
                acceptedKinds: [.text, .link]
            ) { [weak self] entity in
                let text = entity.combinedText
                guard !text.isEmpty else { return }
                self?.enqueueDigestAndProcess(text: text, source: entity.sourceName)
            }
        )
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
                id: Self.digestDropActionID,
                title: "Drop to Digest Queue (Silent)",
                symbolName: "tray.and.arrow.down.fill",
                defaultHotkey: HotkeyDescriptor(
                    keyCode: UInt32(kVK_ANSI_D),
                    carbonModifiers: UInt32(cmdKey | shiftKey)
                )
            ) { [weak self] in
                self?.dropSelectedToDigest()
            },
            MiniAppShortcutAction(
                id: Self.digestBriefingActionID,
                title: "Open Digest Briefing",
                symbolName: "newspaper.fill",
                defaultHotkey: nil
            ) { [weak self] in
                self?.openDigestBriefingWindow()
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
        let digestCount = digestStore.activeItems.count
        return [
            MiniAppMenuAction(
                id: "prism.selection",
                title: "Summarize Selected Text",
                symbolName: "diamond.fill",
                shortcutHint: "⌘⇧E"
            ) { [weak self] in
                self?.analyzeSelectedText()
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
                id: Self.digestDropActionID,
                title: "Drop to Digest Queue",
                symbolName: "tray.and.arrow.down.fill",
                shortcutHint: "⌘⇧D"
            ) { [weak self] in
                self?.dropSelectedToDigest()
            },
            MiniAppMenuAction(
                id: Self.digestBriefingActionID,
                title: digestCount > 0 ? "Open Digest Briefing (\(digestCount))" : "Open Digest Briefing",
                symbolName: "newspaper.fill"
            ) { [weak self] in
                self?.openDigestBriefingWindow()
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
                self.cardController.present(ingested: selected)
            } else if let clip = SelectedTextIngestor.captureClipboardText() {
                ToastHUD.shared.show(
                    title: "Using Clipboard Text",
                    subtitle: "No text selection detected — grant Accessibility for direct selection",
                    symbolName: "diamond.fill",
                    accent: MiniBoxTheme.vermilion
                )
                self.cardController.present(ingested: clip)
            } else {
                ToastHUD.shared.show(
                    title: "No Text Selected",
                    subtitle: "Highlight text anywhere and press ⌘⇧E",
                    symbolName: "text.cursor",
                    accent: MiniBoxTheme.signalAmber
                )
            }
        }
    }

    public func analyzeClipboard() {
        guard let clip = SelectedTextIngestor.captureClipboardText() else {
            ToastHUD.shared.show(
                title: "Clipboard Has No Text",
                subtitle: "Copy text first, then press ⌃⇧E",
                symbolName: "doc.on.clipboard",
                accent: MiniBoxTheme.signalAmber
            )
            return
        }
        cardController.present(ingested: clip)
    }

    public func presentCard(for text: String, source: String = "MiniBox") {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        cardController.present(ingested: IngestedText(text: trimmed, sourceAppName: source, method: "Direct"))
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

    // MARK: - Digest Silent Queue & Executive Briefing Actions

    /// Silently drops selected text (with full Electron/Chrome ⌘C fallback) or clipboard text
    /// into the Digest Queue without stealing focus.
    public func dropSelectedToDigest() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let selected = await SelectedTextIngestor.captureSelectedText() {
                self.enqueueDigestAndProcess(text: selected.text, source: selected.sourceAppName)
                return
            }
            if let clip = SelectedTextIngestor.captureClipboardText() {
                self.enqueueDigestAndProcess(text: clip.text, source: "Clipboard")
                return
            }
            ToastHUD.shared.show(
                title: "Nothing to Digest",
                subtitle: "Select text or copy something, then press ⌘⇧D",
                symbolName: "tray",
                accent: MiniBoxTheme.signalAmber
            )
        }
    }

    public func dropClipboardToDigest() {
        guard let clip = SelectedTextIngestor.captureClipboardText() else {
            ToastHUD.shared.show(
                title: "Clipboard Has No Text",
                subtitle: "Copy text first, then click Drop Clipboard",
                symbolName: "doc.on.clipboard",
                accent: MiniBoxTheme.signalAmber
            )
            return
        }
        enqueueDigestAndProcess(text: clip.text, source: "Clipboard")
    }

    public func enqueueDigestAndProcess(text: String, source: String = "Clipboard") {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let shouldAutoProcess = DigestPreferences.autoProcess()
        let item = digestStore.enqueue(
            rawText: trimmed,
            sourceName: source,
            status: shouldAutoProcess ? .processing : .queued
        )

        if shouldAutoProcess {
            ToastHUD.shared.show(
                title: "Dropped to Digest · Processing locally…",
                subtitle: "\(source) · \(item.wordCount) words",
                symbolName: "tray.and.arrow.down.fill",
                accent: DigestAccent.emeraldTeal,
                duration: 2.0
            )
            processDigestItem(id: item.id)
        } else {
            ToastHUD.shared.show(
                title: "Dropped to Digest",
                subtitle: "Queued from \(source) · \(item.wordCount) words",
                symbolName: "tray.and.arrow.down.fill",
                accent: DigestAccent.emeraldTeal,
                duration: 1.8
            )
        }
    }

    public func processDigestItem(id: UUID) {
        guard let item = digestStore.item(withID: id) else { return }
        digestStore.markProcessing(id: id)

        let rawText = item.rawText
        let endpoint = DigestPreferences.endpointURL()
        let engine = self.digestEngine

        Task { @MainActor [weak self] in
            do {
                let analysis = try await engine.analyzeItem(rawText, endpointURL: endpoint)
                self?.digestStore.applyAnalysis(analysis, to: id)
            } catch {
                self?.digestStore.markFailed(id: id, errorMessage: error.localizedDescription)
            }
        }
    }

    public func generateDigestBriefing() {
        let active = digestStore.activeItems
        guard !active.isEmpty else {
            digestStore.briefingError = DigestEngineError.noActiveItems.localizedDescription
            return
        }

        digestStore.isGeneratingBriefing = true
        digestStore.briefingError = nil

        let endpoint = DigestPreferences.endpointURL()
        let engine = self.digestEngine

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.digestStore.isGeneratingBriefing = false }

            do {
                let markdown = try await engine.synthesizeBriefing(items: active, endpointURL: endpoint)
                let briefing = ExecutiveBriefing(
                    generatedAt: Date(),
                    itemCount: active.count,
                    markdown: markdown
                )
                self.digestStore.saveBriefing(briefing)
            } catch {
                self.digestStore.briefingError = error.localizedDescription
            }
        }
    }

    /// Opens a Digest item inside the interactive Prism Floating Card with its triaged TL;DR & key points
    /// pre-seeded into per-item Memory so you can chat, De-Slop, or draw a diagram immediately!
    public func openDigestItemInPrism(_ item: DigestItem) {
        let memoryNotes = item.keyPoints + (item.actionRequired.map { ["Action: \($0)"] } ?? [])
        let memory = PrismItemMemory(
            summary: item.tldr,
            notes: memoryNotes
        )
        let initialTurn: [PrismStoredTurn]
        if item.status == .ready {
            initialTurn = [
                PrismStoredTurn(
                    prompt: "Digest Triage (\(item.priority.displayName))",
                    displayPrompt: "Digest Triage · \(item.priority.displayName)",
                    markdown: item.formattedMarkdown,
                    metrics: "Digest · \(item.sourceName)",
                    tier: .quickSummary
                )
            ]
        } else {
            initialTurn = []
        }

        let record = PrismSessionRecord(
            title: item.displayTitle,
            sourceAppName: "Digest · \(item.sourceName)",
            captureMethod: "Digest Queue",
            sourceText: item.rawText,
            turns: initialTurn,
            memory: memory,
            selectedTier: .quickSummary
        )
        PrismSessionStore.shared.saveSession(record)
        cardController.presentSavedSession(id: record.id)
    }

    public func openDigestBriefingWindow() {
        digestStore.activeTab = .briefing
        if let existing = digestWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let view = DigestMainView(
            store: digestStore,
            engine: digestEngine,
            embedded: false,
            onDropClipboard: { [weak self] in self?.dropClipboardToDigest() },
            onDropText: { [weak self] text, src in self?.enqueueDigestAndProcess(text: text, source: src) },
            onProcessItem: { [weak self] id in self?.processDigestItem(id: id) },
            onGenerateBriefing: { [weak self] in self?.generateDigestBriefing() },
            onOpenInPrism: { [weak self] item in self?.openDigestItemInPrism(item) },
            onListenText: { [weak self] text, src in self?.briefText(text, source: src) }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Prism Digest — MiniBox"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: view)

        self.digestWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Views

    public func makeMainView() -> AnyView? {
        AnyView(
            PrismMainView(
                audioConfig: audioConfig,
                speechEngine: speechEngine,
                digestStore: digestStore,
                digestEngine: digestEngine,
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
                },
                onDropClipboardToDigest: { [weak self] in
                    self?.dropClipboardToDigest()
                },
                onDropTextToDigest: { [weak self] text, source in
                    self?.enqueueDigestAndProcess(text: text, source: source)
                },
                onProcessDigestItem: { [weak self] id in
                    self?.processDigestItem(id: id)
                },
                onGenerateDigestBriefing: { [weak self] in
                    self?.generateDigestBriefing()
                },
                onOpenDigestItemInPrism: { [weak self] item in
                    self?.openDigestItemInPrism(item)
                }
            )
        )
    }

    public func makeSettingsView() -> AnyView? {
        AnyView(
            PrismSettingsView(
                audioConfig: audioConfig,
                speechEngine: speechEngine,
                digestStore: digestStore,
                digestEngine: digestEngine
            )
        )
    }
}
