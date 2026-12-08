import AppKit
import MiniBoxCore
import SwiftUI

public enum SnapShotPreferences {
    public static let showsCursorKey = "minibox.snapshot.showsCursor"
    public static let playSoundKey = "minibox.snapshot.playSound"
    public static let alsoCopyOnSaveKey = "minibox.snapshot.alsoCopyOnSave"
    public static let autoSaveEnabledKey = "minibox.snapshot.autoSaveEnabled"
    public static let saveFolderKey = "minibox.snapshot.saveFolder"

    public static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            showsCursorKey: false,
            playSoundKey: true,
            alsoCopyOnSaveKey: true,
            autoSaveEnabledKey: true
        ])
    }
}

struct SnapShotSettingsView: View {
    @AppStorage(SnapShotPreferences.showsCursorKey) private var showsCursor = false
    @AppStorage(SnapShotPreferences.playSoundKey) private var playSound = true
    @AppStorage(SnapShotPreferences.alsoCopyOnSaveKey) private var alsoCopyOnSave = true
    @AppStorage(SnapShotPreferences.autoSaveEnabledKey) private var autoSaveEnabled = true

    @Bindable private var storage = SnapShotStorage.shared
    @State private var hasPermission = Permissions.hasScreenRecordingPermission
    @State private var hasAccessibility = Permissions.hasAccessibilityPermission

    var body: some View {
        Form {
            Section("Auto-Save & Screenshots Folder") {
                Toggle("Always auto-save every capture to folder", isOn: $autoSaveEnabled)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(storage.folderURL.path)
                            .font(.system(size: 11.5, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("\(storage.items.count) screenshot\(storage.items.count == 1 ? "" : "s") in library")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open") {
                        storage.openFolderInFinder()
                    }
                    Button("Choose…") {
                        pickFolder()
                    }
                }
            }

            Section("Capture") {
                Toggle("Include mouse cursor in capture", isOn: $showsCursor)
                Toggle("Play subtle sound on copy", isOn: $playSound)
                Toggle("Also copy to clipboard when saving PNG", isOn: $alsoCopyOnSave)
            }

            Section("Permissions") {
                HStack {
                    Image(systemName: hasPermission ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(hasPermission ? .green : .orange)
                    Text(hasPermission ? "Screen Recording granted" : "Screen Recording not granted yet")
                    Spacer()
                    Button("Open Settings") {
                        Permissions.openScreenRecordingSettings()
                    }
                    Button("Refresh") {
                        Task {
                            hasPermission = await Permissions.checkScreenRecordingAccess()
                            hasAccessibility = Permissions.hasAccessibilityPermission
                        }
                    }
                }

                HStack {
                    Image(systemName: hasAccessibility ? "checkmark.seal.fill" : "hand.raised.circle.fill")
                        .foregroundStyle(hasAccessibility ? .green : .blue)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(hasAccessibility ? "Accessibility granted (instant auto-paste)" : "Accessibility optional (for auto-paste ⌘V)")
                        if !hasAccessibility {
                            Text("Without it, Paste Last still copies to clipboard so you can press ⌘V.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Open Settings") {
                        _ = Permissions.requestAccessibilityPermission()
                        Permissions.openAccessibilitySettings()
                    }
                }
            }

            Section("Overlay Shortcuts") {
                VStack(alignment: .leading, spacing: 5) {
                    shortcutRow("V / P / H / A / L", "Select, Pen, Highlighter, Arrow, Line")
                    shortcutRow("R / O / T / B / N", "Rectangle, Ellipse, Text, Pixelate, Step Badge")
                    shortcutRow("[  /  ]  or Scroll", "Decrease / increase stroke size")
                    shortcutRow("⌘C or Return", "Copy & auto-save annotated capture")
                    shortcutRow("⌘S  /  ⌘P", "Save PNG As… / Pin floating window")
                    shortcutRow("⌘Z  /  ⌘⇧Z", "Undo / Redo")
                    shortcutRow("⌘A  /  Esc", "Select full screen / Cancel")
                }
                .font(.caption)
            }
        }
        .formStyle(.grouped)
        .task {
            hasPermission = await Permissions.checkScreenRecordingAccess()
            hasAccessibility = Permissions.hasAccessibilityPermission
            storage.reload()
        }
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .frame(width: 135, alignment: .leading)
            Text(desc)
                .foregroundStyle(.secondary)
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = storage.folderURL
        if panel.runModal() == .OK, let url = panel.url {
            storage.setFolder(url)
        }
    }
}
