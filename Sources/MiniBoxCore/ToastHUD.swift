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
        accent: Color = .green,
        duration: TimeInterval = 1.6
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
            y: visibleFrame.minY + 72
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
        hudPanel.level = .statusBar
        hudPanel.ignoresMouseEvents = true
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hudPanel.contentView = hosting
        hudPanel.alphaValue = 0
        hudPanel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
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
        HStack(spacing: 10) {
            Image(systemName: symbolName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(accent)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.black.opacity(0.84))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                )
        )
    }
}
