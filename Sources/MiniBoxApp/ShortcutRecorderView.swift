import AppKit
import Carbon.HIToolbox
import MiniBoxCore
import SwiftUI

struct ShortcutRecorderView: View {
    let hotkey: HotkeyDescriptor?
    let defaultHotkey: HotkeyDescriptor?
    let onChange: (HotkeyDescriptor?) -> Void
    let onReset: () -> Void

    @State private var isRecording = false
    @State private var isHovering = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            if hotkey != defaultHotkey {
                Button {
                    stopRecording()
                    onReset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(0.05))
                        )
                }
                .buttonStyle(.plain)
                .help("Reset to default (\(defaultHotkey?.displayString ?? "None"))")
            }

            Button {
                toggleRecording()
            } label: {
                HStack(spacing: 4) {
                    if isRecording {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 5, height: 5)
                    }
                    Text(buttonLabel)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(
                    isRecording
                        ? Color.white
                        : (hotkey == nil ? Color.secondary : Color.primary.opacity(0.86))
                )
                .frame(minWidth: 82)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isRecording
                                ? MiniBoxTheme.vermilion
                                : (isHovering ? Color.primary.opacity(0.10) : Color.primary.opacity(0.06))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isRecording
                                ? MiniBoxTheme.vermilion
                                : Color.primary.opacity(isHovering ? 0.24 : 0.14),
                            lineWidth: 0.8
                        )
                )
                .shadow(color: Color.black.opacity(isRecording ? 0.18 : 0.06), radius: 0.5, y: 1)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help(isRecording ? "Press a modifier + key (Esc to cancel)" : "Click to record a new global shortcut")

            if hotkey != nil {
                Button {
                    stopRecording()
                    onChange(nil)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(isHovering || isRecording ? 0.85 : 0.45)
                .help("Clear shortcut")
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private var buttonLabel: String {
        if isRecording { return "Type keys…" }
        guard let raw = hotkey?.displayString else { return "Record" }
        if raw.count <= 5 && !raw.contains(" ") {
            return raw.map(String.init).joined(separator: " ")
        }
        return raw
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }

            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard !modifiers.isEmpty else {
                NSSound.beep()
                return nil
            }

            let descriptor = HotkeyDescriptor(keyCode: event.keyCode, modifierFlags: modifiers)
            stopRecording()
            onChange(descriptor)
            ToastHUD.shared.show(
                title: "Shortcut Updated",
                subtitle: descriptor.displayString,
                symbolName: "command",
                accent: MiniBoxTheme.vermilion
            )
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
