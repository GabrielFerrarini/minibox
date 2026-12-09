import MiniBoxCore
import SwiftUI

public struct DigestSettingsView: View {
    @Bindable private var store: DigestStore
    @Bindable private var prismConfig = PrismConfigStore.shared
    private let engine: DigestEngine

    @AppStorage(DigestPreferences.autoProcessKey)
    private var autoProcess: Bool = true

    @State private var probeResult: String?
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
        let digestProfile = prismConfig.routing.digest
        Form {
            Section("AI Provider (Any Cloud, Local, or CLI)") {
                Picker("Provider / Harness", selection: $prismConfig.routing.digest.backend) {
                    ForEach(PrismBackend.allCases) { backend in
                        Text(backend.displayName).tag(backend)
                    }
                }
                .onChange(of: prismConfig.routing.digest.backend) { _, newBackend in
                    prismConfig.routing.digest.model = newBackend.defaultModel
                    prismConfig.routing.digest.endpointURL = newBackend.defaultEndpointURL
                    prismConfig.routing.digest.apiKeyEnvVar = newBackend.defaultAPIKeyEnvVar
                }

                LabeledContent("Model") {
                    TextField("Model ID", text: $prismConfig.routing.digest.model)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(maxWidth: 300)
                }

                Picker("Effort", selection: $prismConfig.routing.digest.effort) {
                    ForEach(PrismEffort.allCases) { eff in
                        Text(eff.label).tag(eff)
                    }
                }

                if digestProfile.backend.usesHTTP {
                    LabeledContent("Endpoint URL") {
                        TextField(digestProfile.backend.defaultEndpointURL, text: $prismConfig.routing.digest.endpointURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: 300)
                    }

                    if !digestProfile.backend.isLocal {
                        LabeledContent("API Key Override") {
                            SecureField("Uses Settings → AI Providers / Env if blank", text: $prismConfig.routing.digest.apiKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(maxWidth: 300)
                        }
                    }

                    if digestProfile.backend.isLocal {
                        HStack {
                            Image(systemName: probeResult != nil ? "bolt.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(probeResult != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(probeResult != nil ? "Local endpoint reachable" : "Local server not reachable")
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(probeResult ?? "Start your local server or switch Provider above to OpenAI, Anthropic, Gemini, Codex, or Claude.")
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
                }
            }

            Section("Queue Behavior") {
                Toggle("Auto-process items on drop", isOn: $autoProcess)
                Text("When enabled, pressing ⌘⇧D or handing text off to Digest immediately summarizes and prioritizes it in the background using the provider above.")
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
        guard prismConfig.routing.digest.backend.isLocal else {
            probeResult = nil
            return
        }
        isProbing = true
        defer { isProbing = false }
        probeResult = await engine.probeSplashModel(endpointURL: prismConfig.routing.digest.resolvedEndpointURL)
    }
}
