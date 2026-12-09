import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation
import MiniBoxCore
import SwiftUI

@MainActor
public final class DigestMiniApp: MiniApp {
    public static let briefingActionID = "digest.briefing"

    public let id = "digest"
    public let name = "Digest"
    public let tagline = "Drop long AI walls of text into a silent queue; get one calm prioritized executive briefing."
    public let symbolName = "tray.full.fill"
    public let accentColor = DigestAccent.emeraldTeal
    public let category: MiniAppCategory = .productivity
    public let defaultHotkey: HotkeyDescriptor? = HotkeyDescriptor(
        keyCode: UInt32(kVK_ANSI_D),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    /// Keep `⌘⇧D` completely silent: do NOT auto-open a standalone window or steal focus when triggered.
    /// Digest still renders its full view inside the MiniBox Hub and opens on demand via `digest.briefing`.
    public var supportsStandaloneWindow: Bool { false }

    private let store: DigestStore
    private let engine: DigestEngine
    private var briefingWindow: NSWindow?

    public init(
        store: DigestStore = .shared,
        engine: DigestEngine = .shared
    ) {
        self.store = store
        self.engine = engine
        DigestPreferences.registerDefaults()

        MiniBoxHandoff.shared.onTextForDigest = { [weak self] payload in
            self?.enqueueAndProcess(text: payload.text, source: payload.sourceName)
        }
    }

    public var additionalShortcuts: [MiniAppShortcutAction] {
        [
            MiniAppShortcutAction(
                id: Self.briefingActionID,
                title: "Open Digest Briefing",
                symbolName: "newspaper.fill",
                defaultHotkey: nil
            ) { [weak self] in
                self?.openBriefingWindow()
            }
        ]
    }

    public var menuActions: [MiniAppMenuAction] {
        let activeCount = store.activeItems.count
        return [
            MiniAppMenuAction(
                id: "digest.drop",
                title: "Drop to Digest",
                symbolName: "tray.and.arrow.down.fill"
            ) { [weak self] in
                self?.triggerPrimaryAction()
            },
            MiniAppMenuAction(
                id: Self.briefingActionID,
                title: "Open Digest Briefing",
                symbolName: "newspaper.fill"
            ) { [weak self] in
                self?.openBriefingWindow()
            },
            MiniAppMenuAction(
                id: "digest.queue",
                title: activeCount > 0 ? "Open Digest Queue (\(activeCount))" : "Open Digest Queue",
                symbolName: "tray.full.fill"
            ) { [weak self] in
                self?.openQueueWindow()
            }
        ]
    }

    // MARK: - Primary Action (Silent Drop)

    public func triggerPrimaryAction() {
        if let selected = Self.captureSelectedTextQuietly() {
            enqueueAndProcess(text: selected.text, source: selected.sourceName)
            return
        }

        if let clipboardText = Self.captureClipboardText() {
            enqueueAndProcess(text: clipboardText, source: "Clipboard")
            return
        }

        ToastHUD.shared.show(
            title: "Nothing to Digest",
            subtitle: "Select text or copy something, then press ⌘⇧D",
            symbolName: "tray",
            accent: MiniBoxTheme.signalAmber
        )
    }

    public func dropClipboard() {
        guard let clipboardText = Self.captureClipboardText() else {
            ToastHUD.shared.show(
                title: "Clipboard Has No Text",
                subtitle: "Copy text first, then click Drop Clipboard",
                symbolName: "doc.on.clipboard",
                accent: MiniBoxTheme.signalAmber
            )
            return
        }
        enqueueAndProcess(text: clipboardText, source: "Clipboard")
    }

    public func enqueueAndProcess(text: String, source: String = "Clipboard") {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let shouldAutoProcess = DigestPreferences.autoProcess()
        let item = store.enqueue(
            rawText: trimmed,
            sourceName: source,
            status: shouldAutoProcess ? .processing : .queued
        )

        if shouldAutoProcess {
            ToastHUD.shared.show(
                title: "Dropped to Digest · Processing locally…",
                subtitle: "\(source) · \(item.wordCount) words",
                symbolName: "tray.and.arrow.down.fill",
                accent: accentColor,
                duration: 2.0
            )
            processItem(id: item.id)
        } else {
            ToastHUD.shared.show(
                title: "Dropped to Digest",
                subtitle: "Queued from \(source) · \(item.wordCount) words",
                symbolName: "tray.and.arrow.down.fill",
                accent: accentColor,
                duration: 1.8
            )
        }
    }

    public func processItem(id: UUID) {
        guard let item = store.item(withID: id) else { return }
        store.markProcessing(id: id)

        let rawText = item.rawText
        let endpoint = DigestPreferences.endpointURL()
        let engine = self.engine

        Task { @MainActor [weak self] in
            do {
                let analysis = try await engine.analyzeItem(rawText, endpointURL: endpoint)
                self?.store.applyAnalysis(analysis, to: id)
            } catch {
                self?.store.markFailed(id: id, errorMessage: error.localizedDescription)
            }
        }
    }

    public func generateBriefing() {
        let active = store.activeItems
        guard !active.isEmpty else {
            store.briefingError = DigestEngineError.noActiveItems.localizedDescription
            return
        }

        store.isGeneratingBriefing = true
        store.briefingError = nil

        let endpoint = DigestPreferences.endpointURL()
        let engine = self.engine

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.store.isGeneratingBriefing = false }

            do {
                let markdown = try await engine.synthesizeBriefing(items: active, endpointURL: endpoint)
                let briefing = ExecutiveBriefing(
                    generatedAt: Date(),
                    itemCount: active.count,
                    markdown: markdown
                )
                self.store.saveBriefing(briefing)
            } catch {
                self.store.briefingError = error.localizedDescription
            }
        }
    }

    // MARK: - On-Demand Window Presentation

    public func openBriefingWindow() {
        store.activeTab = .briefing
        presentDigestWindow()
    }

    public func openQueueWindow() {
        store.activeTab = .queue
        presentDigestWindow()
    }

    private func presentDigestWindow() {
        if let existing = briefingWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let view = makeDigestMainView()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 580),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Digest — MiniBox"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: view)

        self.briefingWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Views

    public func makeMainView() -> AnyView? {
        AnyView(makeDigestMainView())
    }

    public func makeSettingsView() -> AnyView? {
        AnyView(DigestSettingsView(store: store, engine: engine))
    }

    private func makeDigestMainView() -> DigestMainView {
        DigestMainView(
            store: store,
            engine: engine,
            onDropClipboard: { [weak self] in
                self?.dropClipboard()
            },
            onProcessItem: { [weak self] id in
                self?.processItem(id: id)
            },
            onGenerateBriefing: { [weak self] in
                self?.generateBriefing()
            }
        )
    }

    // MARK: - Quiet Text Capture (Zero Focus Interruption)

    private static func captureSelectedTextQuietly() -> (text: String, sourceName: String)? {
        guard AXIsProcessTrusted() else { return nil }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let focusStatus = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard focusStatus == .success,
              let focused = focusedRef,
              CFGetTypeID(focused) == AXUIElementGetTypeID() else {
            return nil
        }

        let focusedElement = focused as! AXUIElement
        var selectedRef: CFTypeRef?
        let selectedStatus = AXUIElementCopyAttributeValue(
            focusedElement,
            kAXSelectedTextAttribute as CFString,
            &selectedRef
        )
        guard selectedStatus == .success,
              let text = selectedRef as? String else {
            return nil
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let sourceName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Active App"
        return (trimmed, sourceName)
    }

    private static func captureClipboardText() -> String? {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
