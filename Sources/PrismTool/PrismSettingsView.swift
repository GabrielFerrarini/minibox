import MiniBoxCore
import SwiftUI

struct PrismSettingsView: View {
    @Bindable private var config = PrismConfigStore.shared
    @State private var hasAccessibility = Permissions.hasAccessibilityPermission
    @State private var splashModel: String?

    var body: some View {
        Form {
            Section("Local Splash Engine") {
                HStack {
                    Image(systemName: splashModel != nil ? "bolt.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(splashModel != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(splashModel != nil ? "Splash reachable at 127.0.0.1:8000" : "Splash server not running on port 8000")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(splashModel ?? "Run `qwen4-uncensored start` to enable instant local summaries")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Probe") {
                        Task {
                            splashModel = await PrismHarnessRunner.shared.probeSplashModel()
                        }
                    }
                }
            }

            Section("Text Selection Ingestion") {
                HStack {
                    Image(systemName: hasAccessibility ? "checkmark.seal.fill" : "hand.raised.circle.fill")
                        .foregroundStyle(hasAccessibility ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(hasAccessibility ? "Accessibility granted (instant selection read)" : "Accessibility needed to read selected text from any app")
                        if !hasAccessibility {
                            Text("Enable MiniBox in Privacy & Security → Accessibility so ⌘⇧E reads your selection.")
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

            Section("Active Routing Summary") {
                LabeledContent("L1 · Quick Summary", value: config.routing.summary.badgeLabel)
                LabeledContent("L2 · Visual & Diagram", value: config.routing.visual.badgeLabel)
                LabeledContent("L3 · Agent & MCP", value: config.routing.agent.badgeLabel)
                Button("Reset Routing to Defaults") {
                    config.resetDefaults()
                }
            }
        }
        .formStyle(.grouped)
        .task {
            hasAccessibility = Permissions.hasAccessibilityPermission
            splashModel = await PrismHarnessRunner.shared.probeSplashModel()
        }
    }
}
