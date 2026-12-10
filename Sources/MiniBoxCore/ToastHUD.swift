import AppKit
import SwiftUI

@MainActor
public final class ToastHUD {
    public static let shared = ToastHUD()

    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    public func show(
        title: String,
        subtitle: String? = nil,
        symbolName: String = "checkmark.circle.fill",
        accent: Color = MiniBoxTheme.signalGreen,
        duration: TimeInterval = 1.7
    ) {
        dismissTask?.cancel()
        panel?.orderOut(nil)

        let contentView = ToastHUDView(
            title: title,
            subtitle: subtitle,
            symbolName: symbolName,
            accent: accent
        )

        let hosting = NSHostingView(rootView: contentView)
        let fittingSize = hosting.fittingSize
        let size = NSSize(width: max(220, fittingSize.width), height: max(46, fittingSize.height))

        let screen = Self.activeScreen()
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = NSPoint(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.minY + 64
        )

        let hudPanel = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = true
        hudPanel.hidesOnDeactivate = false
        hudPanel.level = .statusBar
        hudPanel.ignoresMouseEvents = true
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hudPanel.contentView = hosting
        hudPanel.alphaValue = 0
        hudPanel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            hudPanel.animator().alphaValue = 1
        }

        self.panel = hudPanel

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let currentPanel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                currentPanel.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    currentPanel.orderOut(nil)
                }
            })
        }
    }

    private static func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
    }
}

private struct ToastHUDView: View {
    let title: String
    let subtitle: String?
    let symbolName: String
    let accent: Color

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.18))
                    .frame(width: 26, height: 26)
                Image(systemName: symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 18)
        .padding(.vertical, 10)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                MiniBoxTheme.hudFill.opacity(0.68)
            }
            .clipShape(Capsule(style: .continuous))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
        )
    }
}
