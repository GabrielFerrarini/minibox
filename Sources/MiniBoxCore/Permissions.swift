import AppKit
import ApplicationServices
import CoreGraphics
@preconcurrency import ScreenCaptureKit

@MainActor
public enum Permissions {
    /// Accessibility trust is needed to synthesize global paste (⌘V) into the active app.
    public static var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    public static func requestAccessibilityPermission() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Fast synchronous check. Note: macOS can cache `false` in `CGPreflightScreenCaptureAccess()`
    /// until the process restarts, so prefer `checkScreenRecordingAccess()` when refreshing UI.
    public static var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Live async check via ScreenCaptureKit so granting permission is reflected without stale cache.
    public static func checkScreenRecordingAccess() async -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return !content.displays.isEmpty
        } catch {
            return false
        }
    }

    @discardableResult
    public static func requestScreenRecordingPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    public static func showScreenRecordingAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Screen Recording Permission Required"
        alert.informativeText = """
        MiniBox needs macOS Screen Recording permission to capture your screen.

        1. Click "Open System Settings"
        2. Enable MiniBox under Screen & System Audio Recording
        3. If MiniBox was already listed from an older build, remove it with "-" and re-add /Applications/MiniBox.app (or toggle OFF then ON)
        4. Relaunch MiniBox if macOS prompts you to
        """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            openScreenRecordingSettings()
        }
    }
}
