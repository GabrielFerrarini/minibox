import Foundation

public enum NeuralVoiceError: Error, LocalizedError, Sendable {
    case edgeTTSUnavailable
    case missingOpenAIAPIKey
    case synthesisFailed(String)
    case emptyAudio
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .edgeTTSUnavailable:
            return "Neither edge-tts nor uv was found on this Mac. Install uv (brew install uv) or switch to macOS Offline."
        case .missingOpenAIAPIKey:
            return "No OpenAI API key configured. Add it in AudioBrief Settings or set OPENAI_API_KEY."
        case .synthesisFailed(let detail):
            return "Voice synthesis failed: \(detail)"
        case .emptyAudio:
            return "Voice provider returned empty audio."
        case .cancelled:
            return "Voice synthesis cancelled."
        }
    }
}

public struct EdgeTTSInvocation: Equatable, Sendable {
    public let executablePath: String
    public let baseArguments: [String]
    public let displayLabel: String

    public init(executablePath: String, baseArguments: [String], displayLabel: String) {
        self.executablePath = executablePath
        self.baseArguments = baseArguments
        self.displayLabel = displayLabel
    }
}

/// Synthesizes high-quality neural MP3 speech via Microsoft Edge Neural (`edge-tts` / `uv`, free, zero key)
/// or OpenAI TTS (`gpt-4o-mini-tts` / `tts-1`, same engine used in Praxis).
public actor NeuralVoiceSynthesizer {
    public static let shared = NeuralVoiceSynthesizer()

    public init() {}

    /// Discovers a runnable `edge-tts` binary directly or via `uv run --no-project --with edge-tts edge-tts`.
    public nonisolated static func discoverEdgeTTS() -> EdgeTTSInvocation? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let envPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let pathDirs = envPath.split(separator: ":").map(String.init)

        let commonDirs = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.cargo/bin",
            "\(home)/Library/Python/3.13/bin",
            "\(home)/Library/Python/3.12/bin",
            "\(home)/Library/Python/3.11/bin",
            "/usr/bin"
        ]
        let searchDirs = orderedUnique(pathDirs + commonDirs)

        // 1. Prefer direct `edge-tts` CLI if installed
        for dir in searchDirs {
            let candidate = "\(dir)/edge-tts"
            if fm.isExecutableFile(atPath: candidate) {
                return EdgeTTSInvocation(
                    executablePath: candidate,
                    baseArguments: [],
                    displayLabel: "edge-tts (\(candidate))"
                )
            }
        }

        // 2. Use `uv run --no-project --with edge-tts edge-tts` (same zero-setup path as animated-tour)
        for dir in searchDirs {
            let candidate = "\(dir)/uv"
            if fm.isExecutableFile(atPath: candidate) {
                return EdgeTTSInvocation(
                    executablePath: candidate,
                    baseArguments: ["run", "--no-project", "--with", "edge-tts", "edge-tts"],
                    displayLabel: "uv + edge-tts"
                )
            }
        }

        return nil
    }

    /// Synthesizes MP3 audio using Microsoft Edge Neural voices (free, no account required).
    public func synthesizeEdgeNeural(
        text: String,
        voiceID: String
    ) async throws -> Data {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw NeuralVoiceError.emptyAudio }
        guard let invocation = Self.discoverEdgeTTS() else {
            throw NeuralVoiceError.edgeTTSUnavailable
        }

        try Task.checkCancellation()

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-audiobrief-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let args = invocation.baseArguments + [
            "--voice", voiceID,
            "--text", cleaned,
            "--write-media", tempFile.path
        ]

        let result = try await runProcess(
            executablePath: invocation.executablePath,
            arguments: args
        )

        try Task.checkCancellation()

        guard result.exitCode == 0 else {
            let errText = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw NeuralVoiceError.synthesisFailed(errText.isEmpty ? "exit code \(result.exitCode)" : String(errText.prefix(220)))
        }

        guard let data = try? Data(contentsOf: tempFile), !data.isEmpty else {
            throw NeuralVoiceError.emptyAudio
        }

        return data
    }

    /// Synthesizes MP3 audio using OpenAI TTS (`gpt-4o-mini-tts` or `tts-1`, matching Praxis).
    public func synthesizeOpenAI(
        text: String,
        voiceID: String,
        model: String = AudioBriefConfigStore.defaultOpenAIModel,
        apiKey: String
    ) async throws -> Data {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw NeuralVoiceError.emptyAudio }

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw NeuralVoiceError.missingOpenAIAPIKey }

        guard let url = URL(string: "https://api.openai.com/v1/audio/speech") else {
            throw NeuralVoiceError.synthesisFailed("Invalid OpenAI speech endpoint.")
        }

        var payload: [String: Any] = [
            "model": model,
            "voice": voiceID,
            "input": cleaned,
            "response_format": "mp3"
        ]
        if model.hasPrefix("gpt-4o") {
            payload["instructions"] = "Speak in a calm, crisp, articulate executive briefing voice with natural pacing."
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch is CancellationError {
            throw NeuralVoiceError.cancelled
        } catch {
            throw NeuralVoiceError.synthesisFailed(error.localizedDescription)
        }

        try Task.checkCancellation()

        guard let http = response as? HTTPURLResponse else {
            throw NeuralVoiceError.synthesisFailed("No HTTP response from OpenAI TTS.")
        }
        guard http.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NeuralVoiceError.synthesisFailed("HTTP \(http.statusCode): \(body.prefix(180))")
        }
        guard !data.isEmpty else {
            throw NeuralVoiceError.emptyAudio
        }

        return data
    }

    // MARK: - Subprocess Execution

    private struct ProcessOutput: Sendable {
        let exitCode: Int32
        let stderr: String
    }

    private func runProcess(executablePath: String, arguments: [String]) async throws -> ProcessOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.temporaryDirectory

        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extraPath = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:\(home)/.cargo/bin"
        env["PATH"] = extraPath + ":" + (env["PATH"] ?? "/usr/bin:/bin")
        env["PYTHONUTF8"] = "1"
        process.environment = env

        let stderrPipe = Pipe()
        let stdoutPipe = Pipe()
        process.standardError = stderrPipe
        process.standardOutput = stdoutPipe

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { proc in
                    let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    let errStr = String(data: errData, encoding: .utf8) ?? ""
                    continuation.resume(returning: ProcessOutput(exitCode: proc.terminationStatus, stderr: errStr))
                }
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: NeuralVoiceError.synthesisFailed(error.localizedDescription))
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    private nonisolated static func orderedUnique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items where !item.isEmpty {
            if seen.insert(item).inserted {
                result.append(item)
            }
        }
        return result
    }
}
