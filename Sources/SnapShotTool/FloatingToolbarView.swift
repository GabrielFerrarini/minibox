import Observation
import SwiftUI

@MainActor
@Observable
public final class CaptureToolbarState {
    public var activeTool: AnnotationTool = .arrow
    public var activeColor: AnnotationColor = .crimson
    public var strokeWidth: CGFloat = 4.0
    public var filledShapes: Bool = false
    public var canUndo: Bool = false
    public var canRedo: Bool = false
    public var hasSelection: Bool = false
    public var annotationCount: Int = 0

    public var onSelectTool: (@MainActor (AnnotationTool) -> Void)?
    public var onSelectColor: (@MainActor (AnnotationColor) -> Void)?
    public var onChangeStrokeWidth: (@MainActor (CGFloat) -> Void)?
    public var onToggleFilled: (@MainActor (Bool) -> Void)?
    public var onUndo: (@MainActor () -> Void)?
    public var onRedo: (@MainActor () -> Void)?
    public var onClear: (@MainActor () -> Void)?
    public var onCopy: (@MainActor () -> Void)?
    public var onSave: (@MainActor () -> Void)?
    public var onPin: (@MainActor () -> Void)?
    public var onCancel: (@MainActor () -> Void)?

    public init() {}
}

struct FloatingToolbarView: View {
    @Bindable var state: CaptureToolbarState

    private let strokePresets: [CGFloat] = [2.5, 4.0, 7.0, 11.0]

    var body: some View {
        VStack(spacing: 6) {
            // Row 1: Drawing Tools + Actions
            HStack(spacing: 4) {
                ForEach(AnnotationTool.allCases) { tool in
                    toolButton(tool)
                }

                divider

                actionButton(
                    symbol: "arrow.uturn.backward",
                    tooltip: "Undo (⌘Z)",
                    disabled: !state.canUndo
                ) {
                    state.onUndo?()
                }

                actionButton(
                    symbol: "arrow.uturn.forward",
                    tooltip: "Redo (⌘⇧Z)",
                    disabled: !state.canRedo
                ) {
                    state.onRedo?()
                }

                actionButton(
                    symbol: "trash",
                    tooltip: "Clear All Annotations",
                    disabled: state.annotationCount == 0
                ) {
                    state.onClear?()
                }

                divider

                actionButton(
                    symbol: "pin.fill",
                    tooltip: "Pin to Screen (⌘P)"
                ) {
                    state.onPin?()
                }

                actionButton(
                    symbol: "square.and.arrow.down",
                    tooltip: "Save PNG (⌘S)"
                ) {
                    state.onSave?()
                }

                // Primary Copy CTA (Flameshot hero action)
                Button {
                    state.onCopy?()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.doc.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Copy")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.14, green: 0.72, blue: 0.36),
                                        Color(red: 0.08, green: 0.58, blue: 0.28)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
                }
                .buttonStyle(.plain)
                .help("Copy to Clipboard (⌘C or Enter)")

                actionButton(
                    symbol: "xmark",
                    tooltip: "Cancel (Esc)",
                    tint: .red.opacity(0.9)
                ) {
                    state.onCancel?()
                }
            }

            // Row 2: Color Palette + Stroke Thickness + Fill Toggle + Shortcut Hint
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(AnnotationColor.palette) { swatch in
                        let selected = state.activeColor == swatch
                        Button {
                            state.activeColor = swatch
                            state.onSelectColor?(swatch)
                        } label: {
                            Circle()
                                .fill(swatch.swiftUIColor)
                                .frame(width: 16, height: 16)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            selected ? Color.white : Color.white.opacity(0.28),
                                            lineWidth: selected ? 2.2 : 1
                                        )
                                )
                                .scaleEffect(selected ? 1.18 : 1.0)
                        }
                        .buttonStyle(.plain)
                    }
                }

                divider

                // Stroke widths
                HStack(spacing: 5) {
                    ForEach(strokePresets, id: \.self) { width in
                        let isSelected = abs(state.strokeWidth - width) < 0.6
                        Button {
                            state.strokeWidth = width
                            state.onChangeStrokeWidth?(width)
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(isSelected ? Color.white.opacity(0.20) : Color.clear)
                                    .frame(width: 22, height: 22)
                                Circle()
                                    .fill(Color.white.opacity(isSelected ? 1.0 : 0.65))
                                    .frame(width: min(13, width + 2.5), height: min(13, width + 2.5))
                            }
                        }
                        .buttonStyle(.plain)
                        .help("Stroke width \(Int(width))pt ([ / ] or scroll)")
                    }
                }

                if state.activeTool == .rectangle || state.activeTool == .ellipse {
                    divider
                    Button {
                        state.filledShapes.toggle()
                        state.onToggleFilled?(state.filledShapes)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: state.filledShapes ? "square.fill" : "square")
                                .font(.system(size: 11))
                            Text("Fill")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(state.filledShapes ? .white : .white.opacity(0.7))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(state.filledShapes ? Color.accentColor : Color.white.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Toggle filled shape (or hold Option)")
                }

                Spacer(minLength: 4)

                Text("↵ Copy  •  ⌘S Save  •  Esc Cancel")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(red: 0.10, green: 0.11, blue: 0.13).opacity(0.94))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        )
        .fixedSize()
    }

    private func toolButton(_ tool: AnnotationTool) -> some View {
        let isActive = state.activeTool == tool
        return Button {
            state.activeTool = tool
            state.onSelectTool?(tool)
        } label: {
            Image(systemName: tool.symbolName)
                .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.78))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? Color(red: 1.0, green: 0.34, blue: 0.25) : Color.white.opacity(0.06))
                )
        }
        .buttonStyle(.plain)
        .help("\(tool.title) (\(tool.shortcutKey))")
    }

    private func actionButton(
        symbol: String,
        tooltip: String,
        disabled: Bool = false,
        tint: Color = .white.opacity(0.85),
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(disabled ? Color.white.opacity(0.25) : tint)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(tooltip)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.14))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 2)
    }
}
