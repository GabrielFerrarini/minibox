import MiniBoxCore
import SwiftUI

@MainActor
public struct DigestSettingsView: View {
    @Bindable private var store: DigestStore
    @Bindable private var config: DigestConfigStore
    @Bindable private var keyVault = MiniBoxAIKeyVault.shared
    @Bindable private var fallbackStore = MiniBoxAIFallbackStore.shared
    private let engine: DigestEngine

    @State private var probeResult: String?
    @State private var isProbing = false
    @State private var hasAccessibility = Permissions.hasAccessibilityPermission

    public init(
        store: DigestStore = .shared,
        config: DigestConfigStore = .shared,
        engine: DigestEngine = .shared
    ) {
        self.store = store
        self.config = config
        self.engine = engine
    }

    public var body: some View {
        let profile = config.aiProfile
        Form {
            Section("AI Provider (Cloud, Local, or CLI)") {
                Picker("Provider / Harness", selection: $config.aiProfile.backend) {
                    ForEach(MiniBoxAIBackend.allCases) { backend in
                        Text(backend.displayName).tag(backend)
                    }
                }
                .onChange(of: config.aiProfile.backend) { _, newBackend in
                    config.aiProfile.model = newBackend.defaultModel
                    config.aiProfile.endpointURL = newBackend.defaultEndpointURL
                    config.aiProfile.apiKeyEnvVar = newBackend.defaultAPIKeyEnvVar
                    Task { await runProbe() }
                }

                LabeledContent("Model") {
                    HStack(spacing: 6) {
                        TextField("Model ID", text: $config.aiProfile.model)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: 260)

                        if !profile.backend.suggestedModels.isEmpty {
                            Menu {
                                ForEach(profile.backend.suggestedModels, id: \.self) { preset in
                                    Button(preset) {
                                        config.aiProfile.model = preset
                                    }
                                }
                            } label: {
                                Text("Presets")
                                    .font(.system(size: 11.5))
                            }
                            .menuStyle(.borderedButton)
                            .fixedSize()
                        }
                    }
                }

                Picker("Reasoning Effort", selection: $config.aiProfile.effort) {
                    ForEach(MiniBoxAIEffort.allCases) { eff in
                        Text(eff.label).tag(eff)
                    }
                }

                if profile.backend.usesHTTP {
                    LabeledContent("Endpoint URL") {
                        TextField(profile.backend.defaultEndpointURL, text: $config.aiProfile.endpointURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: 300)
                    }

                    if !profile.backend.isLocal {
                        LabeledContent("API Key Override") {
                            SecureField("Uses Settings → AI Providers / Env if blank", text: $config.aiProfile.apiKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(maxWidth: 300)
                        }

                        if let vaultProvider = profile.backend.vaultProvider {
                            let source = keyVault.keySource(
                                for: vaultProvider,
                                customEnvVar: profile.apiKeyEnvVar
                            )
                            let hasInline = !profile.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            HStack(spacing: 6) {
                                Image(systemName: (hasInline || source.isConfigured) ? "key.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle((hasInline || source.isConfigured) ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                                Text(hasInline ? "Using inline Digest override key" : "Credential status: \(source.badgeText)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if profile.backend.isLocal {
                        HStack {
                            Image(systemName: probeResult != nil ? "bolt.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(probeResult != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(probeResult != nil ? "Local endpoint reachable" : "Local server not reachable")
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(probeResult ?? "Start your local server, switch Provider above, or rely on MiniBox Auto-Fallback.")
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
                } else if profile.backend == .customCLI {
                    LabeledContent("Custom CLI Command") {
                        TextField("e.g. my-llm --json", text: $config.aiProfile.customCommand)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: 300)
                    }
                }

                HStack {
                    Image(systemName: fallbackStore.isEnabled ? "arrow.triangle.branch" : "bolt.slash")
                        .foregroundStyle(fallbackStore.isEnabled ? DigestAccent.emeraldTeal : .secondary)
                    Text(
                        fallbackStore.isEnabled
                            ? "Automatic fallback enabled (\(fallbackStore.fallbackProfile.badgeLabel)) if the primary provider is offline."
                            : "Automatic fallback is disabled in MiniBox Settings → AI Providers."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Section("Queue Behavior") {
                Toggle("Auto-process items on drop", isOn: $config.autoProcess)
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

                HStack {
                    Button("Reset AI Profile to Default") {
                        config.resetToDefaultProfile()
                        Task { await runProbe() }
                    }

                    Spacer()

                    Button("Clear Archived", role: .destructive) {
                        store.clearArchived()
                    }
                    .disabled(store.archivedItems.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .task {
            hasAccessibility = Permissions.hasAccessibilityPermission
            await runProbe()
        }
    }

    private func runProbe() async {
        guard config.aiProfile.backend.isLocal else {
            probeResult = nil
            return
        }
        isProbing = true
        defer { isProbing = false }
        probeResult = await engine.probeSplashModel(endpointURL: config.aiProfile.resolvedEndpointURL)
    }
}
