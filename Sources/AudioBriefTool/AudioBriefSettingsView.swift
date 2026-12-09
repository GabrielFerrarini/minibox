import AVFoundation
import MiniBoxCore
import SwiftUI

@MainActor
public struct AudioBriefSettingsView: View {
    @Bindable private var config: AudioBriefConfigStore
    let speechEngine: SpeechEngine

    @State private var voices: [VoiceOption] = []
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

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: MiniBoxTheme.spaceLG) {
                voiceAndSpeechSection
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
            voices = SpeechEngine.availableVoices()
            hasAccessibility = Permissions.hasAccessibilityPermission
            await probeSplash()
        }
    }

    // MARK: - Voice & Speech Section

    private var voiceAndSpeechSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Voice & Speech") {
                MiniAppActionButton(
                    speechEngine.state == .speaking ? "Stop Preview" : "Preview Voice",
                    symbolName: speechEngine.state == .speaking ? "stop.fill" : "play.fill",
                    variant: .secondary,
                    size: .compact
                ) {
                    if speechEngine.state == .speaking {
                        speechEngine.stop()
                    } else {
                        previewSelectedVoice()
                    }
                }
            }

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 14) {
                    // Voice Override Picker
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Preferred macOS Voice")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text("Automatic picks the highest-quality Premium or Enhanced voice for the detected language (PT-BR / EN).")
                                .font(MiniBoxTheme.fontRowSubtitle)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 10)
                        Picker("", selection: $config.voiceIdentifier) {
                            Text("Auto (Best Quality)").tag("")
                            ForEach(voices) { voice in
                                Text(voice.displayName).tag(voice.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 225)
                    }

                    hairline

                    // Speaking Speed
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Speaking Speed")
                                    .font(MiniBoxTheme.fontRowTitle)
                                Text("AVSpeechSynthesizer rate: \(String(format: "%.2f", config.rate)) (\(config.speedPreset.label))")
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

                    // Target Briefing Length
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

    // MARK: - Local Splash Engine Section

    private var splashEngineSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Local Splash Engine") {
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

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: splashModel != nil ? "bolt.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(splashModel != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(splashModel != nil ? "Splash reachable" : "Splash offline — direct excerpt fallback active")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text(splashModel ?? "AudioBrief auto-probes /v1/models with low reasoning effort.")
                                .font(MiniBoxTheme.fontMonoCaption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("ENDPOINT URL")
                            .font(.system(size: 9.5, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)

                        TextField("http://127.0.0.1:8000/v1", text: $config.endpointURL)
                            .textFieldStyle(.roundedBorder)
                            .font(MiniBoxTheme.fontMonoMeta)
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

    private func previewSelectedVoice() {
        let selectedVoice = voices.first(where: { $0.id == config.voiceIdentifier })
        let lang = selectedVoice?.language ?? "en-US"
        let sample = lang.lowercased().hasPrefix("pt")
            ? "Olá! Aqui é o AudioBrief. Feche os olhos por trinta segundos enquanto eu resumo o essencial para você."
            : "Hey, this is AudioBrief. Rest your eyes for thirty seconds while I give you the key takeaways."

        speechEngine.speak(
            text: sample,
            language: lang,
            rate: config.rate,
            preferredVoiceIdentifier: config.voiceIdentifier
        )
    }
}
