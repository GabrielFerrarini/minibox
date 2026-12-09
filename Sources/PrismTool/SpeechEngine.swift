import AVFoundation
import Foundation
import Observation

public enum SpeechPlaybackState: String, Equatable, Sendable {
    case idle
    case synthesizing
    case speaking
    case paused
}

public struct VoiceOption: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let language: String
    public let qualityRank: Int
    public let qualityLabel: String

    public init(
        id: String,
        name: String,
        language: String,
        qualityRank: Int,
        qualityLabel: String
    ) {
        self.id = id
        self.name = name
        self.language = language
        self.qualityRank = qualityRank
        self.qualityLabel = qualityLabel
    }

    public var languageBadge: String {
        AudioBriefLanguageDetector.displayBadge(for: language)
    }

    public var displayName: String {
        "\(name) · \(languageBadge) (\(qualityLabel))"
    }
}

@MainActor
@Observable
public final class SpeechEngine {
    public private(set) var state: SpeechPlaybackState = .idle
    public private(set) var progress: Double = 0.0
    public private(set) var currentText: String = ""
    public private(set) var currentLanguage: String = "en-US"
    public private(set) var activeVoiceName: String = ""
    public private(set) var activeVoiceQuality: String = ""
    public private(set) var activeProvider: AudioBriefVoiceProvider = .edgeNeural
    public private(set) var activeCharacterRange: NSRange? = nil
    public private(set) var lastFallbackNotice: String? = nil
    public private(set) var lastAudioFileURL: URL? = nil
    public var onAudioFileSaved: (@MainActor (URL) -> Void)?
    public var rate: Float = AudioBriefConfigStore.defaultRate

    private let synthesizer = AVSpeechSynthesizer()
    private let delegateBridge = SpeechDelegateBridge()

    private var audioPlayer: AVAudioPlayer?
    private let audioPlayerDelegate = AudioPlayerDelegateBridge()
    private var progressTimer: Timer?
    private var synthesisTask: Task<Void, Never>?

    /// Cache the last synthesized neural MP3 so Restart is instant (0ms).
    private var cachedAudioKey: String?
    private var cachedAudioData: Data?

    private var activeVoiceID: String = ""
    private var activeOpenAIModel: String = AudioBriefConfigStore.defaultOpenAIModel
    private var activeOpenAIKey: String?
    private var generation: UInt64 = 0
    private var activeTotalUTF16Length: Int = 0

    /// Novelty macOS system voices we avoid when automatically selecting the best offline voice.
    private static let noveltyVoiceNames: Set<String> = [
        "Albert", "Bad News", "Bahh", "Bells", "Boing", "Bubbles",
        "Cellos", "Deranged", "Eddy", "Flo", "Good News", "Grandma",
        "Grandpa", "Hysterical", "Jester", "Junior", "Kathy", "Organ",
        "Ralph", "Reed", "Rocko", "Sandy", "Shelley", "Superstar",
        "Trinoids", "Whisper", "Wobble", "Zarvox"
    ]

