import AVFoundation
import MiniBoxCore
import SwiftUI

@MainActor
public struct AudioBriefSettingsView: View {
    @Bindable private var config: AudioBriefConfigStore
    @Bindable private var prismConfig = PrismConfigStore.shared
    let speechEngine: SpeechEngine

    @State private var ptMacVoices: [VoiceOption] = []
    @State private var enMacVoices: [VoiceOption] = []
    @State private var edgeInvocation: EdgeTTSInvocation?
    @State private var splashModel: String?
    @State private var isProbing = false
    @State private var hasAccessibility = false

    public init(
        config: AudioBriefConfigStore = .shared,
        speechEngine: SpeechEngine
    ) {
        self.config = config
        self.speechEngine = speechEngine
    }

    private var isPreviewing: Bool {
        speechEngine.state == .speaking || speechEngine.state == .synthesizing
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: MiniBoxTheme.spaceLG) {
                voiceEngineAndLanguagesSection
                playbackTuningSection
                splashEngineSection
                accessibilitySection

                HStack {
                    Spacer()
                    MiniAppActionButton(
                        "Reset AudioBrief Defaults",
                        symbolName: "arrow.counterclockwise",
                        variant: .ghost,
                        size: .compact
                    ) {
                        config.resetDefaults()
                        speechEngine.updateRate(config.rate, restartIfSpeaking: false)
                    }
                }
            }
            .padding(22)
        }
        .background(MiniBoxTheme.canvasBackground)
        .environment(\.miniAppAccent, AudioBriefTheme.accent)
        .task {
            ptMacVoices = SpeechEngine.availableVoices(matchingLanguagePrefix: "pt")
            enMacVoices = SpeechEngine.availableVoices(matchingLanguagePrefix: "en")
            edgeInvocation = NeuralVoiceSynthesizer.discoverEdgeTTS()
            hasAccessibility = Permissions.hasAccessibilityPermission
            await probeSplash()
        }
    }

    // MARK: - Voice Engine & Per-Language Voices (PT-BR + EN-US)

    private var voiceEngineAndLanguagesSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Neural Voice Engine & Languages") {
                if isPreviewing {
                    MiniAppActionButton(
                        speechEngine.state == .synthesizing ? "Generating…" : "Stop Preview",
                        symbolName: "stop.fill",
                        variant: .secondary,
                        size: .compact
                    ) {
                        speechEngine.stop()
                    }
                }
            }

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 14) {
                    // Provider Picker
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Voice Provider")
                                    .font(MiniBoxTheme.fontRowTitle)
                                Text(config.voiceProvider.subtitle)
                                    .font(MiniBoxTheme.fontRowSubtitle)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 10)
                            Picker("", selection: $config.voiceProvider) {
                                ForEach(AudioBriefVoiceProvider.allCases) { provider in
                                    Text(provider.displayName).tag(provider)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 268)
                        }

                        providerStatusRow
                    }

                    hairline

                    // Output Language Mode (Auto / PT-BR / English)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Briefing Language")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text("Auto matches the selected text. Force PT-BR or English to translate and brief in that language.")
                                .font(MiniBoxTheme.fontRowSubtitle)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 10)
                        Picker("", selection: $config.languageMode) {
                            ForEach(AudioBriefLanguageMode.allCases) { mode in
                                Text(mode.shortLabel).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 200)
                    }

                    hairline

                    // PT-BR Voice Row
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("Português (BR) Voice")
                                    .font(MiniBoxTheme.fontRowTitle)
                                languageBadge("PT-BR")
                            }
                            Text("Used when briefing in Brazilian Portuguese.")
                                .font(MiniBoxTheme.fontRowSubtitle)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        ptBRVoicePicker
                            .frame(width: 210)

                        MiniAppIconButton(
                            symbolName: "play.fill",
                            help: "Preview PT-BR voice",
                            size: 26,
                            tint: AudioBriefTheme.accent
                        ) {
                            previewVoice(languageCode: "pt-BR")
                        }
                    }

                    hairline

                    // EN-US Voice Row
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("English (US) Voice")
                                    .font(MiniBoxTheme.fontRowTitle)
                                languageBadge("EN")
                            }
                            Text("Used when briefing in English.")
                                .font(MiniBoxTheme.fontRowSubtitle)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        enUSVoicePicker
                            .frame(width: 210)

                        MiniAppIconButton(
                            symbolName: "play.fill",
                            help: "Preview English voice",
                            size: 26,
                            tint: AudioBriefTheme.accent
                        ) {
                            previewVoice(languageCode: "en-US")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var providerStatusRow: some View {
        switch config.voiceProvider {
        case .edgeNeural:
            HStack(spacing: 8) {
                Circle()
                    .fill(edgeInvocation != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                    .frame(width: 6.5, height: 6.5)
                Text(
                    edgeInvocation != nil
                        ? "Ready via \(edgeInvocation!.displayLabel) — free Microsoft Neural voices (falls back to macOS if offline)."
                        : "uv / edge-tts not detected — install uv (`brew install uv`) or switch to macOS Offline."
                )
                .font(MiniBoxTheme.fontMonoCaption)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM, style: .continuous)
                    .fill(MiniBoxTheme.subtleFill)
            )

        case .openAI:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("OPENAI MODEL")
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        Picker("", selection: $config.openAIModel) {
                            ForEach(AudioBriefVoiceCatalog.openAIModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("OPENAI API KEY (OR ENV OPENAI_API_KEY)")
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        SecureField(
                            config.effectiveOpenAIAPIKey() != nil ? "Using OPENAI_API_KEY from environment" : "sk-...",
                            text: $config.openAIAPIKey
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(MiniBoxTheme.fontMonoMeta)
                    }
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM, style: .continuous)
                    .fill(MiniBoxTheme.subtleFill)
            )

        case .macOSNative:
            HStack(spacing: 8) {
                Circle()
                    .fill(MiniBoxTheme.signalGreen)
                    .frame(width: 6.5, height: 6.5)
                Text("100% offline Apple voices — zero network latency. Download Enhanced/Premium voices in System Settings → Accessibility → Spoken Content.")
                    .font(MiniBoxTheme.fontMonoCaption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM, style: .continuous)
                    .fill(MiniBoxTheme.subtleFill)
            )
        }
    }

    @ViewBuilder
    private var ptBRVoicePicker: some View {
        switch config.voiceProvider {
        case .edgeNeural:
            Picker("", selection: $config.edgeVoicePTBR) {
                ForEach(AudioBriefVoiceCatalog.edgePTBR) { voice in
                    Text(voice.displayLabel).tag(voice.id)
                }
            }
            .labelsHidden()

        case .openAI:
            Picker("", selection: $config.openAIVoicePTBR) {
                ForEach(AudioBriefVoiceCatalog.openAIVoices) { voice in
                    Text(voice.displayLabel).tag(voice.id)
                }
            }
            .labelsHidden()

        case .macOSNative:
            Picker("", selection: $config.macVoicePTBR) {
                Text("Auto (Best PT-BR)").tag("")
                ForEach(ptMacVoices) { voice in
                    Text(voice.displayName).tag(voice.id)
                }
            }
            .labelsHidden()
        }
    }

    @ViewBuilder
    private var enUSVoicePicker: some View {
        switch config.voiceProvider {
        case .edgeNeural:
            Picker("", selection: $config.edgeVoiceENUS) {
                ForEach(AudioBriefVoiceCatalog.edgeENUS) { voice in
                    Text(voice.displayLabel).tag(voice.id)
                }
            }
            .labelsHidden()

        case .openAI:
            Picker("", selection: $config.openAIVoiceENUS) {
                ForEach(AudioBriefVoiceCatalog.openAIVoices) { voice in
                    Text(voice.displayLabel).tag(voice.id)
                }
            }
            .labelsHidden()

        case .macOSNative:
            Picker("", selection: $config.macVoiceENUS) {
                Text("Auto (Best English)").tag("")
                ForEach(enMacVoices) { voice in
                    Text(voice.displayName).tag(voice.id)
                }
            }
            .labelsHidden()
        }
    }

    // MARK: - Speed & Briefing Length Section

    private var playbackTuningSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Playback & Length")

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Speaking Speed")
                                    .font(MiniBoxTheme.fontRowTitle)
                                Text("Multiplier: \(String(format: "%.2f×", config.audioPlaybackRateMultiplier)) (\(config.speedPreset.label)) — adjusts live during neural playback.")
                                    .font(MiniBoxTheme.fontMonoCaption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 4) {
                                ForEach(AudioBriefSpeedPreset.allCases) { preset in
                                    MiniAppActionButton(
                                        preset.label,
                                        variant: config.speedPreset == preset ? .primary : .secondary,
                                        size: .compact
                                    ) {
                                        config.speedPreset = preset
                                        speechEngine.updateRate(preset.speechRate, restartIfSpeaking: true)
                                    }
                                }
                            }
                        }

                        Slider(
                            value: Binding(
                                get: { Double(config.rate) },
                                set: { newVal in
                                    config.rate = Float(newVal)
                                    speechEngine.updateRate(Float(newVal), restartIfSpeaking: false)
                                }
                            ),
                            in: 0.42...0.68,
                            step: 0.01
                        )
                        .tint(AudioBriefTheme.accent)
                    }

                    hairline

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Target Briefing Length")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text("Guides word budget when Splash condenses long text.")
                                .font(MiniBoxTheme.fontRowSubtitle)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: $config.lengthPreset) {
                            ForEach(AudioBriefLengthPreset.allCases) { preset in
                                Text(preset.label).tag(preset)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 170)
                    }
                }
            }
        }
    }

    // MARK: - AI Condensation Provider Section (Any Cloud, Local, or CLI)

    private var splashEngineSection: some View {
        let profile = prismConfig.routing.audioBrief
        return VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Script Condensation AI Provider") {
                if profile.backend.isLocal {
                    MiniAppActionButton(
                        isProbing ? "Probing…" : "Probe",
                        symbolName: "antenna.radiowaves.left.and.right",
                        variant: .secondary,
                        size: .compact,
                        isDisabled: isProbing
                    ) {
                        Task { await probeSplash() }
                    }
                }
            }

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("PROVIDER / HARNESS")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)
                            Picker("", selection: $prismConfig.routing.audioBrief.backend) {
                                ForEach(PrismBackend.allCases) { backend in
                                    Text(backend.displayName).tag(backend)
                                }
                            }
                            .labelsHidden()
                            .onChange(of: prismConfig.routing.audioBrief.backend) { _, newBackend in
                                prismConfig.routing.audioBrief.endpointURL = newBackend.defaultEndpointURL
                                prismConfig.routing.audioBrief.apiKeyEnvVar = newBackend.defaultAPIKeyEnvVar
                                prismConfig.routing.audioBrief.model = MiniBoxModelCatalog.shared.preferredDefaultModel(
                                    for: newBackend,
                                    endpointURL: prismConfig.routing.audioBrief.endpointURL,
                                    apiKey: prismConfig.routing.audioBrief.apiKey,
                                    apiKeyEnvVar: prismConfig.routing.audioBrief.apiKeyEnvVar
                                )
                            }
                        }
                        .frame(maxWidth: .infinity)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("MODEL")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)
                            MiniBoxModelPicker(
                                backend: prismConfig.routing.audioBrief.backend,
                                model: $prismConfig.routing.audioBrief.model,
                                endpointURL: prismConfig.routing.audioBrief.endpointURL,
                                apiKey: prismConfig.routing.audioBrief.apiKey,
                                apiKeyEnvVar: prismConfig.routing.audioBrief.apiKeyEnvVar
                            )
                        }
                        .frame(maxWidth: .infinity)
                    }

                    if profile.backend.usesHTTP {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ENDPOINT URL")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)

                            TextField(profile.backend.defaultEndpointURL, text: $prismConfig.routing.audioBrief.endpointURL)
                                .textFieldStyle(.roundedBorder)
                                .font(MiniBoxTheme.fontMonoMeta)
                        }

                        if !profile.backend.isLocal {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("API KEY OVERRIDE (OPTIONAL — USES SETTINGS → AI PROVIDERS / ENV IF BLANK)")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .tracking(0.6)
                                    .foregroundStyle(.secondary)
                                SecureField("Shared key from MiniBox Settings → AI Providers", text: $prismConfig.routing.audioBrief.apiKey)
                                    .textFieldStyle(.roundedBorder)
                                    .font(MiniBoxTheme.fontMonoMeta)
                            }
                        } else {
                            HStack(spacing: 10) {
                                Image(systemName: splashModel != nil ? "bolt.circle.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(splashModel != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(splashModel != nil ? "Local server reachable" : "Local server offline — switch Provider above or use excerpt fallback")
                                        .font(MiniBoxTheme.fontRowTitle)
                                    Text(splashModel ?? "Endpoint: \(profile.resolvedEndpointURL)")
                                        .font(MiniBoxTheme.fontMonoCaption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Accessibility Section

    private var accessibilitySection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Text Selection Ingestion")

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                HStack(spacing: 12) {
                    Image(systemName: hasAccessibility ? "checkmark.seal.fill" : "hand.raised.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(hasAccessibility ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasAccessibility ? "Accessibility granted" : "Accessibility optional (recommended)")
                            .font(MiniBoxTheme.fontRowTitle)
                        Text(
                            hasAccessibility
                                ? "⌘⇧L reads selected text directly from any app with zero clipboard side-effects."
                                : "Without Accessibility, ⌘⇧L automatically falls back to your clipboard text."
                        )
                        .font(MiniBoxTheme.fontRowSubtitle)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    MiniAppActionButton(
                        "Open Settings",
                        variant: .secondary,
                        size: .compact
                    ) {
                        _ = Permissions.requestAccessibilityPermission()
                        Permissions.openAccessibilitySettings()
                    }
                }
            }
        }
    }

    private func languageBadge(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundStyle(AudioBriefTheme.accent)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(AudioBriefTheme.accent.opacity(0.14)))
    }

    private var hairline: some View {
        Rectangle()
            .fill(MiniBoxTheme.hairline)
            .frame(height: 1)
    }

    private func probeSplash() async {
        isProbing = true
        splashModel = await AudioBriefGenerator.shared.probeModel(endpointURL: config.endpointURL)
        isProbing = false
    }

    private func previewVoice(languageCode: String) {
        let sample = languageCode.lowercased().hasPrefix("pt")
            ? "Olá! Aqui é o AudioBrief no MiniBox. Descanse os olhos por trinta segundos enquanto eu te passo o essencial."
            : "Hey, this is AudioBrief in MiniBox. Rest your eyes for thirty seconds while I walk you through the key takeaways."

        speechEngine.speak(
            text: sample,
            language: languageCode,
            config: config
        )
    }
}
