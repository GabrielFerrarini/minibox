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
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                toggleRecording()
            } label: {
                Text(buttonLabel)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(isRecording ? Color.white : (hotkey == nil ? Color.secondary : Color.primary))
                    .frame(minWidth: 96)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isRecording ? Color.accentColor : Color.secondary.opacity(0.14))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isRecording ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)

            if hotkey != nil {
                Button {
                    stopRecording()
                    onChange(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear shortcut")
            }

            if hotkey != defaultHotkey {
                Button("Reset") {
                    stopRecording()
                    onReset()
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private var buttonLabel: String {
        if isRecording { return "Press keys…" }
        return hotkey?.displayString ?? "None"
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
            // Esc cancels recording
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }

            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            // Require at least one modifier key for global hotkeys
            guard !modifiers.isEmpty else {
                NSSound.beep()
                return nil
            }

            let descriptor = HotkeyDescriptor(keyCode: event.keyCode, modifierFlags: modifiers)
            stopRecording()
            onChange(descriptor)
            ToastHUD.shared.show(
                title: "Shortcut Updated",
                subtitle: "Global hotkey set to \(descriptor.displayString)",
                symbolName: "command.square.fill",
                accent: .blue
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
