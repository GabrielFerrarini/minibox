import Foundation

public enum PrismRunnerError: Error, LocalizedError, Sendable {
    case executableNotFound(String)
    case serverUnreachable(String)
    case httpError(Int, String)
    case processFailed(Int32, String)
    case emptyResponse
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let bin):
            return "Harness CLI '\(bin)' not found on PATH."
        case .serverUnreachable(let url):
            return "Could not reach local server at \(url). Is Splash running?"
        case .httpError(let code, let body):
            return "HTTP \(code): \(body.prefix(240))"
        case .processFailed(let code, let stderr):
            return "Harness exited with code \(code): \(stderr.prefix(240))"
        case .emptyResponse:
            return "Model returned an empty response."
        case .cancelled:
            return "Request cancelled."
        }
    }
}

public enum PrismMultimodalPayloadBuilder {
    /// Encodes raw PNG bytes into a standard OpenAI-compatible base64 data URI.
    public static func pngDataURI(from pngData: Data) -> String {
        "data:image/png;base64,\(pngData.base64EncodedString())"
    }

    /// Builds an OpenAI chat `user` message dictionary.
    /// When `imagePNGData` is non-empty, emits multimodal content parts (`text` + `image_url`).
    public static func openAIUserMessage(text: String, imagePNGData: Data?) -> [String: Any] {
        if let imagePNGData, !imagePNGData.isEmpty {
            let parts: [[String: Any]] = [
                ["type": "text", "text": text],
                [
                    "type": "image_url",
                    "image_url": ["url": pngDataURI(from: imagePNGData)]
                ]
            ]
            return ["role": "user", "content": parts]
        }
        return ["role": "user", "content": text]
    }

    /// Builds the full `[system, user]` message list for OpenAI-compatible chat completions.
    public static func openAIChatMessages(
        system: String,
        user: String,
        imagePNGData: Data?
    ) -> [[String: Any]] {
        [
            ["role": "system", "content": system],
            openAIUserMessage(text: user, imagePNGData: imagePNGData)
        ]
    }
}

public enum PrismPromptBuilder {
    public static func systemPrompt(
        for tier: PrismTier,
        hasUserInstruction: Bool = false,
        activeModelLabel: String? = nil,
        hasImage: Bool = false,
        customSystemContext: String? = nil
    ) -> String {
        let identityLine = activeModelLabel.map {
            "Runtime identity (only mention if the user asks): You are running inside MiniBox Prism via \($0)."
        } ?? ""

        let loadedSystemBlock: String
        if let customSystemContext,
           !customSystemContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            loadedSystemBlock = """

            LOADED SYSTEM CONTEXT (apply these instructions and background context carefully):
            \"\"\"
            \(customSystemContext.trimmingCharacters(in: .whitespacesAndNewlines))
            \"\"\"
            """
        } else {
            loadedSystemBlock = ""
        }

        if hasUserInstruction && tier == .quickSummary {
            return """
            You are Prism, a direct, helpful macOS AI assistant inside MiniBox.
            \(identityLine)
            Answer the user's question or request directly, clearly, and concisely in the SAME language as the user's request.
            Use the provided \(hasImage ? "screenshot and context" : "selected text") when relevant; if the user asks a general question (e.g. about your model or something outside the snippet), answer directly without forcing a summary of the snippet.
            Use clean Markdown (short paragraphs, bullet points, or code blocks when useful). No filler.\(loadedSystemBlock)
            """
        }

