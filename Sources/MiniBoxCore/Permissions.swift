import AppKit
import CoreGraphics

@MainActor
public enum Permissions {
    public static var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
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
        3. If MiniBox was already enabled before a rebuild/update, toggle it OFF and back ON (macOS requires re-approval for rebuilt ad-hoc binaries)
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
