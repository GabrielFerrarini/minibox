import AppKit
import MiniBoxCore
import SwiftUI

@MainActor
public final class SnapShotMiniApp: MiniApp {
    public let id = "snapshot"
    public let name = "SnapShot"
    public let tagline = "Flameshot-style region capture, annotations, pixelate redaction, auto-save gallery & clipboard copy."
    public let symbolName = "viewfinder.rectangular"
    public let accentColor = Color(red: 1.0, green: 0.34, blue: 0.25)
    public let category: MiniAppCategory = .capture
    public let defaultHotkey: HotkeyDescriptor? = .cmdShiftX

    private let overlayController = CaptureOverlayController()
    private var galleryWindow: NSWindow?
    private var lastCapturedImage: CGImage?

    public init() {
        SnapShotPreferences.registerDefaults()
        _ = SnapShotStorage.shared
        overlayController.onCaptureCompleted = { [weak self] image in
            self?.lastCapturedImage = image
        }
    }

    public var menuActions: [MiniAppMenuAction] {
        let count = SnapShotStorage.shared.items.count
        var actions: [MiniAppMenuAction] = [
            MiniAppMenuAction(
                id: "snapshot.region",
                title: "Capture Region & Annotate",
                symbolName: "crop"
            ) { [weak self] in
                self?.captureRegion()
            },
            MiniAppMenuAction(
                id: "snapshot.fullscreen",
                title: "Capture Full Screen & Annotate",
                symbolName: "rectangle.dashed"
            ) { [weak self] in
                self?.captureFullScreen()
            },
            MiniAppMenuAction(
                id: "snapshot.gallery",
                title: count > 0 ? "Screenshots Gallery (\(count))" : "Screenshots Gallery",
                symbolName: "photo.stack"
            ) { [weak self] in
                self?.openGallery()
            },
            MiniAppMenuAction(
                id: "snapshot.openFolder",
                title: "Open Screenshots Folder in Finder",
                symbolName: "folder.fill"
            ) {
                SnapShotStorage.shared.openFolderInFinder()
            }
        ]

        if let last = lastCapturedImage ?? SnapShotStorage.shared.items.first.flatMap({ SnapShotStorage.shared.loadCGImage(for: $0) }) {
            actions.append(
                MiniAppMenuAction(
                    id: "snapshot.copyLast",
                    title: "Re-copy Last Screenshot",
                    symbolName: "doc.on.clipboard"
                ) {
                    ScreenCaptureService.copyToClipboard(last)
                    ToastHUD.shared.show(
                        title: "Copied Last Screenshot",
                        subtitle: "\(last.width) × \(last.height) px"
                    )
                }
            )
        }
        return actions
    }

    public func triggerPrimaryAction() {
        captureRegion()
    }

    public func captureRegion() {
        syncOverlaySettings()
        overlayController.beginCapture(
            preselectFullScreen: false,
            showsCursor: UserDefaults.standard.bool(forKey: SnapShotPreferences.showsCursorKey)
        )
    }

    public func captureFullScreen() {
        syncOverlaySettings()
        overlayController.beginCapture(
            preselectFullScreen: true,
            showsCursor: UserDefaults.standard.bool(forKey: SnapShotPreferences.showsCursorKey)
        )
    }

    public func openGallery() {
        SnapShotStorage.shared.reload()
        if let existing = galleryWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let view = SnapShotGalleryView(
            storage: .shared,
            onNewCapture: { [weak self] in
                self?.galleryWindow?.orderOut(nil)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(160))
                    self?.captureRegion()
                }
            },
            onReannotate: { [weak self] item in
                guard let self, let cg = SnapShotStorage.shared.loadCGImage(for: item) else { return }
                self.galleryWindow?.orderOut(nil)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(120))
                    self?.syncOverlaySettings()
                    self?.overlayController.beginAnnotating(existingImage: cg)
                }
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "SnapShot Gallery — MiniBox"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: view)

        self.galleryWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    public func makeSettingsView() -> AnyView? {
        AnyView(SnapShotSettingsView())
    }

    private func syncOverlaySettings() {
        overlayController.playSoundOnCopy = UserDefaults.standard.bool(forKey: SnapShotPreferences.playSoundKey)
    }
}
