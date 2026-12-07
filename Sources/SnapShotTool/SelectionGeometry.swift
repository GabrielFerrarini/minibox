import AppKit
import CoreGraphics

public enum SelectionHandle: CaseIterable, Equatable, Sendable {
    // Corners listed first so diagonal handles always take priority over edge handles
    case topLeft
    case topRight
    case bottomRight
    case bottomLeft
    case top
    case right
    case bottom
    case left

    public var isCorner: Bool {
        switch self {
        case .topLeft, .topRight, .bottomRight, .bottomLeft: return true
        case .top, .right, .bottom, .left: return false
        }
    }
}

public enum SelectionGeometry {
    public static func point(for handle: SelectionHandle, in rect: CGRect) -> CGPoint {
        let r = rect.standardized
        switch handle {
        case .topLeft: return CGPoint(x: r.minX, y: r.minY)
        case .top: return CGPoint(x: r.midX, y: r.minY)
        case .topRight: return CGPoint(x: r.maxX, y: r.minY)
        case .right: return CGPoint(x: r.maxX, y: r.midY)
        case .bottomRight: return CGPoint(x: r.maxX, y: r.maxY)
        case .bottom: return CGPoint(x: r.midX, y: r.maxY)
        case .bottomLeft: return CGPoint(x: r.minX, y: r.maxY)
        case .left: return CGPoint(x: r.minX, y: r.midY)
        }
    }

    /// Hit-tests corners first (generous radius), then edge midpoints, then full edge borders.
    public static func hitTestHandle(
        at pt: CGPoint,
        in rect: CGRect,
        cornerRadius: CGFloat = 18,
        edgeHandleRadius: CGFloat = 14,
        borderBand: CGFloat = 8
    ) -> SelectionHandle? {
        let r = rect.standardized

        // 1. Always prioritize corner (diagonal) handles with a generous hit radius
        var bestCorner: (SelectionHandle, CGFloat)?
        for handle in [SelectionHandle.topLeft, .topRight, .bottomRight, .bottomLeft] {
            let hp = point(for: handle, in: r)
            let d = hypot(pt.x - hp.x, pt.y - hp.y)
            if d <= cornerRadius {
                if bestCorner == nil || d < bestCorner!.1 {
                    bestCorner = (handle, d)
                }
            }
        }
        if let bestCorner {
            return bestCorner.0
        }

        // 2. Edge midpoint handles
        var bestEdge: (SelectionHandle, CGFloat)?
        for handle in [SelectionHandle.top, .right, .bottom, .left] {
            let hp = point(for: handle, in: r)
            let d = hypot(pt.x - hp.x, pt.y - hp.y)
            if d <= edgeHandleRadius {
                if bestEdge == nil || d < bestEdge!.1 {
                    bestEdge = (handle, d)
                }
            }
        }
        if let bestEdge {
            return bestEdge.0
        }

        // 3. Anywhere along the 4 edges (outside corner zones)
        let expandedX = (r.minX - borderBand)...(r.maxX + borderBand)
        let expandedY = (r.minY - borderBand)...(r.maxY + borderBand)
        if expandedX.contains(pt.x) && abs(pt.y - r.minY) <= borderBand { return .top }
        if expandedX.contains(pt.x) && abs(pt.y - r.maxY) <= borderBand { return .bottom }
        if expandedY.contains(pt.y) && abs(pt.x - r.minX) <= borderBand { return .left }
        if expandedY.contains(pt.y) && abs(pt.x - r.maxX) <= borderBand { return .right }

        return nil
    }

    /// Computes resized selection rect using anchor-corner semantics so dragging any diagonal
    /// handle smoothly resizes both width and height (including flipping across the anchor).
    public static func resizedRect(
        from initialRect: CGRect,
        handle: SelectionHandle,
        to pt: CGPoint,
        bounds: CGRect,
        minSize: CGFloat = 12
    ) -> CGRect {
        let r = initialRect.standardized
        let clampedX = max(bounds.minX, min(bounds.maxX, pt.x))
        let clampedY = max(bounds.minY, min(bounds.maxY, pt.y))

        var minX = r.minX
        var maxX = r.maxX
        var minY = r.minY
        var maxY = r.maxY

        switch handle {
        case .topLeft:
            minX = clampedX
            minY = clampedY
        case .top:
            minY = clampedY
        case .topRight:
            maxX = clampedX
            minY = clampedY
        case .right:
            maxX = clampedX
        case .bottomRight:
            maxX = clampedX
            maxY = clampedY
        case .bottom:
            maxY = clampedY
        case .bottomLeft:
            minX = clampedX
            maxY = clampedY
        case .left:
            minX = clampedX
        }

        var x = min(minX, maxX)
        var y = min(minY, maxY)
        var w = abs(maxX - minX)
        var h = abs(maxY - minY)

        if w < minSize {
            if handle == .topLeft || handle == .bottomLeft || handle == .left {
                x = max(bounds.minX, r.maxX - minSize)
            }
            w = minSize
        }
        if h < minSize {
            if handle == .topLeft || handle == .topRight || handle == .top {
                y = max(bounds.minY, r.maxY - minSize)
            }
            h = minSize
        }

        // Clamp inside screen bounds
        x = max(bounds.minX, min(bounds.maxX - w, x))
        y = max(bounds.minY, min(bounds.maxY - h, y))

        return CGRect(x: x, y: y, width: w, height: h)
    }
}

@MainActor
enum ResizeCursors {
    static let nwse: NSCursor = makeDiagonalCursor(topLeftToBottomRight: true)
    static let nesw: NSCursor = makeDiagonalCursor(topLeftToBottomRight: false)

    static func cursor(for handle: SelectionHandle) -> NSCursor {
        switch handle {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        case .topLeft, .bottomRight: return nwse
        case .topRight, .bottomLeft: return nesw
        }
    }

    private static func makeDiagonalCursor(topLeftToBottomRight: Bool) -> NSCursor {
        let size = NSSize(width: 20, height: 20)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.translateBy(x: 10, y: 10)
            ctx.rotate(by: topLeftToBottomRight ? -.pi / 4 : .pi / 4)

            let path = CGMutablePath()
            // Double-headed arrow along horizontal axis before rotation
            path.move(to: CGPoint(x: -8.5, y: 0))
            path.addLine(to: CGPoint(x: -4, y: 4))
            path.addLine(to: CGPoint(x: -4, y: 1.5))
            path.addLine(to: CGPoint(x: 4, y: 1.5))
            path.addLine(to: CGPoint(x: 4, y: 4))
            path.addLine(to: CGPoint(x: 8.5, y: 0))
            path.addLine(to: CGPoint(x: 4, y: -4))
            path.addLine(to: CGPoint(x: 4, y: -1.5))
            path.addLine(to: CGPoint(x: -4, y: -1.5))
            path.addLine(to: CGPoint(x: -4, y: -4))
            path.closeSubpath()

            ctx.addPath(path)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(2.4)
            ctx.setLineJoin(.round)
            ctx.strokePath()

            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: 10, y: 10))
    }
}
