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
                artifact: artifact,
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
              let mermaid;
              try {
                mermaid = (await import('https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs')).default;
              } catch (_) {
                // Offline / CDN load failure: show clean source fallback without triggering AI syntax repair.
                document.querySelector('.mermaid').style.display = 'none';
                document.querySelector('pre.fallback').style.display = 'block';
                mermaid = null;
              }
              if (mermaid) {
                try {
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
                    const source = fb.textContent || '';
                    window.webkit?.messageHandlers?.miniboxMermaidError?.postMessage({
                      source,
                      message: String((err && err.message) ? err.message : err)
                    });
                  } catch (_) {}
                }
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
    let artifact: PrismVisualArtifact
    let box: WeakWebViewBox
    let onMermaidError: (@MainActor (String) -> Void)?

    private var isMermaid: Bool {
        if case .mermaid = artifact { return true }
        return false
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // Generated HTML/SVG renders strictly as static content (JS disabled); only controlled Mermaid module script runs.
        config.defaultWebpagePreferences.allowsContentJavaScript = isMermaid
        let bridge = MermaidErrorBridge(coordinator: context.coordinator)
        config.userContentController.add(bridge, name: "miniboxMermaidError")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        box.webView = webView
        context.coordinator.onMermaidError = onMermaidError
        context.coordinator.allowsJS = isMermaid
        context.coordinator.expectedMermaidSource = mermaidSource(for: artifact)
        context.coordinator.lastHTML = html
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        box.webView = nsView
        context.coordinator.onMermaidError = onMermaidError
        context.coordinator.allowsJS = isMermaid
        nsView.configuration.defaultWebpagePreferences.allowsContentJavaScript = isMermaid
        if context.coordinator.lastHTML != html {
            context.coordinator.expectedMermaidSource = mermaidSource(for: artifact)
            context.coordinator.lastHTML = html
            nsView.loadHTMLString(html, baseURL: nil)
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.navigationDelegate = nil
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "miniboxMermaidError")
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func mermaidSource(for artifact: PrismVisualArtifact) -> String? {
        if case .mermaid(let code) = artifact {
            return code.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastHTML: String = ""
        var allowsJS: Bool = false
        var expectedMermaidSource: String?
        var onMermaidError: (@MainActor (String) -> Void)?

        func handleMermaidError(source: String?, message: String) {
            // Require the exact Mermaid source from the failing diagram and match it against the
            // currently displayed diagram so a sourceless or late error can never repair the wrong turn.
            guard let expected = expectedMermaidSource, let source else { return }
            let normalizedIncoming = source.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalizedIncoming.isEmpty, normalizedIncoming == expected else { return }
            onMermaidError?(message)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            // Allow only the initial local `loadHTMLString` (`about:blank`); cancel all external links & remote navigations.
            if let url = navigationAction.request.url, url.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
        }
    }

    private final class MermaidErrorBridge: NSObject, WKScriptMessageHandler {
        weak var coordinator: Coordinator?

        init(coordinator: Coordinator) {
            self.coordinator = coordinator
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            let source: String?
            let errText: String
            if let dict = message.body as? [String: Any] {
                source = dict["source"] as? String
                errText = (dict["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Mermaid syntax error"
            } else {
                source = nil
                errText = (message.body as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Mermaid syntax error"
            }
            guard !errText.isEmpty else { return }
            Task { @MainActor [weak coordinator] in
                coordinator?.handleMermaidError(source: source, message: errText)
            }
        }
    }
}
