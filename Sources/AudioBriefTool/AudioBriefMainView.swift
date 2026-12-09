import AppKit
import MiniBoxCore
import SwiftUI

@MainActor
public struct AudioBriefMainView: View {
    @Bindable private var config: AudioBriefConfigStore
    let speechEngine: SpeechEngine
    let hudState: AudioBriefHUDState
    let onBriefText: (String, Bool) -> Void
    let onBriefClipboard: () -> Void
    let onPlayRecord: (AudioBriefRecord) -> Void
    let onCopyAudioRecord: (AudioBriefRecord) -> Void
    let onTogglePlayPause: () -> Void
    let onRestart: () -> Void
    let onStop: () -> Void
    let onCycleSpeed: () -> Void

    @State private var draftText: String = Self.sampleEnglishText
    @State private var splashModel: String?
    @State private var ptMacVoices: [VoiceOption] = []
    @State private var enMacVoices: [VoiceOption] = []

    private static let sampleEnglishText = """
    During Tuesday's deploy of the checkout worker, p99 latency jumped from 140ms to 2.1 seconds because the new connection pool shipped with max_idle set to 4 instead of 32, starving bursts under normal traffic. We rolled back at 14:20 UTC and p99 recovered within 12 minutes. Zero payment failures occurred, and the fix PR adds a startup assertion plus a canary latency gate before traffic shifts beyond 10 percent.
    """

    private static let samplePortugueseText = """
    Na revisão de arquitetura de hoje, decidimos migrar a fila de notificações para processamento assíncrono em lote para reduzir o custo de banco de dados em cerca de 40 por cento no próximo mês. O primeiro marco entrega o consumidor com retentativa exponencial até sexta-feira, mantendo o fluxo atual como fallback seguro durante o rollout gradual para 15 por cento dos usuários.
    """

    public init(
        config: AudioBriefConfigStore = .shared,
        speechEngine: SpeechEngine,
        hudState: AudioBriefHUDState,
        onBriefText: @escaping (String, Bool) -> Void,
        onBriefClipboard: @escaping () -> Void,
        onPlayRecord: @escaping (AudioBriefRecord) -> Void,
        onCopyAudioRecord: @escaping (AudioBriefRecord) -> Void = { _ in },
        onTogglePlayPause: @escaping () -> Void,
        onRestart: @escaping () -> Void,
        onStop: @escaping () -> Void,
        onCycleSpeed: @escaping () -> Void
    ) {
        self.config = config
        self.speechEngine = speechEngine
        self.hudState = hudState
        self.onBriefText = onBriefText
        self.onBriefClipboard = onBriefClipboard
        self.onPlayRecord = onPlayRecord
        self.onCopyAudioRecord = onCopyAudioRecord
        self.onTogglePlayPause = onTogglePlayPause
        self.onRestart = onRestart
        self.onStop = onStop
        self.onCycleSpeed = onCycleSpeed
    }

    private var trimmedDraft: String {
        draftText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var draftWordCount: Int {
        trimmedDraft.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    private var draftLanguageBadge: String {
        guard !trimmedDraft.isEmpty else { return "—" }
        return AudioBriefLanguageDetector.displayBadge(
            for: AudioBriefLanguageDetector.detectLanguageCode(for: trimmedDraft)
        )
    }

    private var isPlaybackActive: Bool {
        speechEngine.state == .speaking || speechEngine.state == .paused || speechEngine.state == .synthesizing
    }

    public var body: some View {
        MiniAppStageContainer(
            title: "AudioBrief",
            subtitle: "Turn long AI walls of text into a natural 30-second spoken briefing — rest your eyes, stay informed.",
            symbolName: "waveform.circle.fill",
            statusColor: splashModel != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber,
            statusHelp: splashModel != nil
                ? "Local Splash ready (\(splashModel ?? ""))"
                : "Local Splash offline — trimmed excerpt fallback available",
            accent: AudioBriefTheme.accent,
            density: .regular,
            scrollable: true,
            showsHeaderDivider: true
        ) {
            HStack(spacing: 8) {
                if isPlaybackActive {
                    MiniAppActionButton(
                        speechEngine.state == .speaking ? "Pause" : "Resume",
                        symbolName: speechEngine.state == .speaking ? "pause.fill" : "play.fill",
                        variant: .secondary,
                        size: .compact
                    ) {
                        onTogglePlayPause()
                    }
                }

                MiniAppActionButton(
                    "Audio Folder",
                    symbolName: "folder",
                    variant: .ghost,
                    size: .compact
                ) {
                    AudioBriefStorage.openAudioFolder()
                }

                MiniAppActionButton(
                    "Brief Clipboard",
                    symbolName: "doc.on.clipboard",
                    variant: .secondary,
                    size: .compact
                ) {
                    onBriefClipboard()
                }
            }
        } content: {
            if isPlaybackActive || hudState.record != nil {
                nowPlayingSection
            }

            composerSection
            historySection
        } footer: {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(splashModel != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber)
                        .frame(width: 6, height: 6)
                    Text(splashModel != nil
                        ? "Splash · \(shortModelName(splashModel ?? ""))"
                        : "Splash offline · Direct excerpt ready")
                        .font(MiniBoxTheme.fontMonoCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 6) {
                    Text("Highlight anywhere & press")
                        .font(MiniBoxTheme.fontRowSubtitle)
                        .foregroundStyle(.secondary)
                    KeycapPill("⌘⇧L", compact: true, accent: AudioBriefTheme.accent)
                }
            }
        }
        .task {
            ptMacVoices = SpeechEngine.availableVoices(matchingLanguagePrefix: "pt")
            enMacVoices = SpeechEngine.availableVoices(matchingLanguagePrefix: "en")
            splashModel = await AudioBriefGenerator.shared.probeModel(endpointURL: config.endpointURL)
        }
    }

    // MARK: - Now Playing Strip

    private var nowPlayingSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Now Playing") {
                if let record = hudState.record {
                    Text("\(record.languageBadge) · ~\(record.estimatedSeconds)s")
                        .font(MiniBoxTheme.fontMonoCaption)
                        .foregroundStyle(.secondary)
                }
            }

