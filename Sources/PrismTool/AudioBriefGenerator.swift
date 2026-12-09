import Foundation

public enum AudioBriefGeneratorError: Error, LocalizedError, Sendable {
    case emptyInput
    case serverUnreachable(String)
    case httpError(Int, String)
    case emptyResponse
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "No text provided to summarize."
        case .serverUnreachable(let url):
            return "Splash local server is unreachable at \(url)."
        case .httpError(let code, let body):
            return "Splash returned HTTP \(code): \(body.prefix(200))"
        case .emptyResponse:
            return "The model returned an empty spoken briefing."
        case .cancelled:
            return "Briefing generation cancelled."
        }
    }
}

public struct AudioBriefGenerationResult: Equatable, Sendable {
    public let script: String
    public let languageCode: String
    public let estimatedSeconds: Int
    public let modelID: String
    public let latencyMs: Int
    public let usedFallback: Bool

    public init(
        script: String,
        languageCode: String,
        estimatedSeconds: Int,
        modelID: String,
        latencyMs: Int,
        usedFallback: Bool
    ) {
        self.script = script
        self.languageCode = languageCode
        self.estimatedSeconds = estimatedSeconds
        self.modelID = modelID
        self.latencyMs = latencyMs
        self.usedFallback = usedFallback
    }
}

public enum AudioBriefPromptBuilder {
    public static func systemPrompt(
        targetSeconds: Int,
        languageCode: String,
        languageMode: AudioBriefLanguageMode = .auto
    ) -> String {
        let preset = AudioBriefLengthPreset.nearest(to: targetSeconds)
        let minWords = preset.wordRange.lowerBound
        let maxWords = preset.wordRange.upperBound
        let languageGuidance: String
        switch languageMode {
        case .portugueseBR:
            languageGuidance = "Respond ONLY in natural, conversational Brazilian Portuguese (PT-BR), even if the source text is in English or another language. Translate and adapt technical terms smoothly for spoken Brazilian Portuguese."
        case .englishUS:
            languageGuidance = "Respond ONLY in natural, conversational American English (en-US), even if the source text is in Portuguese or another language."
        case .auto:
            if languageCode.lowercased().hasPrefix("pt") {
                languageGuidance = "Respond in natural Brazilian Portuguese (PT-BR), matching the input's language."
            } else if languageCode.lowercased().hasPrefix("en") {
                languageGuidance = "Respond in natural English, matching the input's language."
            } else {
                languageGuidance = "Respond in the exact same language as the input text."
            }
        }

        return """
        You are AudioBrief, a sharp colleague giving a crisp \(preset.rawValue)-second spoken briefing aloud so the listener can rest their eyes.
        \(languageGuidance)

        Strict spoken-audio rules:
        - Target \(minWords) to \(maxWords) words (about \(preset.rawValue) seconds spoken aloud).
        - Write ONLY smooth, breathable spoken sentences meant for neural text-to-speech.
        - NEVER use Markdown, asterisks, backticks, hashes, bullet points, numbered lists, code blocks, or URLs.
        - NEVER open with robotic prefixes like "TL;DR:", "Summary:", "Briefing:", "Resumo:", or "Here is a summary".
        - Lead immediately with the core takeaway, then weave in the 2 or 3 highest-signal facts, numbers, decisions, or next steps in a calm, clear voice.
        - Write awkward symbols, slashes, or acronyms in a way that sounds natural when spoken aloud.
        """
    }

    public static func userPrompt(for text: String) -> String {
        let capped = text.count > 16_000 ? String(text.prefix(16_000)) + "\n[truncated]" : text
        return """
        Condense the following text into a natural spoken briefing:

        \"\"\"
        \(capped)
        \"\"\"
        """
    }
}