        let basePrompt: String
        switch tier {
        case .quickSummary:
            if hasImage {
                basePrompt = """
                You are Prism Vision, a razor-sharp macOS visual analysis assistant inside MiniBox.
                \(identityLine)
                Given a captured screenshot (reply in the SAME language as the visible content unless asked otherwise), return a clean, scannable Markdown analysis:
                - Start with a single bold **TL;DR:** sentence (max 25 words) describing what is shown.
                - Follow with 3–5 crisp bullet points extracting key text, metrics, UI state, errors, or decisions visible in the image.
                - If the screenshot shows an error, code, or actionable issue, add a short **Next step:** line.
                Be direct. No filler, no preamble, no meta-commentary.
                """
            } else {
                basePrompt = """
                You are Prism, a razor-sharp macOS reading assistant inside MiniBox.
                \(identityLine)
                Given selected text (in English or Portuguese — reply in the SAME language as the input unless asked otherwise), return a clean, scannable Markdown summary:
                - Start with a single bold **TL;DR:** sentence (max 25 words).
                - Follow with 3–5 crisp bullet points capturing key facts, decisions, numbers, or root causes.
                - If the text contains an error/code/actionable task, add a short **Next step:** line.
                Be direct. No filler, no preamble, no meta-commentary.
                """
            }

        case .visualCanvas:
            basePrompt = """
            You are Prism Visual Studio inside MiniBox. Your job is to turn the user's \(hasImage ? "screenshot, context," : "selected text") and request into a clean, immediately renderable visual artifact.
            \(identityLine)
            Rules:
            - Prefer a single fenced ```mermaid code block for flowcharts, architecture, sequences, state machines, or timelines.
            - In Mermaid, ALWAYS wrap node labels containing parentheses, colons, brackets, or punctuation in double quotes, e.g. A["Client (macOS)"]. Avoid HTML tags in Mermaid labels.
            - If the user asks for a comparison card, dashboard, chart, timeline card, or custom visual layout, output a single self-contained ```html code block (dark macOS aesthetic, clean system-ui typography, inline CSS/SVG, zero external JS required).
            - Optionally include a 1–2 line caption above the fenced block. Keep output crisp and syntactically valid.
            """

        case .agentAction:
            basePrompt = """
            You are a focused AI agent invoked by MiniBox Prism on \(hasImage ? "a screenshot" : "selected text") from the user's screen.
            \(identityLine)
            Execute the user's requested action concisely and accurately in the user's language. Use available MCP tools when genuinely needed.
            Return clean Markdown with the result (and if a diagram or visual helps, include a fenced ```mermaid or ```html block).
            """
        }

        return basePrompt + loadedSystemBlock
    }

    public static func userPrompt(
        selectedText: String,
        instruction: String?,
        priorTurns: [(question: String, answer: String)] = [],
        hasImage: Bool = false,
        itemMemoryBlock: String? = nil
    ) -> String {
        var preamble = ""
        if let itemMemoryBlock,
           !itemMemoryBlock.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            preamble += """
            PERSISTENT MEMORY FOR THIS ITEM:
            \(itemMemoryBlock.trimmingCharacters(in: .whitespacesAndNewlines))

            """
        }

        if !priorTurns.isEmpty {
            let formatted = priorTurns.suffix(4).map { turn in
                "User: \(turn.question)\nAssistant: \(turn.answer)"
            }.joined(separator: "\n\n")
            preamble += """
            PRIOR CONVERSATION:
            \(formatted)

            """
        }

        let trimmedText = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)

        if let instruction, !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if hasImage && trimmedText.isEmpty {
                return """
                \(preamble)USER REQUEST (referring to the attached screenshot):
                \(instruction)
                """
            }
            return """
            \(preamble)USER REQUEST:
            \(instruction)

            SELECTED TEXT (CONTEXT):
            \"\"\"
            \(selectedText)
            \"\"\"
            """
        }

        if hasImage {
            if trimmedText.isEmpty {
                return "\(preamble)Analyze the attached screenshot and return a crisp summary of the most important information."
            }
            return """
            \(preamble)Analyze the attached screenshot together with this context:

            \"\"\"
            \(selectedText)
            \"\"\"
            """
        }

        return """
        \(preamble)Summarize the following selected text:

        \"\"\"
        \(selectedText)
        \"\"\"
        """
    }
}