            MiniAppSurface(
                cornerRadius: MiniBoxTheme.radiusMD,
                padding: 14,
                elevated: true,
                highlighted: speechEngine.state == .speaking
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(AudioBriefTheme.accent)
                            .symbolEffect(.pulse, options: .repeating, isActive: speechEngine.state == .speaking)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(hudState.record?.sourceAppName ?? "Active Briefing")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text(
                                speechEngine.state == .synthesizing
                                    ? "Generating neural voice (\(speechEngine.activeVoiceName))…"
                                    : (speechEngine.activeVoiceName.isEmpty
                                        ? "Ready to play"
                                        : "\(speechEngine.activeVoiceName) · \(speechEngine.activeVoiceQuality)")
                            )
                            .font(MiniBoxTheme.fontMonoCaption)
                            .foregroundStyle(.secondary)
                        }

                        Spacer()

                        MiniAppActionButton(
                            speechEngine.state == .speaking ? "Pause" : "Play",
                            symbolName: speechEngine.state == .speaking ? "pause.fill" : "play.fill",
                            variant: .primary,
                            size: .compact
                        ) {
                            onTogglePlayPause()
                        }

                        MiniAppIconButton(symbolName: "gobackward", help: "Restart briefing", size: 26) {
                            onRestart()
                        }

                        MiniAppIconButton(symbolName: "stop.fill", help: "Stop playback", size: 26) {
                            onStop()
                        }

                        if let activeRecord = hudState.record {
                            MiniAppActionButton(
                                "Copy MP3",
                                symbolName: "square.and.arrow.up",
                                variant: .secondary,
                                size: .compact
                            ) {
                                onCopyAudioRecord(activeRecord)
                            }
                        }

