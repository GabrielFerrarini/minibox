import MiniBoxCore
import SwiftUI

public struct DigestSettingsView: View {
    @Bindable private var store: DigestStore
    private let engine: DigestEngine

    @AppStorage(DigestPreferences.endpointURLKey)
    private var endpointURL: String = DigestPreferences.defaultEndpointURL

    @AppStorage(DigestPreferences.autoProcessKey)
    private var autoProcess: Bool = true

    @State private var splashModel: String?
    @State private var isProbing = false
    @State private var hasAccessibility = Permissions.hasAccessibilityPermission

    public init(
        store: DigestStore = .shared,
        engine: DigestEngine = .shared
    ) {
        self.store = store
        self.engine = engine
    }

    public var body: some View {
        Form {
            Section("Local Splash Engine") {
                LabeledContent("Endpoint URL") {
                    TextField(DigestPreferences.defaultEndpointURL, text: $endpointURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(maxWidth: 300)
                }

                HStack {
                    Image(systemName: splashModel != nil ? "bolt.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(splashModel != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(splashModel != nil ? "Splash reachable" : "Splash server not reachable")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(splashModel ?? "Start your local Splash server on port 8000 for $0 background summaries.")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(isProbing ? "Probing…" : "Probe") {
                        Task { await runProbe() }
                    }
                    .disabled(isProbing)
                }
            }

            Section("Queue Behavior") {
                Toggle("Auto-process items on drop", isOn: $autoProcess)
                Text("When enabled, pressing ⌘⇧D or handing text off to Digest immediately summarizes and prioritizes it locally in the background.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Text Selection Ingestion") {
                HStack {
                    Image(systemName: hasAccessibility ? "checkmark.seal.fill" : "hand.raised.circle.fill")
                        .foregroundStyle(hasAccessibility ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(hasAccessibility
                             ? "Accessibility granted (silent selection capture active)"
                             : "Accessibility enables silent capture of selected text")
                        if !hasAccessibility {
                            Text("Without Accessibility, ⌘⇧D falls back quietly to your clipboard text.")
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

            Section("Queue Maintenance") {
                LabeledContent("Active Items", value: "\(store.activeItems.count)")
                LabeledContent("Archived Items", value: "\(store.archivedItems.count)")

                Button("Clear Archived", role: .destructive) {
                    store.clearArchived()
                }
                .disabled(store.archivedItems.isEmpty)
            }
        }
        .formStyle(.grouped)
        .task {
            hasAccessibility = Permissions.hasAccessibilityPermission
            await runProbe()
        }
    }

    private func runProbe() async {
        isProbing = true
        defer { isProbing = false }
        splashModel = await engine.probeSplashModel(endpointURL: endpointURL)
    }
}
