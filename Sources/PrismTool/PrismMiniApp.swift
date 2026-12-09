import AppKit
import Carbon.HIToolbox
import MiniBoxCore
import SwiftUI

@MainActor
public final class PrismMiniApp: MiniApp {
    public static let clipboardActionID = "prism.clipboard"
    public static let audioBriefActionID = "prism.audiobrief"
    public static let audioToggleActionID = "prism.audiobrief.toggle"
    public static let reopenHistoryActionID = "prism.history"

    public let id = "prism"
    public let name = "Prism"
    public let tagline = "AI summary card, Vision, De-Slop, live visuals, 30s neural Audio Briefs & per-item memory."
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

    public init(audioConfig: AudioBriefConfigStore = .shared) {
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