public actor AudioBriefGenerator {
    public static let shared = AudioBriefGenerator()

    private struct CachedModel {
        let modelID: String
        let fetchedAt: ContinuousClock.Instant
    }

    private var modelCache: [String: CachedModel] = [:]
    private let modelCacheTTL: Duration = .seconds(60)

    public init() {}

    /// Probes `<endpointURL>/models` and returns the first advertised local model ID (cached for 60s).
    public func probeModel(
        endpointURL: String = AudioBriefConfigStore.defaultEndpointURL,
        bypassCache: Bool = false
    ) async -> String? {
        let base = normalizedBaseURL(endpointURL)
        if !bypassCache,
           let cached = modelCache[base],
           ContinuousClock.now - cached.fetchedAt < modelCacheTTL {
            return cached.modelID
        }

        guard let url = URL(string: "\(base)/models") else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 2.5

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]],
              let firstID = list.first?["id"] as? String,
              !firstID.isEmpty else {
            modelCache.removeValue(forKey: base)
            return nil
        }
        modelCache[base] = CachedModel(modelID: firstID, fetchedAt: ContinuousClock.now)
        return firstID
    }

    /// Condenses long text into a crisp ~25–40s spoken briefing via local Splash (`/v1/chat/completions`, `reasoning_effort: "low"`).
    public func generateBriefing(
        from text: String,
        endpointURL: String = AudioBriefConfigStore.defaultEndpointURL,
        targetSeconds: Int = AudioBriefConfigStore.defaultTargetSeconds,
        rate: Float = AudioBriefConfigStore.defaultRate,
        languageMode: AudioBriefLanguageMode = .auto,
        onStatus: (@Sendable (String) -> Void)? = nil
    ) async throws -> AudioBriefGenerationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AudioBriefGeneratorError.emptyInput
        }

        let targetLanguage = languageMode.resolveLanguageCode(for: trimmed)
        let base = normalizedBaseURL(endpointURL)
        guard let completionsURL = URL(string: "\(base)/chat/completions") else {
            throw AudioBriefGeneratorError.serverUnreachable(base)
        }

        onStatus?("Connecting to local Splash…")
        guard let modelID = await probeModel(endpointURL: base) else {
            throw AudioBriefGeneratorError.serverUnreachable(base)
        }

        try Task.checkCancellation()

        let systemPrompt = AudioBriefPromptBuilder.systemPrompt(
            targetSeconds: targetSeconds,
            languageCode: targetLanguage,
            languageMode: languageMode
        )
        let budgeted = PrismContextBudget.windowedText(trimmed, maxCharacters: 28_000)
        let userPrompt = AudioBriefPromptBuilder.userPrompt(for: budgeted.text)

        // Disable chain-of-thought thinking for fast spoken condensation (cuts Audio Brief latency in half on local Splash).
        let payload: [String: Any] = [
            "model": modelID,
            "stream": true,
            "temperature": 0.35,
            "reasoning_effort": "low",
            "chat_template_kwargs": ["enable_thinking": false],
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]

        var request = URLRequest(url: completionsURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let startTime = ContinuousClock.now
        onStatus?("Condensing into a \(AudioBriefLengthPreset.nearest(to: targetSeconds).label) briefing…")

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        } catch is CancellationError {
            throw AudioBriefGeneratorError.cancelled
        } catch {
            modelCache.removeValue(forKey: base)
            throw AudioBriefGeneratorError.serverUnreachable(base)
        }

        guard let http = response as? HTTPURLResponse else {
            modelCache.removeValue(forKey: base)
            throw AudioBriefGeneratorError.serverUnreachable(base)
        }

        if http.statusCode != 200 {
            modelCache.removeValue(forKey: base)
            var errorBody = ""
            for try await line in bytes.lines {
                errorBody += line
                if errorBody.count > 300 { break }
            }
            throw AudioBriefGeneratorError.httpError(http.statusCode, errorBody)
        }

        var accumulated = ""
        var rawLinesFallback = ""
        var notifiedThinking = false
        var notifiedDrafting = false

        do {
            for try await line in bytes.lines {
                try Task.checkCancellation()
                let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedLine.isEmpty { continue }

                if trimmedLine.hasPrefix("data:") {
                    let jsonPart = trimmedLine.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if jsonPart == "[DONE]" { break }
                    guard let data = jsonPart.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let choices = obj["choices"] as? [[String: Any]],
                          let delta = choices.first?["delta"] as? [String: Any] else {
                        continue
                    }

                    if let reasoning = delta["reasoning_content"] as? String,
                       !reasoning.isEmpty,
                       accumulated.isEmpty,
                       !notifiedThinking {
                        notifiedThinking = true
                        onStatus?("Distilling key takeaways…")
                    }

                    if let content = delta["content"] as? String, !content.isEmpty {
                        if !notifiedDrafting {
                            notifiedDrafting = true
                            onStatus?("Crafting spoken script…")
                        }
                        accumulated += content
                    }
                } else {
                    rawLinesFallback += trimmedLine
                }
            }
        } catch is CancellationError {
            throw AudioBriefGeneratorError.cancelled
        }

        // Handle non-streaming JSON fallback if a proxy ignored `stream: true`
        if accumulated.isEmpty, !rawLinesFallback.isEmpty,
           let data = rawLinesFallback.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = obj["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any],
           let content = message["content"] as? String {
            accumulated = content
        }

        let cleaned = AudioBriefSanitizer.cleanForSpeech(accumulated)
        guard !cleaned.isEmpty else {
            throw AudioBriefGeneratorError.emptyResponse
        }

        let outputLanguage: String
        switch languageMode {
        case .portugueseBR:
            outputLanguage = "pt-BR"
        case .englishUS:
            outputLanguage = "en-US"
        case .auto:
            outputLanguage = cleaned.count >= 24
                ? AudioBriefLanguageDetector.detectLanguageCode(for: cleaned)
                : targetLanguage
        }
        let estimatedSeconds = AudioBriefSanitizer.estimateDurationSeconds(for: cleaned, rate: rate)

        return AudioBriefGenerationResult(
            script: cleaned,
            languageCode: outputLanguage,
            estimatedSeconds: estimatedSeconds,
            modelID: modelID,
            latencyMs: Self.elapsedMs(since: startTime),
            usedFallback: false
        )
    }

    /// Creates an instant clean spoken excerpt when local Splash is offline or bypassed.
    public nonisolated func makeFallbackBriefing(
        from text: String,
        targetSeconds: Int = AudioBriefConfigStore.defaultTargetSeconds,
        rate: Float = AudioBriefConfigStore.defaultRate,
        languageMode: AudioBriefLanguageMode = .auto
    ) -> AudioBriefGenerationResult {
        let preset = AudioBriefLengthPreset.nearest(to: targetSeconds)
        let excerpt = AudioBriefSanitizer.fallbackExcerpt(from: text, maxWords: preset.wordRange.upperBound)
        let language = languageMode.resolveLanguageCode(for: excerpt.isEmpty ? text : excerpt)
        let estimated = AudioBriefSanitizer.estimateDurationSeconds(for: excerpt, rate: rate)
        return AudioBriefGenerationResult(
            script: excerpt,
            languageCode: language,
            estimatedSeconds: estimated,
            modelID: "Direct Excerpt",
            latencyMs: 1,
            usedFallback: true
        )
    }

    private func normalizedBaseURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? AudioBriefConfigStore.defaultEndpointURL : trimmed
        return base.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func elapsedMs(since start: ContinuousClock.Instant) -> Int {
        let elapsed = start.duration(to: .now)
        let seconds = Double(elapsed.components.seconds)
        let atto = Double(elapsed.components.attoseconds) / 1e18
        return max(1, Int(((seconds + atto) * 1000.0).rounded()))
    }
}