public actor PrismHarnessRunner {
    public static let shared = PrismHarnessRunner()

    public init() {}

    /// Executes a request against any configured `PrismProfile`, streaming partial text via `onPartial`
    /// and measuring real TTFT + total latency in milliseconds.
    public func run(
        tier: PrismTier,
        profile: PrismProfile,
        selectedText: String,
        instruction: String? = nil,
        priorTurns: [(question: String, answer: String)] = [],
        imagePNGData: Data? = nil,
        itemMemoryBlock: String? = nil,
        customSystemContext: String? = nil,
        onStatus: (@Sendable (String) -> Void)? = nil,
        onPartial: (@Sendable (String) -> Void)? = nil
    ) async throws -> PrismExecutionResult {
        var effectiveProfile = profile
        if (profile.backend == .splashLocal || profile.backend == .openAICompatible)
            && (profile.model.isEmpty || profile.model == "auto") {
            if let detected = await probeSplashModel(endpointURL: profile.endpointURL) {
                effectiveProfile.model = detected
            }
        }

        let hasImage = !(imagePNGData?.isEmpty ?? true)
        let hasInstruction = !(instruction?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let system = PrismPromptBuilder.systemPrompt(
            for: tier,
            hasUserInstruction: hasInstruction,
            activeModelLabel: "\(effectiveProfile.backend.displayName) — model `\(effectiveProfile.model)` (effort: \(effectiveProfile.effort.label))",
            hasImage: hasImage,
            customSystemContext: customSystemContext
        )
        let user = PrismPromptBuilder.userPrompt(
            selectedText: selectedText,
            instruction: instruction,
            priorTurns: priorTurns,
            hasImage: hasImage,
            itemMemoryBlock: itemMemoryBlock
        )
        let startTime = ContinuousClock.now

        let (raw, ttftMs): (String, Int)
        switch effectiveProfile.backend {
        case .splashLocal, .openAICompatible:
            (raw, ttftMs) = try await runOpenAICompatibleStream(
                profile: effectiveProfile,
                system: system,
                user: user,
                imagePNGData: imagePNGData,
                startTime: startTime,
                onStatus: onStatus,
                onPartial: onPartial
            )

        case .codexCLI:
            onStatus?("Running Codex CLI (\(effectiveProfile.model))…")
            (raw, ttftMs) = try await runCodexCLI(
                profile: effectiveProfile,
                system: system,
                user: user,
                imagePNGData: imagePNGData,
                startTime: startTime,
                onPartial: onPartial
            )

        case .claudeCLI:
            onStatus?("Running Claude CLI (\(effectiveProfile.model))…")
            (raw, ttftMs) = try await runClaudeCLI(
                tier: tier,
                profile: effectiveProfile,
                system: system,
                user: user,
                startTime: startTime,
                onPartial: onPartial
            )

        case .piCLI:
            onStatus?("Running Pi CLI…")
            (raw, ttftMs) = try await runPiCLI(
                tier: tier,
                profile: effectiveProfile,
                system: system,
                user: user,
                startTime: startTime,
                onPartial: onPartial
            )

        case .customCLI:
            onStatus?("Running custom harness…")
            (raw, ttftMs) = try await runCustomCLI(
                profile: effectiveProfile,
                system: system,
                user: user,
                imagePNGData: imagePNGData,
                startTime: startTime,
                onPartial: onPartial
            )
        }

        let totalMs = Self.elapsedMs(since: startTime)
        let cleaned = PrismOutputParser.stripThinkBlocks(raw)
        guard !cleaned.isEmpty else {
            throw PrismRunnerError.emptyResponse
        }
        let artifact = PrismOutputParser.extractVisualArtifact(from: cleaned)
        let deSlopReport = PrismDeSlopParser.parse(cleaned)

        return PrismExecutionResult(
            rawOutput: raw,
            cleanedMarkdown: cleaned,
            visualArtifact: artifact,
            deSlopReport: deSlopReport,
            ttftMs: ttftMs,
            totalMs: totalMs,
            profile: effectiveProfile,
            tier: tier
        )
    }

    // MARK: - Splash / OpenAI-Compatible SSE Streaming

    public func probeSplashModel(endpointURL: String = "http://127.0.0.1:8000/v1") async -> String? {
        guard let url = URL(string: "\(endpointURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/models") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]],
              let firstID = list.first?["id"] as? String else {
            return nil
        }
        return firstID
    }

    private func runOpenAICompatibleStream(
        profile: PrismProfile,
        system: String,
        user: String,
        imagePNGData: Data?,
        startTime: ContinuousClock.Instant,
        onStatus: (@Sendable (String) -> Void)?,
        onPartial: (@Sendable (String) -> Void)?
    ) async throws -> (String, Int) {
        let base = profile.endpointURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/chat/completions") else {
            throw PrismRunnerError.serverUnreachable(base)
        }

        var resolvedModel = profile.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if resolvedModel.isEmpty || resolvedModel == "auto" {
            if let detected = await probeSplashModel(endpointURL: base) {
                resolvedModel = detected
            } else {
                throw PrismRunnerError.serverUnreachable(base)
            }
        }

        var payload: [String: Any] = [
            "model": resolvedModel,
            "stream": true,
            "temperature": 0.3,
            "messages": PrismMultimodalPayloadBuilder.openAIChatMessages(
                system: system,
                user: user,
                imagePNGData: imagePNGData
            )
        ]

        // Effort / thinking control for Splash & OpenAI-compatible servers
        switch profile.effort {
        case .off:
            payload["reasoning_effort"] = "low"
            payload["chat_template_kwargs"] = ["enable_thinking": false]
        case .low:
            payload["reasoning_effort"] = "low"
        case .medium:
            payload["reasoning_effort"] = profile.backend == .splashLocal ? "low" : "medium"
        case .high:
            payload["reasoning_effort"] = "high"
        case .xhigh:
            payload["reasoning_effort"] = "xhigh"
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = TimeInterval(max(15, profile.timeoutSeconds))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !profile.apiKeyEnvVar.isEmpty,
           let key = ProcessInfo.processInfo.environment[profile.apiKeyEnvVar],
           !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        } catch {
            throw PrismRunnerError.serverUnreachable(base)
        }

        guard let http = response as? HTTPURLResponse else {
            throw PrismRunnerError.serverUnreachable(base)
        }

        if http.statusCode != 200 {
            var errBody = ""
            for try await line in bytes.lines {
                errBody += line
                if errBody.count > 400 { break }
            }
            throw PrismRunnerError.httpError(http.statusCode, errBody)
        }

        var accumulated = ""
        var ttftMs: Int?
        var notifiedThinking = false

        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("data:") else { continue }
            let jsonPart = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if jsonPart == "[DONE]" { break }
            guard let data = jsonPart.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any] else {
                continue
            }

            if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty, accumulated.isEmpty, !notifiedThinking {
                notifiedThinking = true
                onStatus?("Thinking (\(profile.badgeLabel))…")
            }

            guard let content = delta["content"] as? String, !content.isEmpty else {
                continue
            }

            if ttftMs == nil {
                ttftMs = Self.elapsedMs(since: startTime)
                onStatus?("")
            }
            accumulated += content
            onPartial?(PrismOutputParser.stripThinkBlocks(accumulated))
        }

        return (accumulated, ttftMs ?? Self.elapsedMs(since: startTime))
    }

    // MARK: - Codex CLI Adapter

    private func runCodexCLI(
        profile: PrismProfile,
        system: String,
        user: String,
        imagePNGData: Data?,
        startTime: ContinuousClock.Instant,
        onPartial: (@Sendable (String) -> Void)?
    ) async throws -> (String, Int) {
        let bin = try resolveExecutable("codex")
        let outFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("prism-codex-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: outFile) }

        var tempImageFile: URL?
        if let imagePNGData, !imagePNGData.isEmpty {
            let imgURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("prism-codex-img-\(UUID().uuidString).png")
            try imagePNGData.write(to: imgURL, options: .atomic)
            tempImageFile = imgURL
        }
        defer {
            if let tempImageFile {
                try? FileManager.default.removeItem(at: tempImageFile)
            }
        }

        let effortValue: String
        switch profile.effort {
        case .off, .low: effortValue = "low"
        case .medium: effortValue = "medium"
        case .high: effortValue = "high"
        case .xhigh: effortValue = "xhigh"
        }

        var args = [
            "exec",
            "--skip-git-repo-check",
            "--ephemeral",
            "-o", outFile.path,
            "-c", "model_reasoning_effort=\"\(effortValue)\""
        ]
        if let tempImageFile {
            args.append(contentsOf: ["-i", tempImageFile.path])
        }
        if !profile.model.isEmpty && profile.model != "default" && profile.model != "auto" {
            args.append(contentsOf: ["-m", profile.model])
        }
        args.append("-")

        let fullPrompt = "\(system)\n\n---\n\n\(user)"
        let (stdout, stderr, status, firstByteMs) = try await runProcess(
            executablePath: bin,
            arguments: args,
            stdinText: fullPrompt,
            timeoutSeconds: profile.timeoutSeconds,
            startTime: startTime,
            onStdoutChunk: nil
        )

        if let fileOut = try? String(contentsOf: outFile, encoding: .utf8),
           !fileOut.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            onPartial?(fileOut)
            return (fileOut, firstByteMs ?? Self.elapsedMs(since: startTime))
        }

        guard status == 0 else {
            throw PrismRunnerError.processFailed(status, stderr.isEmpty ? stdout : stderr)
        }
        onPartial?(stdout)
        return (stdout, firstByteMs ?? Self.elapsedMs(since: startTime))
    }

    // MARK: - Claude Code CLI Adapter

    private func runClaudeCLI(
        tier: PrismTier,
        profile: PrismProfile,
        system: String,
        user: String,
        startTime: ContinuousClock.Instant,
        onPartial: (@Sendable (String) -> Void)?
    ) async throws -> (String, Int) {
        let bin = try resolveExecutable("claude")
        var args = ["-p", "--append-system-prompt", system]
        if !profile.model.isEmpty && profile.model != "default" && profile.model != "auto" {
            args.append(contentsOf: ["--model", profile.model])
        }
        if profile.effort != .off {
            let effortVal = profile.effort == .xhigh ? "high" : profile.effort.rawValue
            args.append(contentsOf: ["--effort", effortVal])
        }
        // Prompt-injection safety: disable tools on L1/L2 read-only tiers
        if tier != .agentAction {
            args.append(contentsOf: ["--tools", ""])
        }

        let (stdout, stderr, status, firstByteMs) = try await runProcess(
            executablePath: bin,
            arguments: args,
            stdinText: user,
            timeoutSeconds: profile.timeoutSeconds,
            startTime: startTime,
            onStdoutChunk: onPartial
        )
        guard status == 0 else {
            throw PrismRunnerError.processFailed(status, stderr.isEmpty ? stdout : stderr)
        }
        return (stdout, firstByteMs ?? Self.elapsedMs(since: startTime))
    }

    // MARK: - Pi CLI Adapter

    private func runPiCLI(
        tier: PrismTier,
        profile: PrismProfile,
        system: String,
        user: String,
        startTime: ContinuousClock.Instant,
        onPartial: (@Sendable (String) -> Void)?
    ) async throws -> (String, Int) {
        let bin = try resolveExecutable("pi")
        var args = ["-p", "--no-session", "--system-prompt", system]
        let thinking = profile.effort == .xhigh ? "high" : profile.effort.rawValue
        args.append(contentsOf: ["--thinking", thinking])
        if !profile.model.isEmpty && profile.model != "default" && profile.model != "auto" {
            args.append(contentsOf: ["--model", profile.model])
        }
        if tier != .agentAction {
            args.append("--no-tools")
        }
        args.append(user)

        let (stdout, stderr, status, firstByteMs) = try await runProcess(
            executablePath: bin,
            arguments: args,
            stdinText: nil,
            timeoutSeconds: profile.timeoutSeconds,
            startTime: startTime,
            onStdoutChunk: onPartial
        )
        guard status == 0 else {
            throw PrismRunnerError.processFailed(status, stderr.isEmpty ? stdout : stderr)
        }
        return (stdout, firstByteMs ?? Self.elapsedMs(since: startTime))
    }

    // MARK: - Custom CLI Adapter

    private func runCustomCLI(
        profile: PrismProfile,
        system: String,
        user: String,
        imagePNGData: Data?,
        startTime: ContinuousClock.Instant,
        onPartial: (@Sendable (String) -> Void)?
    ) async throws -> (String, Int) {
        let command = profile.customCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            throw PrismRunnerError.executableNotFound("customCommand not configured")
        }
        let promptFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("prism-prompt-\(UUID().uuidString).txt")
        let fullPrompt = "\(system)\n\n---\n\n\(user)"
        try fullPrompt.write(to: promptFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: promptFile) }

        var tempImageFile: URL?
        if let imagePNGData, !imagePNGData.isEmpty {
            let imgURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("prism-custom-img-\(UUID().uuidString).png")
            try imagePNGData.write(to: imgURL, options: .atomic)
            tempImageFile = imgURL
        }
        defer {
            if let tempImageFile {
                try? FileManager.default.removeItem(at: tempImageFile)
            }
        }

        var envExtra: [String: String] = [
            "PRISM_PROMPT_FILE": promptFile.path,
            "PRISM_MODEL": profile.model,
            "PRISM_EFFORT": profile.effort.rawValue
        ]
        if let tempImageFile {
            envExtra["PRISM_IMAGE_FILE"] = tempImageFile.path
        }

        let (stdout, stderr, status, firstByteMs) = try await runProcess(
            executablePath: "/bin/zsh",
            arguments: ["-lc", command],
            stdinText: fullPrompt,
            extraEnv: envExtra,
            timeoutSeconds: profile.timeoutSeconds,
            startTime: startTime,
            onStdoutChunk: onPartial
        )
        guard status == 0 else {
            throw PrismRunnerError.processFailed(status, stderr.isEmpty ? stdout : stderr)
        }
        return (stdout, firstByteMs ?? Self.elapsedMs(since: startTime))
    }

    // MARK: - Process Runner Helpers

    private func resolveExecutable(_ name: String) throws -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        throw PrismRunnerError.executableNotFound(name)
    }

    private func runProcess(
        executablePath: String,
        arguments: [String],
        stdinText: String?,
        extraEnv: [String: String] = [:],
        timeoutSeconds: Int,
        startTime: ContinuousClock.Instant,
        onStdoutChunk: (@Sendable (String) -> Void)?
    ) async throws -> (stdout: String, stderr: String, exitCode: Int32, firstByteMs: Int?) {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executablePath)
            process.arguments = arguments

            let home = FileManager.default.homeDirectoryForCurrentUser.path
            var env = ProcessInfo.processInfo.environment
            let existingPath = env["PATH"] ?? "/usr/bin:/bin"
            env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
            for (k, v) in extraEnv { env[k] = v }
            process.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            if let stdinText {
                let inPipe = Pipe()
                process.standardInput = inPipe
                if let data = stdinText.data(using: .utf8) {
                    inPipe.fileHandleForWriting.write(data)
                }
                try? inPipe.fileHandleForWriting.close()
            }

            final class BufferBox: @unchecked Sendable {
                let lock = NSLock()
                var outData = Data()
                var errData = Data()
                var firstByteMs: Int?
                var finished = false
            }
            let box = BufferBox()

            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                guard !chunk.isEmpty else { return }
                box.lock.lock()
                if box.firstByteMs == nil {
                    box.firstByteMs = PrismHarnessRunner.elapsedMs(since: startTime)
                }
                box.outData.append(chunk)
                let snapshot = String(data: box.outData, encoding: .utf8)
                box.lock.unlock()
                if let snapshot {
                    onStdoutChunk?(PrismOutputParser.stripThinkBlocks(snapshot))
                }
            }

            errPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                guard !chunk.isEmpty else { return }
                box.lock.lock()
                box.errData.append(chunk)
                box.lock.unlock()
            }

            let timeoutTask = Task.detached {
                try? await Task.sleep(for: .seconds(max(10, timeoutSeconds)))
                if !Task.isCancelled, process.isRunning {
                    process.terminate()
                }
            }

            process.terminationHandler = { proc in
                timeoutTask.cancel()
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil

                let tailOut = outPipe.fileHandleForReading.readDataToEndOfFile()
                let tailErr = errPipe.fileHandleForReading.readDataToEndOfFile()

                box.lock.lock()
                if !tailOut.isEmpty { box.outData.append(tailOut) }
                if !tailErr.isEmpty { box.errData.append(tailErr) }
                let outStr = String(data: box.outData, encoding: .utf8) ?? ""
                let errStr = String(data: box.errData, encoding: .utf8) ?? ""
                let ttft = box.firstByteMs
                let alreadyFinished = box.finished
                box.finished = true
                box.lock.unlock()

                if !alreadyFinished {
                    continuation.resume(returning: (outStr, errStr, proc.terminationStatus, ttft))
                }
            }

            do {
                try process.run()
            } catch {
                timeoutTask.cancel()
                continuation.resume(throwing: error)
            }
        }
    }

    public static func elapsedMs(since start: ContinuousClock.Instant) -> Int {
        let elapsed = start.duration(to: .now)
        let seconds = Double(elapsed.components.seconds)
        let atto = Double(elapsed.components.attoseconds) / 1e18
        return max(1, Int(((seconds + atto) * 1000.0).rounded()))
    }
}
