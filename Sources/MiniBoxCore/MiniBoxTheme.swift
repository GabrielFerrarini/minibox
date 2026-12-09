import AppKit
import SwiftUI

/// Visual design system for MiniBox — Swiss-macOS Precision Utility.
/// Discipline: restrained neutral surfaces, native vibrancy, crisp hairlines,
/// monospace tactile keycaps, and a single signature accent (Signal Vermilion).
public enum MiniBoxTheme {
    /// Signature accent — Leica/Braun-inspired Signal Vermilion
    public static let vermilion = Color(red: 0.91, green: 0.27, blue: 0.17)
    public static let vermilionDeep = Color(red: 0.78, green: 0.20, blue: 0.12)

    /// Semantic accents (used sparingly)
    public static let signalGreen = Color(red: 0.18, green: 0.75, blue: 0.42)
    public static let signalAmber = Color(red: 0.95, green: 0.64, blue: 0.14)

    /// Neutral surfaces (adapt cleanly to macOS Light & Dark appearances)
    public static let canvasBackground = Color(nsColor: .windowBackgroundColor)
    public static let cardSurface = Color(nsColor: .controlBackgroundColor)
    public static let subtleFill = Color.primary.opacity(0.045)
    public static let subtleHover = Color.primary.opacity(0.08)
    public static let hairline = Color.primary.opacity(0.10)
    public static let hairlineStrong = Color.primary.opacity(0.18)

    /// Dark HUD / overlay glass palette (always dark over screen capture)
    public static let hudFill = Color(red: 0.09, green: 0.095, blue: 0.11)
    public static let hudSurface = Color.white.opacity(0.075)
    public static let hudHairline = Color.white.opacity(0.14)

    /// Backwards-compatible gradient alias
    public static let accentGradient = LinearGradient(
        colors: [vermilion, vermilionDeep],
        startPoint: .top,
        endPoint: .bottom
    )
}

/// Native macOS NSVisualEffectView wrapper for authentic sidebar, popover, and HUD translucency.
public struct VisualEffectBlur: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode
    public let state: NSVisualEffectView.State

    public init(
        material: NSVisualEffectView.Material = .sidebar,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .active
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

/// Tactile macOS keycap pill (e.g. `⌘ ⇧ X`) with subtle physical bevel.
public struct KeycapPill: View {
    public let text: String
    public var emphasized: Bool
    public var compact: Bool

    public init(_ text: String, emphasized: Bool = false, compact: Bool = false) {
        self.text = text
        self.emphasized = emphasized
        self.compact = compact
    }

    public var body: some View {
        Text(spacedSymbols(text))
            .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(emphasized ? Color.white : Color.primary.opacity(0.82))
            .padding(.horizontal, compact ? 6 : 8)
            .padding(.vertical, compact ? 2.5 : 3.5)
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(emphasized ? MiniBoxTheme.vermilion : Color.primary.opacity(0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .strokeBorder(
                        emphasized ? Color.white.opacity(0.22) : Color.primary.opacity(0.14),
                        lineWidth: 0.75
                    )
            )
            .shadow(color: Color.black.opacity(emphasized ? 0.18 : 0.08), radius: 0.5, y: 1)
    }

    private func spacedSymbols(_ raw: String) -> String {
        guard raw.count <= 5, !raw.contains(" ") else { return raw }
        return raw.map(String.init).joined(separator: " ")
    }
}

/// Crisp, minimal MiniBox geometric mark (precision 2×2 housing with vermilion active cell).
public struct MiniBoxLogoMark: View {
    public var size: CGFloat

    public init(size: CGFloat = 24) {
        self.size = size
    }

    public var body: some View {
        let cell = size * 0.28
        let gap = size * 0.08
        let corner = size * 0.24
        let cellCorner = cell * 0.28

        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color(red: 0.11, green: 0.115, blue: 0.13))
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                )

            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    RoundedRectangle(cornerRadius: cellCorner, style: .continuous)
                        .fill(MiniBoxTheme.vermilion)
                        .frame(width: cell, height: cell)
                    RoundedRectangle(cornerRadius: cellCorner, style: .continuous)
                        .fill(Color.white.opacity(0.24))
                        .frame(width: cell, height: cell)
                }
                HStack(spacing: gap) {
                    RoundedRectangle(cornerRadius: cellCorner, style: .continuous)
                        .fill(Color.white.opacity(0.16))
                        .frame(width: cell, height: cell)
                    RoundedRectangle(cornerRadius: cellCorner, style: .continuous)
                        .fill(Color.white.opacity(0.10))
                        .frame(width: cell, height: cell)
                }
            }
        }
        .frame(width: size, height: size)
    }
}
