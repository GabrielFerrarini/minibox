import AppKit
import Carbon.HIToolbox
import MiniBoxCore
import SwiftUI

@MainActor
public final class AudioBriefMiniApp: MiniApp {
    public static let toggleActionID = "audiobrief.toggle"

    public let id = "audiobrief"
    public let name = "AudioBrief"
    public let tagline = "Turn long AI text into a natural 30-second spoken briefing — rest your eyes, stay informed."
    public let symbolName = "waveform.circle.fill"
    public let accentColor = AudioBriefTheme.accent
    public let category: MiniAppCategory = .text
    public let defaultHotkey: HotkeyDescriptor? = HotkeyDescriptor(
        keyCode: UInt32(kVK_ANSI_L),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )
    /// Global shortcut ⌘⇧L opens the compact floating AudioBrief Player HUD without popping a duplicate window.
    public let supportsStandaloneWindow = false

    public let config: AudioBriefConfigStore
    public let speechEngine: SpeechEngine
    public let hudController: AudioBriefPlayerHUDController

    public init(config: AudioBriefConfigStore = .shared) {
        self.config = config
        let engine = SpeechEngine()
        engine.rate = config.rate
        self.speechEngine = engine
        self.hudController = AudioBriefPlayerHUDController(speechEngine: engine, config: config)
    }

    public var additionalShortcuts: [MiniAppShortcutAction] {
        [
            MiniAppShortcutAction(
                id: Self.toggleActionID,
                title: "Play / Pause AudioBrief",
                symbolName: "playpause.fill",
                defaultHotkey: nil
            ) { [weak self] in
                self?.togglePlayback()
            }
        ]
    }

    public var menuActions: [MiniAppMenuAction] {
        [
            MiniAppMenuAction(
                id: "audiobrief.selection",
                title: "Brief Selected Text",
                symbolName: "waveform.circle.fill",
                shortcutHint: "⌘⇧L"
            ) { [weak self] in
                self?.triggerPrimaryAction()
            },
            MiniAppMenuAction(
                id: "audiobrief.clipboard",
                title: "Brief Clipboard Text",
                symbolName: "doc.on.clipboard"
            ) { [weak self] in
                self?.briefClipboard()
            },
            MiniAppMenuAction(
                id: Self.toggleActionID,
                title: "Play / Pause AudioBrief",
                symbolName: "playpause.fill"
            ) { [weak self] in
                self?.togglePlayback()
            },
            MiniAppMenuAction(
                id: "audiobrief.stop",
                title: "Stop Playback",
                symbolName: "stop.fill"
            ) { [weak self] in
                self?.stopPlayback()
            }
        ]
    }

    public func triggerPrimaryAction() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let selected = await AudioBriefTextIngestor.captureSelectedText() {
                self.hudController.startBriefing(input: selected)
            } else if let clip = AudioBriefTextIngestor.captureClipboardText() {
                self.hudController.startBriefing(input: clip)
            } else {
                ToastHUD.shared.show(
                    title: "No Text to Brief",
                    subtitle: "Highlight text anywhere and press ⌘⇧L",
                    symbolName: "waveform.circle.fill",
                    accent: self.accentColor
                )
            }
        }
    }

    public func briefClipboard() {
        guard let clip = AudioBriefTextIngestor.captureClipboardText() else {
            ToastHUD.shared.show(
                title: "Clipboard Has No Text",
                subtitle: "Copy text first, then launch AudioBrief",
                symbolName: "doc.on.clipboard",
                accent: accentColor
            )
            return
        }
        hudController.startBriefing(input: clip)
    }

    public func briefText(_ text: String, source: String = "MiniBox", directRead: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let input = AudioBriefInput(text: trimmed, sourceAppName: source, captureMethod: "Direct")
        hudController.startBriefing(input: input, directRead: directRead)
    }

    public func playRecord(_ record: AudioBriefRecord) {
        hudController.playRecord(record)
    }

    public func togglePlayback() {
        hudController.togglePlayPause()
    }

    public func stopPlayback() {
        hudController.stopPlayback()
    }

    public func makeMainView() -> AnyView? {
        AnyView(
            AudioBriefMainView(
                config: config,
                speechEngine: speechEngine,
                hudState: hudController.hudState,
                onBriefText: { [weak self] text, directRead in
                    self?.briefText(text, source: "AudioBrief Hub", directRead: directRead)
                },
                onBriefClipboard: { [weak self] in
                    self?.briefClipboard()
                },
                onPlayRecord: { [weak self] record in
                    self?.playRecord(record)
                },
                onCopyAudioRecord: { [weak self] record in
                    self?.hudController.copyAudioFile(for: record)
                },
                onTogglePlayPause: { [weak self] in
                    self?.togglePlayback()
                },
                onRestart: { [weak self] in
                    self?.hudController.restartPlayback()
                },
                onStop: { [weak self] in
                    self?.stopPlayback()
                },
                onCycleSpeed: { [weak self] in
                    self?.hudController.cycleSpeed()
                }
            )
        )
    }

    public func makeSettingsView() -> AnyView? {
        AnyView(
            AudioBriefSettingsView(
                config: config,
                speechEngine: speechEngine
            )
        )
    }
}
