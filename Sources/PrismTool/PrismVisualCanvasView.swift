import AppKit
import MiniBoxCore
import SwiftUI
import WebKit

/// Renders Mermaid diagrams, inline SVG, or self-contained HTML inside a clean macOS WebKit canvas.
public struct PrismVisualCanvasView: View {
    public let artifact: PrismVisualArtifact
    public let isHealing: Bool
    public let onMermaidError: (@MainActor (String) -> Void)?

    @State private var webViewRef = WeakWebViewBox()

    public init(
        artifact: PrismVisualArtifact,
        isHealing: Bool = false,
        onMermaidError: (@MainActor (String) -> Void)? = nil
    ) {
        self.artifact = artifact
        self.isHealing = isHealing
        self.onMermaidError = onMermaidError
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: iconName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MiniBoxTheme.vermilion)
                    Text(artifact.kindLabel)
                        .font(.system(size: 11.5, weight: .semibold))
                    if isHealing {
                        HStack(spacing: 4) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Auto-fixing syntax…")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.leading, 6)
                    }
                }

                Spacer()

                Button {
                    copySource()
                } label: {
                    Label("Copy Code", systemImage: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    snapshotToClipboard()
                } label: {
                    Label("Copy Image", systemImage: "photo")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.04))

            Rectangle().fill(MiniBoxTheme.hairline).frame(height: 1)

            PrismWebCanvasRepresentable(
                html: wrappedHTML,
                box: webViewRef,
                onMermaidError: onMermaidError
            )
                .frame(minHeight: 240, maxHeight: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
        )
    }

    private var iconName: String {
        switch artifact {
        case .mermaid: return "point.3.connected.trianglepath.dotted"
        case .html: return "sparkles.rectangle.stack"
        case .svg: return "scribble.variable"
        }
    }

    private var wrappedHTML: String {
        switch artifact {
        case .html(let raw):
            if raw.localizedCaseInsensitiveContains("<html") {
                return raw
            }
            return """
            <!doctype html>
            <html>
            <head>
            <meta charset="utf-8">
            <style>
              :root { color-scheme: dark; }
              body {
                margin: 0; padding: 18px;
                background: #14161a; color: #eceef2;
                font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
                font-size: 13px; line-height: 1.5;
              }
            </style>
            </head>
            <body>\(raw)</body>
            </html>
            """

        case .svg(let svg):
            return """
            <!doctype html>
            <html>
            <head>
            <meta charset="utf-8">
            <style>
              body {
                margin: 0; padding: 18px; min-height: 100vh; box-sizing: border-box;
                display: flex; align-items: center; justify-content: center;
                background: #14161a;
              }
              svg { max-width: 100%; height: auto; }
            </style>
            </head>
            <body>\(svg)</body>
            </html>
            """

        case .mermaid(let code):
            let escaped = code
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            return """
            <!doctype html>
            <html>
            <head>
            <meta charset="utf-8">
            <style>
              :root { color-scheme: dark; }
              body {
                margin: 0; padding: 18px; min-height: 100vh; box-sizing: border-box;
                display: flex; flex-direction: column; align-items: center; justify-content: center;
                background: #14161a; color: #e8eaef;
                font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
              }
              .mermaid { width: 100%; display: flex; justify-content: center; }
              .mermaid svg { max-width: 100%; height: auto; }
              pre.fallback {
                display: none; width: 100%; box-sizing: border-box;
                padding: 14px; border-radius: 8px;
                background: rgba(255,255,255,0.05); border: 1px solid rgba(255,255,255,0.12);
                font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px;
                white-space: pre-wrap; color: #d6dae3;
              }
            </style>
            <script type="module">
              try {
                const mermaid = (await import('https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs')).default;
                mermaid.initialize({
                  startOnLoad: false,
                  theme: 'dark',
                  themeVariables: {
                    primaryColor: '#252933',
                    primaryTextColor: '#f3f4f6',
                    primaryBorderColor: '#e8452c',
                    lineColor: '#8d96a8',
                    secondaryColor: '#1b1f27',
                    tertiaryColor: '#14161a',
                    fontFamily: '-apple-system, BlinkMacSystemFont, SF Pro Text, sans-serif'
                  }
                });
                await mermaid.run({ querySelector: '.mermaid' });
              } catch (err) {
                document.querySelector('.mermaid').style.display = 'none';
                const fb = document.querySelector('pre.fallback');
                fb.style.display = 'block';
                try {
                  window.webkit?.messageHandlers?.miniboxMermaidError?.postMessage(
                    String((err && err.message) ? err.message : err)
                  );
                } catch (_) {}
              }
            </script>
            </head>
            <body>
              <div class="mermaid">\(escaped)</div>
              <pre class="fallback">\(escaped)</pre>
            </body>
            </html>
            """
        }
    }

    private func copySource() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(artifact.rawSource, forType: .string)
        ToastHUD.shared.show(
            title: "Copied \(artifact.kindLabel) Source",
            symbolName: "doc.on.clipboard.fill",
            accent: MiniBoxTheme.signalGreen
        )
    }

    private func snapshotToClipboard() {
        guard let webView = webViewRef.webView else { return }
        let config = WKSnapshotConfiguration()
        webView.takeSnapshot(with: config) { image, _ in
            guard let image else { return }
            Task { @MainActor in
                NSPasteboard.general.clearContents()
                if let tiff = image.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    NSPasteboard.general.declareTypes([.png, .tiff], owner: nil)
                    NSPasteboard.general.setData(png, forType: .png)
                    NSPasteboard.general.setData(tiff, forType: .tiff)
                } else {
                    NSPasteboard.general.writeObjects([image])
                }
                ToastHUD.shared.show(
                    title: "Copied Visual Image",
                    symbolName: "photo.fill",
                    accent: MiniBoxTheme.signalGreen
                )
            }
        }
    }
}

@MainActor
private final class WeakWebViewBox {
    weak var webView: WKWebView?
}

private struct PrismWebCanvasRepresentable: NSViewRepresentable {
    let html: String
    let box: WeakWebViewBox
    let onMermaidError: (@MainActor (String) -> Void)?

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let bridge = MermaidErrorBridge(coordinator: context.coordinator)
        config.userContentController.add(bridge, name: "miniboxMermaidError")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        box.webView = webView
        context.coordinator.onMermaidError = onMermaidError
        context.coordinator.lastHTML = html
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        box.webView = nsView
        context.coordinator.onMermaidError = onMermaidError
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            nsView.loadHTMLString(html, baseURL: nil)
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "miniboxMermaidError")
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator {
        var lastHTML: String = ""
        var onMermaidError: (@MainActor (String) -> Void)?

        func handleMermaidError(_ message: String) {
            onMermaidError?(message)
        }
    }

    private final class MermaidErrorBridge: NSObject, WKScriptMessageHandler {
        weak var coordinator: Coordinator?

        init(coordinator: Coordinator) {
            self.coordinator = coordinator
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            let errText = (message.body as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Mermaid syntax error"
            guard !errText.isEmpty else { return }
            Task { @MainActor [weak coordinator] in
                coordinator?.handleMermaidError(errText)
            }
        }
    }
}
