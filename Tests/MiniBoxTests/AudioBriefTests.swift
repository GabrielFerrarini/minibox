import AudioBriefTool
import Carbon.HIToolbox
import Foundation
import MiniBoxCore
import Testing

@Suite("AudioBrief Mini-App Tests")
struct AudioBriefTests {

    @Test("AudioBriefMiniApp satisfies MiniBox contract invariants and metadata")
    @MainActor
    func contractValidation() throws {
        let suiteName = "com.tiago.minibox.audiobrief.contract.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let app = AudioBriefMiniApp(config: AudioBriefConfigStore(defaults: defaults))
        let violations = MiniAppContractValidator.validate([app])
        #expect(violations.isEmpty, "Violations: \(violations)")

        #expect(app.id == "audiobrief")
        #expect(app.name == "AudioBrief")
        #expect(app.symbolName == "waveform.circle.fill")
        #expect(app.category == .text)
        #expect(app.defaultHotkey == HotkeyDescriptor(
            keyCode: UInt32(kVK_ANSI_L),
            carbonModifiers: UInt32(cmdKey | shiftKey)
        ))

        let toggleShortcut = try #require(app.additionalShortcuts.first(where: { $0.id == "audiobrief.toggle" }))
        #expect(toggleShortcut.symbolName == "playpause.fill")
        #expect(toggleShortcut.defaultHotkey == nil)
        #expect(app.makeMainView() != nil)
        #expect(app.makeSettingsView() != nil)
    }

    @Test("AudioBriefSanitizer strips think blocks, markdown formatting, code, headers, and URLs cleanly")
    func sanitizerCleansSpeechText() {
        let messy = """
        <think>
        Let me summarize this carefully for audio output.
        </think>
        ## Deployment Incident
        **TL;DR:** The `checkout-worker` service spiked to *2.1 seconds* latency.
        - Root cause was `max_idle` set to 4 instead of 32 (see [incident doc](https://internal.example.com/inc/42)).
        - Full metrics are at https://grafana.example.com/d/abc123?from=now-6h and www.status.example.com.
        ```swift
        let maxIdle = 32
        ```
        - **Next step:** Ship the canary gate before Friday.
        """

        let cleaned = AudioBriefSanitizer.cleanForSpeech(messy)

        #expect(!cleaned.contains("<think>"))
        #expect(!cleaned.contains("</think>"))
        #expect(!cleaned.contains("Let me summarize"))
        #expect(!cleaned.contains("**"))
        #expect(!cleaned.contains("`"))
        #expect(!cleaned.contains("##"))
        #expect(!cleaned.contains("https://"))
        #expect(!cleaned.contains("www.status.example.com"))
        #expect(!cleaned.contains("```"))
        #expect(cleaned.contains("Deployment Incident"))
        #expect(cleaned.contains("checkout-worker"))
        #expect(cleaned.contains("incident doc"))
        #expect(cleaned.contains("Next step:"))
    }

    @Test("AudioBriefSanitizer strips leading robot prefixes and unclosed think tags")
    func sanitizerStripsRobotPrefixesAndUnclosedThink() {
        let prefixed = "TL;DR: We rolled back the migration and latency is normal again."
        let cleanedPrefix = AudioBriefSanitizer.cleanForSpeech(prefixed)
        #expect(cleanedPrefix == "We rolled back the migration and latency is normal again.")

        let unclosed = "Latency recovered quickly.<think>still reasoning without closing tag"
        let cleanedUnclosed = AudioBriefSanitizer.cleanForSpeech(unclosed)
        #expect(cleanedUnclosed == "Latency recovered quickly.")
    }

    @Test("AudioBriefLanguageDetector accurately detects Portuguese (pt-BR) vs English (en-US)")
    func languageDetectionWorksForPortugueseAndEnglish() {
        let portugueseText = """
        A atualização do servidor foi concluída nesta manhã com redução de quarenta por cento no tempo de resposta. Não houve impacto para os clientes durante a migração.
        """
        let englishText = """
        The server upgrade completed this morning with a forty percent reduction in response latency. There was zero customer impact during the migration window.
        """

        let ptCode = AudioBriefLanguageDetector.detectLanguageCode(for: portugueseText)
        let enCode = AudioBriefLanguageDetector.detectLanguageCode(for: englishText)

        #expect(ptCode == "pt-BR")
        #expect(enCode == "en-US")
        #expect(AudioBriefLanguageDetector.displayBadge(for: ptCode) == "PT-BR")
        #expect(AudioBriefLanguageDetector.displayBadge(for: enCode) == "EN")
    }

    @Test("AudioBriefConfigStore persists scoped preferences and caps history at 10 records")
    @MainActor
    func configStorePersistenceAndHistoryCap() throws {
        let suiteName = "com.tiago.minibox.audiobrief.store.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AudioBriefConfigStore(defaults: defaults)
        store.endpointURL = "http://127.0.0.1:9001/v1"
        store.voiceIdentifier = "com.apple.voice.enhanced.pt-BR.Luciana"
        store.rate = 0.58
        store.targetSeconds = 45

        for idx in 1...12 {
            store.recordBriefing(AudioBriefRecord(
                sourceAppName: "App \(idx)",
                originalText: "Original text \(idx)",
                script: "Spoken script number \(idx).",
                languageCode: "en-US",
                estimatedSeconds: 25
            ))
        }

        // Verify UserDefaults keys follow Rule R06 (`minibox.audiobrief.*`)
        #expect(defaults.string(forKey: "minibox.audiobrief.endpointURL") == "http://127.0.0.1:9001/v1")
        #expect(defaults.string(forKey: "minibox.audiobrief.voiceIdentifier") == "com.apple.voice.enhanced.pt-BR.Luciana")
        #expect(defaults.integer(forKey: "minibox.audiobrief.targetSeconds") == 45)

        let reloaded = AudioBriefConfigStore(defaults: defaults)
        #expect(reloaded.endpointURL == "http://127.0.0.1:9001/v1")
        #expect(reloaded.voiceIdentifier == "com.apple.voice.enhanced.pt-BR.Luciana")
        #expect(abs(reloaded.rate - 0.58) < 0.001)
        #expect(reloaded.targetSeconds == 45)
        #expect(reloaded.history.count == 10)
        #expect(reloaded.history.first?.sourceAppName == "App 12")
    }

    @Test("AudioBriefGenerator fallback produces clean trimmed spoken excerpt")
    func fallbackBriefingProducesCleanExcerpt() {
        let longText = (1...140).map { "word\($0)" }.joined(separator: " ") + " https://example.com/drop"
        let result = AudioBriefGenerator.shared.makeFallbackBriefing(from: longText, targetSeconds: 30)

        #expect(result.usedFallback)
        #expect(!result.script.contains("https://"))
        let wordCount = result.script.split(whereSeparator: { $0.isWhitespace }).count
        #expect(wordCount <= 96)
        #expect(result.estimatedSeconds > 0)
    }

    @Test("AudioBriefLanguageMode resolves Auto, forced PT-BR, and forced EN-US and guides prompt translation")
    func languageModeAndPromptBuilder() {
        let englishText = "The server upgrade completed this morning with forty percent lower latency."
        let portugueseText = "A atualização do servidor foi concluída nesta manhã com quarenta por cento menos latência."

        #expect(AudioBriefLanguageMode.auto.resolveLanguageCode(for: englishText) == "en-US")
        #expect(AudioBriefLanguageMode.auto.resolveLanguageCode(for: portugueseText) == "pt-BR")
        #expect(AudioBriefLanguageMode.portugueseBR.resolveLanguageCode(for: englishText) == "pt-BR")
        #expect(AudioBriefLanguageMode.englishUS.resolveLanguageCode(for: portugueseText) == "en-US")

        let ptPrompt = AudioBriefPromptBuilder.systemPrompt(
            targetSeconds: 30,
            languageCode: "pt-BR",
            languageMode: .portugueseBR
        )
        #expect(ptPrompt.contains("Brazilian Portuguese (PT-BR)"))
        #expect(ptPrompt.contains("even if the source text is in English"))

        let enPrompt = AudioBriefPromptBuilder.systemPrompt(
            targetSeconds: 30,
            languageCode: "en-US",
            languageMode: .englishUS
        )
        #expect(enPrompt.contains("American English (en-US)"))
        #expect(enPrompt.contains("even if the source text is in Portuguese"))
    }

    @Test("AudioBriefConfigStore persists voice provider, language mode, and independent PT-BR / EN-US voices")
    @MainActor
    func perLanguageNeuralVoiceConfigPersistence() throws {
        let suiteName = "com.tiago.minibox.audiobrief.voices.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AudioBriefConfigStore(defaults: defaults)
        // Defaults should use Edge Neural house voices from animated-tour
        #expect(store.voiceProvider == .edgeNeural)
        #expect(store.languageMode == .auto)
        #expect(store.resolvedVoiceID(for: "pt-BR") == "pt-BR-ThalitaMultilingualNeural")
        #expect(store.resolvedVoiceID(for: "en-US") == "en-US-AndrewMultilingualNeural")

        // Customize independent PT-BR & EN-US voices across providers
        store.voiceProvider = .edgeNeural
        store.languageMode = .portugueseBR
        store.edgeVoicePTBR = "pt-BR-AntonioNeural"
        store.edgeVoiceENUS = "en-US-AvaMultilingualNeural"
        store.openAIVoicePTBR = "marin"
        store.openAIVoiceENUS = "cedar"
        store.openAIModel = "tts-1"

        #expect(defaults.string(forKey: AudioBriefDefaultsKey.voiceProvider) == "edge_neural")
        #expect(defaults.string(forKey: AudioBriefDefaultsKey.languageMode) == "pt-BR")
        #expect(defaults.string(forKey: AudioBriefDefaultsKey.edgeVoicePTBR) == "pt-BR-AntonioNeural")
        #expect(defaults.string(forKey: AudioBriefDefaultsKey.edgeVoiceENUS) == "en-US-AvaMultilingualNeural")

        let reloaded = AudioBriefConfigStore(defaults: defaults)
        #expect(reloaded.voiceProvider == .edgeNeural)
        #expect(reloaded.languageMode == .portugueseBR)
        #expect(reloaded.resolvedVoiceID(for: "pt-BR", provider: .edgeNeural) == "pt-BR-AntonioNeural")
        #expect(reloaded.resolvedVoiceID(for: "en-US", provider: .edgeNeural) == "en-US-AvaMultilingualNeural")
        #expect(reloaded.resolvedVoiceID(for: "pt-BR", provider: .openAI) == "marin")
        #expect(reloaded.resolvedVoiceID(for: "en-US", provider: .openAI) == "cedar")
        #expect(reloaded.openAIModel == "tts-1")
    }

    @Test("AudioBriefStorage saves MP3 audio data cleanly and attaches path to history record")
    @MainActor
    func audioFileStorageAndRecordAttachment() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-audiobrief-mp3-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fakeMP3 = Data([0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x01, 0xFF, 0xFB])
        let savedURL = try #require(
            AudioBriefStorage.saveAudioData(fakeMP3, languageCode: "pt-BR", ext: "mp3", directory: tempDir)
        )
        #expect(savedURL.pathExtension == "mp3")
        #expect(savedURL.lastPathComponent.contains("ptbr"))
        #expect(try Data(contentsOf: savedURL) == fakeMP3)

        let suiteName = "com.tiago.minibox.audiobrief.attach.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AudioBriefConfigStore(defaults: defaults)
        let record = AudioBriefRecord(
            sourceAppName: "Slack",
            originalText: "Texto longo de teste",
            script: "Resumo curto em áudio.",
            languageCode: "pt-BR",
            estimatedSeconds: 12
        )
        store.recordBriefing(record)
        store.attachAudioFile(savedURL, toRecordID: record.id)

        let reloaded = AudioBriefConfigStore(defaults: defaults)
        #expect(reloaded.history.first?.audioFilePath == savedURL.path)
        #expect(reloaded.history.first?.audioFileURL == savedURL)
    }
}