                        MiniAppActionButton(
                            config.speedPreset.label,
                            variant: .secondary,
                            size: .compact
                        ) {
                            onCycleSpeed()
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(MiniBoxTheme.subtleFill)
                                .frame(height: 5)
                            Capsule(style: .continuous)
                                .fill(AudioBriefTheme.accent)
                                .frame(width: max(5, geo.size.width * CGFloat(speechEngine.progress)), height: 5)
                                .animation(.linear(duration: 0.12), value: speechEngine.progress)
                        }
                    }
                    .frame(height: 5)

                    if let script = hudState.record?.script, !script.isEmpty {
                        Text(script)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    // MARK: - Composer & Quick Controls

    private var composerSection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Listen to Any Text") {
                HStack(spacing: 6) {
                    sampleChip("EN Sample") { draftText = Self.sampleEnglishText }
                    sampleChip("PT-BR Sample") { draftText = Self.samplePortugueseText }
                    sampleChip("Paste") {
                        if let str = NSPasteboard.general.string(forType: .string), !str.isEmpty {
                            draftText = str
                        }
                    }
                    if !draftText.isEmpty {
                        sampleChip("Clear") { draftText = "" }
                    }
                }
            }

            MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 14, elevated: true) {
                VStack(alignment: .leading, spacing: 12) {
                    TextEditor(text: $draftText)
                        .font(.system(size: 12.5))
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .frame(minHeight: 112, maxHeight: 165)
                        .background(
                            RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM, style: .continuous)
                                .fill(MiniBoxTheme.subtleFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM, style: .continuous)
                                .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
                        )

                    // Inline Row 1: Language Mode, Voice Engine, Length, Speed
                    HStack(spacing: 12) {
                        // Output Language (Auto / PT-BR / EN)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("LANGUAGE")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 4) {
                                ForEach(AudioBriefLanguageMode.allCases) { mode in
                                    selectablePill(
                                        mode.shortLabel,
                                        selected: config.languageMode == mode
                                    ) {
                                        config.languageMode = mode
                                    }
                                }
                            }
                        }

                        // Voice Engine (Edge Neural / OpenAI / macOS)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("VOICE ENGINE")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 4) {
                                ForEach(AudioBriefVoiceProvider.allCases) { provider in
                                    selectablePill(
                                        provider.shortBadge,
                                        selected: config.voiceProvider == provider
                                    ) {
                                        config.voiceProvider = provider
                                    }
                                }
                            }
                        }

                        Spacer(minLength: 4)

                        // Target Length (20s / 30s / 45s)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("LENGTH")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 4) {
                                ForEach(AudioBriefLengthPreset.allCases) { preset in
                                    selectablePill(
                                        preset.label,
                                        selected: config.lengthPreset == preset
                                    ) {
                                        config.lengthPreset = preset
                                    }
                                }
                            }
                        }

                        // Speed (1.0× / 1.2× / 1.4×)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("SPEED")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 4) {
                                ForEach(AudioBriefSpeedPreset.allCases) { preset in
                                    selectablePill(
                                        preset.label,
                                        selected: config.speedPreset == preset
                                    ) {
                                        config.speedPreset = preset
                                        speechEngine.updateRate(preset.speechRate, restartIfSpeaking: true)
                                    }
                                }
                            }
                        }
                    }

                    // Inline Row 2: Independent Voice Pickers for PT-BR & English
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("PT-BR VOICE")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 6) {
                                ptBRQuickPicker
                                    .controlSize(.small)
                                MiniAppIconButton(
                                    symbolName: "play.fill",
                                    help: "Preview PT-BR voice",
                                    size: 22,
                                    tint: AudioBriefTheme.accent
                                ) {
                                    speechEngine.speak(
                                        text: "Olá! Aqui é o AudioBrief no MiniBox, pronto para resumir textos longos em trinta segundos.",
                                        language: "pt-BR",
                                        config: config
                                    )
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("ENGLISH VOICE")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 6) {
                                enUSQuickPicker
                                    .controlSize(.small)
                                MiniAppIconButton(
                                    symbolName: "play.fill",
                                    help: "Preview English voice",
                                    size: 22,
                                    tint: AudioBriefTheme.accent
                                ) {
                                    speechEngine.speak(
                                        text: "Hey, this is AudioBrief in MiniBox, turning long walls of text into a crisp thirty-second briefing.",
                                        language: "en-US",
                                        config: config
                                    )
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Rectangle()
                        .fill(MiniBoxTheme.hairline)
                        .frame(height: 1)

                    HStack(spacing: 10) {
                        Text("\(draftWordCount) words · \(draftLanguageBadge)")
                            .font(MiniBoxTheme.fontMonoMeta)
                            .foregroundStyle(.secondary)

                        Spacer()

                        MiniAppActionButton(
                            "Read Direct",
                            symbolName: "speaker.wave.2",
                            variant: .secondary,
                            size: .regular,
                            isDisabled: trimmedDraft.isEmpty
                        ) {
                            onBriefText(trimmedDraft, true)
                        }

                        MiniAppActionButton(
                            "Brief & Listen",
                            symbolName: "waveform",
                            keycap: "⌘⇧L",
                            variant: .primary,
                            size: .regular,
                            isDisabled: trimmedDraft.isEmpty
                        ) {
                            onBriefText(trimmedDraft, false)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Recent Briefings History (Last 10)

    private var historySection: some View {
        VStack(alignment: .leading, spacing: MiniBoxTheme.spaceSM) {
            MiniAppSectionHeader("Recent Briefings", count: config.history.count) {
                if !config.history.isEmpty {
                    MiniAppActionButton(
                        "Clear History",
                        variant: .ghost,
                        size: .compact
                    ) {
                        config.clearHistory()
                    }
                }
            }

            if config.history.isEmpty {
                MiniAppSurface(cornerRadius: MiniBoxTheme.radiusMD, padding: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "ear.and.waveform")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(AudioBriefTheme.accent.opacity(0.85))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("No briefings yet")
                                .font(MiniBoxTheme.fontRowTitle)
                            Text("Highlight any long message, doc, or AI response and press ⌘⇧L — your last 10 spoken briefings stay here for instant replay.")
                                .font(MiniBoxTheme.fontRowSubtitle)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(config.history) { record in
                        historyRow(record)
                    }
                }
            }
        }
    }

    private func historyRow(_ record: AudioBriefRecord) -> some View {
        let isThisRecordActive = hudState.record?.id == record.id && speechEngine.state == .speaking

        return MiniAppSurface(
            cornerRadius: MiniBoxTheme.radiusMD,
            padding: 12,
            elevated: false,
            highlighted: isThisRecordActive
        ) {
            HStack(alignment: .top, spacing: 12) {
                MiniAppIconButton(
                    symbolName: isThisRecordActive ? "pause.fill" : "play.fill",
                    help: isThisRecordActive ? "Pause briefing" : "Play briefing",
                    size: 30,
                    tint: AudioBriefTheme.accent
                ) {
                    if isThisRecordActive {
                        onTogglePlayPause()
                    } else {
                        onPlayRecord(record)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(record.sourceAppName)
                            .font(MiniBoxTheme.fontRowTitle)

                        Text(record.languageBadge)
                            .font(MiniBoxTheme.fontMonoCaption)
                            .foregroundStyle(AudioBriefTheme.accent)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(AudioBriefTheme.accent.opacity(0.14)))

                        Text("~\(record.estimatedSeconds)s · \(record.wordCount)w")
                            .font(MiniBoxTheme.fontMonoCaption)
                            .foregroundStyle(.secondary)

                        if record.usedFallback {
                            Text("Direct")
                                .font(MiniBoxTheme.fontMonoCaption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(MiniBoxTheme.subtleFill))
                        }

                        Spacer()

                        Text(record.createdAt, style: .relative)
                            .font(MiniBoxTheme.fontMonoCaption)
                            .foregroundStyle(.tertiary)
                    }

                    Text(record.script)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary.opacity(0.84))
                        .lineLimit(2)
                        .textSelection(.enabled)
                }

                HStack(spacing: 5) {
                    MiniAppIconButton(
                        symbolName: "square.and.arrow.up",
                        help: "Copy MP3 audio file to clipboard (⌘V in Slack, WhatsApp, Finder)",
                        size: 26,
                        tint: record.audioFileURL != nil ? AudioBriefTheme.accent : .primary
                    ) {
                        onCopyAudioRecord(record)
                    }

                    if let fileURL = record.audioFileURL {
                        MiniAppIconButton(
                            symbolName: "folder",
                            help: "Reveal MP3 in Finder",
                            size: 26,
                            tint: .secondary
                        ) {
                            AudioBriefStorage.revealInFinder(fileURL)
                        }
                    }

                    MiniAppIconButton(symbolName: "doc.on.doc", help: "Copy spoken script", size: 26) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(record.script, forType: .string)
                        ToastHUD.shared.show(
                            title: "Briefing Script Copied",
                            symbolName: "doc.on.clipboard.fill",
                            accent: MiniBoxTheme.signalGreen
                        )
                    }

                    MiniAppIconButton(symbolName: "trash", help: "Remove from history", size: 26, tint: .secondary) {
                        config.removeBriefing(id: record.id)
                    }
                }
            }
        }
    }

    // MARK: - Small UI Helpers

    @ViewBuilder
    private var ptBRQuickPicker: some View {
        switch config.voiceProvider {
        case .edgeNeural:
            Picker("", selection: $config.edgeVoicePTBR) {
                ForEach(AudioBriefVoiceCatalog.edgePTBR) { voice in
                    Text(voice.name).tag(voice.id)
                }
            }
            .labelsHidden()
        case .openAI:
            Picker("", selection: $config.openAIVoicePTBR) {
                ForEach(AudioBriefVoiceCatalog.openAIVoices) { voice in
                    Text(voice.name).tag(voice.id)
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
    private var enUSQuickPicker: some View {
        switch config.voiceProvider {
        case .edgeNeural:
            Picker("", selection: $config.edgeVoiceENUS) {
                ForEach(AudioBriefVoiceCatalog.edgeENUS) { voice in
                    Text(voice.name).tag(voice.id)
                }
            }
            .labelsHidden()
        case .openAI:
            Picker("", selection: $config.openAIVoiceENUS) {
                ForEach(AudioBriefVoiceCatalog.openAIVoices) { voice in
                    Text(voice.name).tag(voice.id)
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

    private func sampleChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(MiniBoxTheme.subtleFill))
                .overlay(Capsule().strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }

    private func selectablePill(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(selected ? .white : .primary.opacity(0.78))
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM - 1, style: .continuous)
                        .fill(selected ? AudioBriefTheme.accent : MiniBoxTheme.subtleFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: MiniBoxTheme.radiusSM - 1, style: .continuous)
                        .strokeBorder(selected ? Color.clear : MiniBoxTheme.hairline, lineWidth: 0.75)
                )
        }
        .buttonStyle(.plain)
    }

    private func shortModelName(_ model: String) -> String {
        model.split(separator: "/").last.map(String.init) ?? model
    }
}
