import AppKit
import Carbon.HIToolbox
import MiniBoxCore
import SwiftUI

@MainActor
public final class PrismMiniApp: MiniApp {
    public static let clipboardActionID = "prism.clipboard"

    public let id = "prism"
    public let name = "Prism"
    public let tagline = "Select any text for an instant AI summary card, live Mermaid/HTML visuals & multi-harness MCP actions."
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

    private let cardController = PrismFloatingCardController()
    public private(set) var lastHandledImage: IngestedText?
    public private(set) var lastHandledImageInstruction: String?

    public init() {
        _ = PrismConfigStore.shared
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
            }
        ]
    }

    public var menuActions: [MiniAppMenuAction] {
        [
            MiniAppMenuAction(
                id: "prism.selection",
                title: "Summarize Selected Text",
                symbolName: "diamond.fill"
            ) { [weak self] in
                self?.analyzeSelectedText()
            },
            MiniAppMenuAction(
                id: Self.clipboardActionID,
                title: "Analyze Clipboard with Prism",
                symbolName: "doc.on.clipboard"
            ) { [weak self] in
                self?.analyzeClipboard()
            }
        ]
    }

    public func triggerPrimaryAction() {
        analyzeSelectedText()
    }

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

    public func makeMainView() -> AnyView? {
        AnyView(
            PrismMainView(
                onLaunchWithText: { [weak self] text in
                    self?.presentCard(for: text)
                },
                onLaunchFromClipboard: { [weak self] in
                    self?.analyzeClipboard()
                }
            )
        )
    }

    public func makeSettingsView() -> AnyView? {
        AnyView(PrismSettingsView())
    }
}
