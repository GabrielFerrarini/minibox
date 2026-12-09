import AVFoundation
import Foundation
import Observation

public enum SpeechPlaybackState: String, Equatable, Sendable {
    case idle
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
    public private(set) var activeCharacterRange: NSRange? = nil
    public var rate: Float = AudioBriefConfigStore.defaultRate

    private let synthesizer = AVSpeechSynthesizer()
    private let delegateBridge = SpeechDelegateBridge()
    private var preferredVoiceIdentifier: String = ""
    private var generation: UInt64 = 0
    private var activeTotalUTF16Length: Int = 0

    /// Novelty macOS system voices we avoid when automatically selecting the best voice.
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
    }

    /// Speaks the provided text using the highest-quality voice for the detected language (or user override).
    public func speak(
        text: String,
        language: String,
        rate: Float? = nil,
        preferredVoiceIdentifier: String? = nil
    ) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            stop()
            return
        }

        if let rate {
            self.rate = min(max(rate, 0.35), 0.72)
        }
        if let preferredVoiceIdentifier {
            self.preferredVoiceIdentifier = preferredVoiceIdentifier
        }

        generation &+= 1
        let activeGen = generation
        delegateBridge.setCurrentGeneration(activeGen)

        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }

        currentText = cleaned
        currentLanguage = language
        activeTotalUTF16Length = max(1, (cleaned as NSString).length)
        progress = 0.0
        activeCharacterRange = nil

        let voice = Self.bestVoice(
            forLanguage: language,
            preferredIdentifier: self.preferredVoiceIdentifier
        )
        activeVoiceName = voice?.name ?? "System Voice"
        activeVoiceQuality = voice.map(Self.qualityLabel(for:)) ?? "Standard"

        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.voice = voice
        utterance.rate = self.rate
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0.05
        utterance.postUtteranceDelay = 0.05

        state = .speaking
        synthesizer.speak(utterance)
    }

    public func togglePlayPause() {
        switch state {
        case .speaking:
            pause()
        case .paused:
            resume()
        case .idle:
            if !currentText.isEmpty {
                restart()
            }
        }
    }

    public func pause() {
        guard state == .speaking else { return }
        if synthesizer.pauseSpeaking(at: .word) {
            state = .paused
        }
    }

    public func resume() {
        guard state == .paused else { return }
        if synthesizer.continueSpeaking() {
            state = .speaking
        }
    }

    public func restart() {
        guard !currentText.isEmpty else { return }
        speak(
            text: currentText,
            language: currentLanguage,
            rate: rate,
            preferredVoiceIdentifier: preferredVoiceIdentifier
        )
    }

    public func stop() {
        generation &+= 1
        delegateBridge.setCurrentGeneration(generation)
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        state = .idle
        progress = 0.0
        activeCharacterRange = nil
    }

    public func updateRate(_ newRate: Float, restartIfSpeaking: Bool = true) {
        rate = min(max(newRate, 0.35), 0.72)
        if restartIfSpeaking && (state == .speaking || state == .paused) {
            restart()
        }
    }

    // MARK: - Voice Discovery & Quality Ranking

    /// Returns installed macOS speech voices sorted by quality (`.premium` > `.enhanced` > `.default`),
    /// prioritizing Portuguese & English voices cleanly.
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

    /// Picks the highest-quality installed macOS voice (`.premium` > `.enhanced` > `.default`)
    /// for the requested BCP-47 language code, honoring an explicit user override when compatible.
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
            // Use the override when it matches the spoken text's language family (or when no base lang is known)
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

            // Slight preference for well-known natural macOS voices when quality rank ties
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

    // MARK: - Delegate Event Handling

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

// MARK: - Concurrency-Safe Delegate Bridge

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