    public init() {
        synthesizer.delegate = delegateBridge
        delegateBridge.onEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleDelegateEvent(event)
            }
        }
        audioPlayerDelegate.onFinish = { [weak self] gen in
            Task { @MainActor [weak self] in
                self?.handleAudioPlayerFinished(generation: gen)
            }
        }
    }

    /// Speaks using the full AudioBrief configuration (Edge Neural, OpenAI TTS, or macOS Offline,
    /// picking the configured PT-BR or EN-US voice automatically for `language`).
    public func speak(
        text: String,
        language: String,
        config: AudioBriefConfigStore
    ) {
        let provider = config.voiceProvider
        let voiceID = config.resolvedVoiceID(for: language, provider: provider)
        speak(
            text: text,
            language: language,
            provider: provider,
            voiceID: voiceID,
            rate: config.rate,
            openAIModel: config.openAIModel,
            openAIAPIKey: config.effectiveOpenAIAPIKey()
        )
    }

    /// Backwards-compatible macOS-native speak entrypoint.
    public func speak(
        text: String,
        language: String,
        rate: Float? = nil,
        preferredVoiceIdentifier: String? = nil
    ) {
        speak(
            text: text,
            language: language,
            provider: .macOSNative,
            voiceID: preferredVoiceIdentifier ?? "",
            rate: rate ?? self.rate
        )
    }

    /// Speaks text through the selected provider, falling back gracefully to macOS native TTS if a neural engine fails.
    public func speak(
        text: String,
        language: String,
        provider: AudioBriefVoiceProvider,
        voiceID: String,
        rate: Float? = nil,
        openAIModel: String = AudioBriefConfigStore.defaultOpenAIModel,
        openAIAPIKey: String? = nil
    ) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            stop()
            return
        }

        if let rate {
            self.rate = min(max(rate, 0.35), 0.72)
        }

        cancelActivePlaybackOnly()

        generation &+= 1
        let activeGen = generation
        delegateBridge.setCurrentGeneration(activeGen)
        audioPlayerDelegate.setCurrentGeneration(activeGen)

        currentText = cleaned
        currentLanguage = language
        activeProvider = provider
        activeVoiceID = voiceID
        activeOpenAIModel = openAIModel
        activeOpenAIKey = openAIAPIKey
        activeTotalUTF16Length = max(1, (cleaned as NSString).length)
        progress = 0.0
        activeCharacterRange = nil
        lastFallbackNotice = nil

        switch provider {
        case .macOSNative:
            speakWithMacOSNative(text: cleaned, language: language, preferredIdentifier: voiceID)

        case .edgeNeural, .openAI:
            let friendlyName = AudioBriefVoiceCatalog.displayName(forVoiceID: voiceID, provider: provider)
            activeVoiceName = friendlyName
            activeVoiceQuality = provider.shortBadge

            let cacheKey = "\(provider.rawValue)|\(openAIModel)|\(voiceID)|\(cleaned)"
            if cachedAudioKey == cacheKey, let data = cachedAudioData {
                playMP3Data(data, generation: activeGen)
                return
            }

            state = .synthesizing
            synthesisTask = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let mp3Data: Data
                    switch provider {
                    case .edgeNeural:
                        mp3Data = try await NeuralVoiceSynthesizer.shared.synthesizeEdgeNeural(
                            text: cleaned,
                            voiceID: voiceID
                        )
                    case .openAI:
                        mp3Data = try await NeuralVoiceSynthesizer.shared.synthesizeOpenAI(
                            text: cleaned,
                            voiceID: voiceID,
                            model: openAIModel,
                            apiKey: openAIAPIKey ?? ""
                        )
                    case .macOSNative:
                        return
                    }

                    guard !Task.isCancelled, self.generation == activeGen else { return }
                    self.cachedAudioKey = cacheKey
                    self.cachedAudioData = mp3Data
                    if let savedURL = AudioBriefStorage.saveAudioData(mp3Data, languageCode: language, ext: "mp3") {
                        self.lastAudioFileURL = savedURL
                        self.onAudioFileSaved?(savedURL)
                    }
                    self.playMP3Data(mp3Data, generation: activeGen)
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled, self.generation == activeGen else { return }
                    // Graceful offline/error fallback to best macOS voice so audio still plays
                    self.lastFallbackNotice = "\(provider.displayName) unavailable — using macOS voice"
                    self.activeProvider = .macOSNative
                    self.speakWithMacOSNative(text: cleaned, language: language, preferredIdentifier: nil)
                }
            }
        }
    }

    public func togglePlayPause() {
        switch state {
        case .speaking:
            pause()
        case .paused:
            resume()
        case .synthesizing:
            stop()
        case .idle:
            if !currentText.isEmpty {
                restart()
            }
        }
    }

    public func pause() {
        guard state == .speaking else { return }
        if let player = audioPlayer, player.isPlaying {
            player.pause()
            stopProgressTimer()
            state = .paused
            return
        }
        if synthesizer.pauseSpeaking(at: .word) {
            state = .paused
        }
    }

    public func resume() {
        guard state == .paused else { return }
        if let player = audioPlayer {
            player.rate = playbackRateMultiplier(for: rate)
            if player.play() {
                startProgressTimer()
                state = .speaking
            }
            return
        }
        if synthesizer.continueSpeaking() {
            state = .speaking
        }
    }

    public func restart() {
        guard !currentText.isEmpty else { return }
        if let player = audioPlayer {
            player.currentTime = 0
            player.rate = playbackRateMultiplier(for: rate)
            progress = 0.0
            if player.play() {
                startProgressTimer()
                state = .speaking
                return
            }
        }
        speak(
            text: currentText,
            language: currentLanguage,
            provider: activeProvider,
            voiceID: activeVoiceID,
            rate: rate,
            openAIModel: activeOpenAIModel,
            openAIAPIKey: activeOpenAIKey
        )
    }

    public func stop() {
        generation &+= 1
        delegateBridge.setCurrentGeneration(generation)
        audioPlayerDelegate.setCurrentGeneration(generation)
        cancelActivePlaybackOnly()
        state = .idle
        progress = 0.0
        activeCharacterRange = nil
    }

    public func updateRate(_ newRate: Float, restartIfSpeaking: Bool = true) {
        rate = min(max(newRate, 0.35), 0.72)

        // Neural MP3 playback supports live, seamless speed adjustment without restarting!
        if let player = audioPlayer {
            player.rate = playbackRateMultiplier(for: rate)
            return
        }

        if restartIfSpeaking && (state == .speaking || state == .paused) {
            restart()
        }
    }

    /// Exports (or returns cached) MP3 file URL for a briefing so the user can copy/paste the real audio file.
    public func exportMP3File(
        for text: String,
        language: String,
        existingURL: URL? = nil,
        config: AudioBriefConfigStore
    ) async -> URL? {
        if let existingURL, FileManager.default.fileExists(atPath: existingURL.path) {
            return existingURL
        }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        // Reuse cached in-memory MP3 if matching current text
        if cleaned == currentText, let existing = lastAudioFileURL, FileManager.default.fileExists(atPath: existing.path) {
            return existing
        }

        let exportProvider: AudioBriefVoiceProvider = (config.voiceProvider == .openAI && config.effectiveOpenAIAPIKey() != nil)
            ? .openAI
            : .edgeNeural
        let voiceID = config.resolvedVoiceID(for: language, provider: exportProvider)

        do {
            let mp3Data: Data
            if exportProvider == .openAI, let key = config.effectiveOpenAIAPIKey() {
                mp3Data = try await NeuralVoiceSynthesizer.shared.synthesizeOpenAI(
                    text: cleaned,
                    voiceID: voiceID,
                    model: config.openAIModel,
                    apiKey: key
                )
            } else {
                mp3Data = try await NeuralVoiceSynthesizer.shared.synthesizeEdgeNeural(
                    text: cleaned,
                    voiceID: voiceID
                )
            }
            let saved = AudioBriefStorage.saveAudioData(mp3Data, languageCode: language, ext: "mp3")
            if let saved {
                lastAudioFileURL = saved
            }
            return saved
        } catch {
            return nil
        }
    }

    // MARK: - Playback Internals

    private func cancelActivePlaybackOnly() {
        synthesisTask?.cancel()
        synthesisTask = nil
        stopProgressTimer()
        if let player = audioPlayer {
            player.stop()
            audioPlayer = nil
        }
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func playMP3Data(_ data: Data, generation activeGen: UInt64) {
        guard generation == activeGen else { return }
        do {
            let player = try AVAudioPlayer(data: data)
            player.delegate = audioPlayerDelegate
            player.enableRate = true
            player.rate = playbackRateMultiplier(for: rate)
            player.prepareToPlay()
            audioPlayer = player
            progress = 0.0
            if player.play() {
                state = .speaking
                startProgressTimer()
            } else {
                lastFallbackNotice = "Audio player could not start — using macOS voice"
                speakWithMacOSNative(text: currentText, language: currentLanguage, preferredIdentifier: nil)
            }
        } catch {
            lastFallbackNotice = "Could not decode neural audio — using macOS voice"
            speakWithMacOSNative(text: currentText, language: currentLanguage, preferredIdentifier: nil)
        }
    }

    private func speakWithMacOSNative(
        text: String,
        language: String,
        preferredIdentifier: String?
    ) {
        let voice = Self.bestVoice(
            forLanguage: language,
            preferredIdentifier: preferredIdentifier
        )
        activeVoiceName = voice?.name ?? "System Voice"
        activeVoiceQuality = voice.map(Self.qualityLabel(for:)) ?? "macOS"

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = self.rate
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0.05
        utterance.postUtteranceDelay = 0.05

        state = .speaking
        synthesizer.speak(utterance)
    }

    private func startProgressTimer() {
        stopProgressTimer()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAudioPlayerProgress()
            }
        }
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func refreshAudioPlayerProgress() {
        guard let player = audioPlayer, player.duration > 0 else { return }
        progress = min(1.0, max(0.0, player.currentTime / player.duration))
    }

    private func handleAudioPlayerFinished(generation eventGen: UInt64) {
        guard eventGen == generation else { return }
        stopProgressTimer()
        progress = 1.0
        state = .idle
    }

    private func playbackRateMultiplier(for speechRate: Float) -> Float {
        let normalized = 1.0 + ((speechRate - AudioBriefConfigStore.defaultRate) / 0.06) * 0.2
        return min(max(normalized, 0.7), 1.8)
    }

    // MARK: - macOS Offline Voice Discovery & Quality Ranking

    public static func availableVoices(matchingLanguagePrefix prefix: String? = nil) -> [VoiceOption] {
        let allVoices = AVSpeechSynthesisVoice.speechVoices()
        let filtered: [AVSpeechSynthesisVoice]
        if let prefix, !prefix.isEmpty {
            let lower = prefix.lowercased()
            filtered = allVoices.filter { $0.language.lowercased().hasPrefix(lower) }
        } else {
            filtered = allVoices
        }

        return filtered
            .filter { !noveltyVoiceNames.contains($0.name) }
            .map { voice in
                VoiceOption(
                    id: voice.identifier,
                    name: voice.name,
                    language: voice.language,
                    qualityRank: qualityRank(for: voice),
                    qualityLabel: qualityLabel(for: voice)
                )
            }
            .sorted { lhs, rhs in
                if lhs.qualityRank != rhs.qualityRank {
                    return lhs.qualityRank > rhs.qualityRank
                }
                let lhsPrimary = lhs.language.lowercased().hasPrefix("pt") || lhs.language.lowercased().hasPrefix("en")
                let rhsPrimary = rhs.language.lowercased().hasPrefix("pt") || rhs.language.lowercased().hasPrefix("en")
                if lhsPrimary != rhsPrimary {
                    return lhsPrimary
                }
                if lhs.language != rhs.language {
                    return lhs.language < rhs.language
                }
                return lhs.name < rhs.name
            }
    }

    public static func bestVoice(
        forLanguage languageCode: String,
        preferredIdentifier: String? = nil
    ) -> AVSpeechSynthesisVoice? {
        let normalizedTarget = languageCode.lowercased()
        let baseLang = String(normalizedTarget.split(separator: "-").first ?? Substring(normalizedTarget))

        if let preferredIdentifier,
           !preferredIdentifier.isEmpty,
           let preferred = AVSpeechSynthesisVoice(identifier: preferredIdentifier) {
            let prefBase = String(preferred.language.lowercased().split(separator: "-").first ?? "")
            if prefBase == baseLang || baseLang.isEmpty {
                return preferred
            }
        }

        let installed = AVSpeechSynthesisVoice.speechVoices()
        let exactMatches = installed.filter { $0.language.lowercased() == normalizedTarget }
        if let bestExact = pickHighestQuality(from: exactMatches) {
            return bestExact
        }

        let familyMatches = installed.filter { $0.language.lowercased().hasPrefix(baseLang) }
        if let bestFamily = pickHighestQuality(from: familyMatches) {
            return bestFamily
        }

        return AVSpeechSynthesisVoice(language: languageCode)
            ?? AVSpeechSynthesisVoice(language: "en-US")
            ?? installed.first
    }

    private static func pickHighestQuality(from voices: [AVSpeechSynthesisVoice]) -> AVSpeechSynthesisVoice? {
        guard !voices.isEmpty else { return nil }
        let natural = voices.filter { !noveltyVoiceNames.contains($0.name) }
        let pool = natural.isEmpty ? voices : natural

        return pool.sorted { lhs, rhs in
            let lRank = qualityRank(for: lhs)
            let rRank = qualityRank(for: rhs)
            if lRank != rRank { return lRank > rRank }

            let preferredNames = ["Samantha", "Ava", "Zoe", "Evan", "Luciana", "Felipe", "Joana", "Daniel"]
            let lFav = preferredNames.firstIndex(of: lhs.name) ?? Int.max
            let rFav = preferredNames.firstIndex(of: rhs.name) ?? Int.max
            if lFav != rFav { return lFav < rFav }

            return lhs.name < rhs.name
        }.first
    }

    private static func qualityRank(for voice: AVSpeechSynthesisVoice) -> Int {
        switch voice.quality {
        case .premium: return 3
        case .enhanced: return 2
        default: return 1
        }
    }

    private static func qualityLabel(for voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        default: return "Standard"
        }
    }

    // MARK: - AVSpeechSynthesizer Delegate Event Handling

    private func handleDelegateEvent(_ event: SpeechDelegateEvent) {
        guard event.generation == generation else { return }

        switch event.kind {
        case .started:
            state = .speaking
        case .paused:
            state = .paused
        case .continued:
            state = .speaking
        case .progress(let location, let length):
            activeCharacterRange = NSRange(location: location, length: length)
            let endPos = min(activeTotalUTF16Length, location + length)
            progress = min(1.0, max(0.0, Double(endPos) / Double(max(1, activeTotalUTF16Length))))
        case .finished:
            progress = 1.0
            activeCharacterRange = nil
            state = .idle
        case .cancelled:
            activeCharacterRange = nil
            state = .idle
        }
    }
}

