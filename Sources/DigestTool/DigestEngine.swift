import Foundation

public enum DigestEngineError: Error, LocalizedError, Sendable {
    case serverUnreachable(String)
    case httpError(Int, String)
    case emptyResponse
    case invalidAnalysisPayload(String)
    case noActiveItems

    public var errorDescription: String? {
        switch self {
        case .serverUnreachable(let url):
            return "Could not reach local Splash server at \(url)."
        case .httpError(let code, let body):
            return "Splash HTTP \(code): \(body.prefix(220))"
        case .emptyResponse:
            return "Local model returned an empty response."
        case .invalidAnalysisPayload(let detail):
            return "Could not parse Digest analysis JSON: \(detail)"
        case .noActiveItems:
            return "Add at least one active item to your Digest queue first."
        }
    }
}

public actor DigestEngine {
    public static let shared = DigestEngine()

    public init() {}

    // MARK: - Splash Endpoint Probing

    public func probeSplashModel(endpointURL: String = DigestPreferences.defaultEndpointURL) async -> String? {
        let base = Self.normalizedBaseURL(endpointURL)
        guard let url = URL(string: "\(base)/models") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 3

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]],
              let firstID = list.first?["id"] as? String,
              !firstID.isEmpty else {
            return nil
        }
        return firstID
    }

    // MARK: - Single Item Analysis

    public func analyzeItem(
        _ rawText: String,
        endpointURL: String? = nil
    ) async throws -> DigestAnalysis {
        let resolvedEndpoint = endpointURL ?? DigestPreferences.endpointURL()
        let systemPrompt = """
        You are Digest, a calm, razor-sharp executive assistant running locally inside MiniBox.
        Given a wall of text (AI output, thread, document, or note — in English or Portuguese; write your response in the SAME language as the input), extract a structured executive summary.

        Respond with ONLY a single valid JSON object matching this exact schema (no markdown fences, no commentary):
        {
          "title": "Concise 4-9 word headline",
          "priority": "actToday" | "decide" | "fyi",
          "tldr": "One calm, high-signal sentence summarizing the core takeaway (max 28 words).",
          "keyPoints": ["Up to 4 crisp bullet points capturing facts, numbers, risks, or tradeoffs"],
          "actionRequired": "Specific next action if needed, or null if purely informational"
        }

        Priority rubric:
        - "actToday": urgent deadline, blocker, bug/outage, or concrete task needing action soon.
        - "decide": proposal, options, tradeoff, or question awaiting a decision.
        - "fyi": context, reading material, status update, or background knowledge.
        """

        let userPrompt = """
        Analyze and classify the following text into the JSON schema:

        \"\"\"
        \(rawText)
        \"\"\"
        """

        let content = try await completeChat(
            endpointURL: resolvedEndpoint,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            temperature: 0.2,
            timeoutSeconds: 60
        )

        return try Self.parseAnalysisJSON(content)
    }

    // MARK: - Batch Executive Briefing Synthesis

    public func synthesizeBriefing(
        items: [DigestItem],
        endpointURL: String? = nil
    ) async throws -> String {
        let active = items.filter { !$0.isArchived }
        guard !active.isEmpty else {
            throw DigestEngineError.noActiveItems
        }

        let resolvedEndpoint = endpointURL ?? DigestPreferences.endpointURL()
        let systemPrompt = """
        You are Digest, an executive chief-of-staff running locally inside MiniBox.
        Synthesize the user's queued items into ONE calm, scannable, 1-page executive briefing in clean Markdown.
        Match the primary language of the queued items (English or Portuguese).

        Required structure (use these exact section headers):
        ## Act Today
        ## Decisions Needed
        ## FYI / Skim

        Rules:
        - Keep each bullet tight, concrete, and de-duplicated across items.
        - Highlight deadlines, owners, numbers, and clear recommended actions in bold.
        - If a section has no relevant items, write a single short line: "Nothing pending here."
        - No filler, no meta-commentary, no preamble. Calm, crisp signal only.
        """

        let dossier = Self.buildBriefingDossier(from: active)
        let userPrompt = """
        Synthesize these \(active.count) queued item(s) into a single calm executive briefing:

        \(dossier)
        """

        let content = try await completeChat(
            endpointURL: resolvedEndpoint,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            temperature: 0.25,
            timeoutSeconds: 120
        )

        let cleaned = Self.stripThinkBlocks(content)
        guard !cleaned.isEmpty else {
            throw DigestEngineError.emptyResponse
        }
        return cleaned
    }

    // MARK: - HTTP Chat Completion

    private func completeChat(
        endpointURL: String,
        systemPrompt: String,
        userPrompt: String,
        temperature: Double,
        timeoutSeconds: TimeInterval
    ) async throws -> String {
        let base = Self.normalizedBaseURL(endpointURL)
        guard let url = URL(string: "\(base)/chat/completions") else {
            throw DigestEngineError.serverUnreachable(base)
        }

        guard let model = await probeSplashModel(endpointURL: base) else {
            throw DigestEngineError.serverUnreachable(base)
        }

        let payload: [String: Any] = [
            "model": model,
            "stream": false,
            "temperature": temperature,
            "reasoning_effort": "low",
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeoutSeconds
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw DigestEngineError.serverUnreachable(base)
        }

        guard let http = response as? HTTPURLResponse else {
            throw DigestEngineError.serverUnreachable(base)
        }

        guard http.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw DigestEngineError.httpError(http.statusCode, body)
        }

        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw DigestEngineError.emptyResponse
        }

        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DigestEngineError.emptyResponse
        }
        return trimmed
    }

    // MARK: - Resilient Parsing Helpers

    public static func stripThinkBlocks(_ text: String) -> String {
        var result = text
        if let closedRegex = try? NSRegularExpression(
            pattern: "<think>[\\s\\S]*?</think>",
            options: [.caseInsensitive]
        ) {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = closedRegex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
        }
        if let unclosedRange = result.range(of: "<think>", options: .caseInsensitive) {
            result = String(result[..<unclosedRange.lowerBound])
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func extractJSONObjectString(from raw: String) -> String? {
        let stripped = stripThinkBlocks(raw)
        guard !stripped.isEmpty else { return nil }

        // Prefer content inside a fenced ```json or ``` block when present.
        if let fenceRegex = try? NSRegularExpression(
            pattern: "```(?:json)?\\s*\\n([\\s\\S]*?)```",
            options: [.caseInsensitive]
        ) {
            let range = NSRange(stripped.startIndex..<stripped.endIndex, in: stripped)
            if let match = fenceRegex.firstMatch(in: stripped, options: [], range: range),
               let innerRange = Range(match.range(at: 1), in: stripped) {
                let inner = String(stripped[innerRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if let balanced = findOutermostJSONObject(in: inner) {
                    return balanced
                }
            }
        }

        return findOutermostJSONObject(in: stripped)
    }

    public static func parseAnalysisJSON(_ raw: String) throws -> DigestAnalysis {
        guard let jsonString = extractJSONObjectString(from: raw),
              let data = jsonString.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DigestEngineError.invalidAnalysisPayload("No valid JSON object found in model output.")
        }

        let titleRaw = (object["title"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tldrRaw = ((object["tldr"] as? String)
            ?? (object["tl_dr"] as? String)
            ?? (object["summary"] as? String))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard !titleRaw.isEmpty || !tldrRaw.isEmpty else {
            throw DigestEngineError.invalidAnalysisPayload("Missing both 'title' and 'tldr' fields.")
        }

        let priorityRaw = (object["priority"] as? String) ?? "fyi"
        let priority = DigestPriority.normalized(from: priorityRaw)

        let rawPoints = (object["keyPoints"] as? [Any])
            ?? (object["key_points"] as? [Any])
            ?? (object["bullets"] as? [Any])
            ?? []
        let keyPoints = rawPoints
            .compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let actionCandidate = ((object["actionRequired"] as? String)
            ?? (object["action_required"] as? String)
            ?? (object["action"] as? String))?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let actionRequired: String?
        if let candidate = actionCandidate,
           !candidate.isEmpty,
           !["null", "none", "n/a", "nil", "-"].contains(candidate.lowercased()) {
            actionRequired = candidate
        } else {
            actionRequired = nil
        }

        let finalTitle = titleRaw.isEmpty ? DigestItem.provisionalTitle(from: tldrRaw) : titleRaw
        let finalTLDR = tldrRaw.isEmpty ? finalTitle : tldrRaw

        return DigestAnalysis(
            title: finalTitle,
            priority: priority,
            tldr: finalTLDR,
            keyPoints: keyPoints,
            actionRequired: actionRequired
        )
    }

    // MARK: - Private Utilities

    private static func normalizedBaseURL(_ endpointURL: String) -> String {
        let trimmed = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trimmed.isEmpty ? DigestPreferences.defaultEndpointURL : trimmed
        return candidate.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func findOutermostJSONObject(in text: String) -> String? {
        var startIndex: String.Index?
        var depth = 0
        var inString = false
        var isEscaped = false

        for idx in text.indices {
            let ch = text[idx]
            if isEscaped {
                isEscaped = false
                continue
            }
            if inString {
                if ch == "\\" {
                    isEscaped = true
                } else if ch == "\"" {
                    inString = false
                }
                continue
            }

            if ch == "\"" {
                inString = true
            } else if ch == "{" {
                if depth == 0 {
                    startIndex = idx
                }
                depth += 1
            } else if ch == "}" {
                guard depth > 0 else { continue }
                depth -= 1
                if depth == 0, let start = startIndex {
                    return String(text[start...idx])
                }
            }
        }
        return nil
    }

    private static func buildBriefingDossier(from items: [DigestItem]) -> String {
        let ordered = items.sorted { lhs, rhs in
            if lhs.priority.sortOrder != rhs.priority.sortOrder {
                return lhs.priority.sortOrder < rhs.priority.sortOrder
            }
            return lhs.createdAt > rhs.createdAt
        }

        return ordered.enumerated().map { index, item in
            var section = """
            ### Item \(index + 1): \(item.displayTitle)
            - Source: \(item.sourceName)
            - Suggested Priority: \(item.priority.displayName)
            """
            if !item.tldr.isEmpty {
                section += "\n- TL;DR: \(item.tldr)"
            }
            if !item.keyPoints.isEmpty {
                let bullets = item.keyPoints.map { "  - \($0)" }.joined(separator: "\n")
                section += "\n- Key Points:\n\(bullets)"
            }
            if let action = item.actionRequired, !action.isEmpty {
                section += "\n- Action Required: \(action)"
            }
            // Include raw text so Splash's large context window retains full fidelity even for unsummarized items.
            let rawExcerpt = item.rawText.count > 6000
                ? String(item.rawText.prefix(6000)) + "…"
                : item.rawText
            section += "\n- Original Content:\n\"\"\"\n\(rawExcerpt)\n\"\"\""
            return section
        }.joined(separator: "\n\n")
    }
}