// MARK: - Concurrency-Safe Delegate Bridges

private struct SpeechDelegateEvent: Sendable {
    enum Kind: Sendable {
        case started
        case paused
        case continued
        case progress(location: Int, length: Int)
        case finished
        case cancelled
    }

    let generation: UInt64
    let kind: Kind
}

private final class SpeechDelegateBridge: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var currentGeneration: UInt64 = 0
    var onEvent: (@Sendable (SpeechDelegateEvent) -> Void)?

    func setCurrentGeneration(_ generation: UInt64) {
        lock.lock()
        currentGeneration = generation
        lock.unlock()
    }

    private func activeGeneration() -> UInt64 {
        lock.lock()
        let gen = currentGeneration
        lock.unlock()
        return gen
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        onEvent?(SpeechDelegateEvent(generation: activeGeneration(), kind: .started))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
        onEvent?(SpeechDelegateEvent(generation: activeGeneration(), kind: .paused))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {
        onEvent?(SpeechDelegateEvent(generation: activeGeneration(), kind: .continued))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onEvent?(SpeechDelegateEvent(generation: activeGeneration(), kind: .finished))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onEvent?(SpeechDelegateEvent(generation: activeGeneration(), kind: .cancelled))
    }

    func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        onEvent?(SpeechDelegateEvent(
            generation: activeGeneration(),
            kind: .progress(location: characterRange.location, length: characterRange.length)
        ))
    }
}

private final class AudioPlayerDelegateBridge: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var currentGeneration: UInt64 = 0
    var onFinish: (@Sendable (UInt64) -> Void)?

    func setCurrentGeneration(_ generation: UInt64) {
        lock.lock()
        currentGeneration = generation
        lock.unlock()
    }

    private func activeGeneration() -> UInt64 {
        lock.lock()
        let gen = currentGeneration
        lock.unlock()
        return gen
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish?(activeGeneration())
    }
}
