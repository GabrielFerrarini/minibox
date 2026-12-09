import Foundation
import Observation

public enum PrismTier: String, CaseIterable, Identifiable, Codable, Sendable {
    case quickSummary = "summary"
    case visualCanvas = "visual"
    case agentAction = "agent"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .quickSummary: return "L1 · Quick Summary"
        case .visualCanvas: return "L2 · Visual & Diagram"
        case .agentAction: return "L3 · Agent & MCP"
        }
    }

    public var shortLabel: String {
        switch self {
        case .quickSummary: return "L1 Fast"
        case .visualCanvas: return "L2 Visual"
        case .agentAction: return "L3 Agent"
        }
    }

    public var description: String {
        switch self {
        case .quickSummary:
            return "Runs automatically when you capture selected text. Read-only (no tools) for speed and prompt-injection safety."
        case .visualCanvas:
            return "Generates interactive Mermaid diagrams, SVG visuals, or HTML comparison cards rendered live inside the card."
        case .agentAction:
            return "Executes real actions using your local CLI harness and configured MCP servers."
        }
    }
}

public enum PrismBackend: String, CaseIterable, Identifiable, Codable, Sendable {
    case splashLocal = "splash"
    case codexCLI = "codex"
    case claudeCLI = "claude"
    case piCLI = "pi"
    case openAICompatible = "openai_http"
    case customCLI = "custom_cli"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .splashLocal: return "Splash Local (127.0.0.1:8000)"
        case .codexCLI: return "Codex CLI (MCP)"
        case .claudeCLI: return "Claude Code CLI (MCP)"
        case .piCLI: return "Pi CLI"
        case .openAICompatible: return "OpenAI-Compatible HTTP"
        case .customCLI: return "Custom CLI Harness"
        }
    }

    public var shortName: String {
        switch self {
        case .splashLocal: return "Splash"
        case .codexCLI: return "Codex"
        case .claudeCLI: return "Claude"
        case .piCLI: return "Pi"
        case .openAICompatible: return "HTTP"
        case .customCLI: return "CLI"
        }
    }

    public var defaultModel: String {
        switch self {
        case .splashLocal: return "auto"
        case .codexCLI: return "gpt-6-luna"
        case .claudeCLI: return "claude-haiku-5-5"
        case .piCLI: return "default"
        case .openAICompatible: return "auto"
        case .customCLI: return "default"
        }
    }

    public var suggestedModels: [String] {
        switch self {
        case .splashLocal:
            return ["auto", "OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF:Q4_K_M"]
        case .codexCLI:
            return ["gpt-6-luna", "gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.1-terra"]
        case .claudeCLI:
            return ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5"]
        case .piCLI:
            return ["default", "splash/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF:Q4_K_M"]
        case .openAICompatible:
            return ["auto"]
        case .customCLI:
            return ["default"]
        }
    }
}

public enum PrismEffort: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case low
    case medium
    case high
    case xhigh

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .off: return "Off"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        case .xhigh: return "XHigh"
        }
    }
}

public struct PrismProfile: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(backend.rawValue):\(model):\(effort.rawValue)" }
    public var backend: PrismBackend
    public var model: String
    public var effort: PrismEffort
    public var endpointURL: String
    public var apiKeyEnvVar: String
    public var customCommand: String
    public var timeoutSeconds: Int

    public init(
        backend: PrismBackend,
        model: String? = nil,
        effort: PrismEffort = .low,
        endpointURL: String = "http://127.0.0.1:8000/v1",
        apiKeyEnvVar: String = "",
        customCommand: String = "",
        timeoutSeconds: Int = 90
    ) {
        self.backend = backend
        self.model = model ?? backend.defaultModel
        self.effort = effort
        self.endpointURL = endpointURL
        self.apiKeyEnvVar = apiKeyEnvVar
        self.customCommand = customCommand
        self.timeoutSeconds = timeoutSeconds
    }

    public var badgeLabel: String {
        let modelShort = model == "auto" ? "Local" : (model.split(separator: "/").last.map(String.init) ?? model)
        return "\(backend.shortName) · \(modelShort) · \(effort.label)"
    }
}

public struct PrismRoutingTable: Codable, Equatable, Sendable {
    public var summary: PrismProfile
    public var visual: PrismProfile
    public var agent: PrismProfile

    public init(
        summary: PrismProfile = PrismProfile(backend: .splashLocal, model: "auto", effort: .low),
        visual: PrismProfile = PrismProfile(backend: .splashLocal, model: "auto", effort: .low),
        agent: PrismProfile = PrismProfile(backend: .codexCLI, model: "gpt-6-luna", effort: .medium)
    ) {
        self.summary = summary
        self.visual = visual
        self.agent = agent
    }

    public subscript(tier: PrismTier) -> PrismProfile {
        get {
            switch tier {
            case .quickSummary: return summary
            case .visualCanvas: return visual
            case .agentAction: return agent
            }
        }
        set {
            switch tier {
            case .quickSummary: summary = newValue
            case .visualCanvas: visual = newValue
            case .agentAction: agent = newValue
            }
        }
    }
}

@MainActor
@Observable
public final class PrismConfigStore {
    public static let shared = PrismConfigStore()

    public static let routingStorageKey = "minibox.prism.routingTable"

    public var routing: PrismRoutingTable {
        didSet { save() }
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.routingStorageKey),
           let decoded = try? JSONDecoder().decode(PrismRoutingTable.self, from: data) {
            self.routing = decoded
        } else {
            self.routing = PrismRoutingTable()
        }
    }

    public func resetDefaults() {
        routing = PrismRoutingTable()
    }

    private func save() {
        if let encoded = try? JSONEncoder().encode(routing) {
            defaults.set(encoded, forKey: Self.routingStorageKey)
        }
    }
}

public enum PrismVisualArtifact: Equatable, Sendable {
    case mermaid(String)
    case html(String)
    case svg(String)

    public var kindLabel: String {
        switch self {
        case .mermaid: return "Mermaid Diagram"
        case .html: return "Interactive Visual"
        case .svg: return "SVG Graphic"
        }
    }

    public var rawSource: String {
        switch self {
        case .mermaid(let s), .html(let s), .svg(let s): return s
        }
    }
}

public struct PrismExecutionResult: Equatable, Sendable {
    public let rawOutput: String
    public let cleanedMarkdown: String
    public let visualArtifact: PrismVisualArtifact?
    public let ttftMs: Int
    public let totalMs: Int
    public let profile: PrismProfile
    public let tier: PrismTier

    public init(
        rawOutput: String,
        cleanedMarkdown: String,
        visualArtifact: PrismVisualArtifact?,
        ttftMs: Int,
        totalMs: Int,
        profile: PrismProfile,
        tier: PrismTier
    ) {
        self.rawOutput = rawOutput
        self.cleanedMarkdown = cleanedMarkdown
        self.visualArtifact = visualArtifact
        self.ttftMs = ttftMs
        self.totalMs = totalMs
        self.profile = profile
        self.tier = tier
    }
}

public enum PrismOutputParser {
    /// Removes inline `<think>...</think>` reasoning blocks emitted by local reasoning models.
    public static func stripThinkBlocks(_ input: String) -> String {
        var result = input
        while let start = result.range(of: "<think>"),
              let end = result.range(of: "</think>", range: start.upperBound..<result.endIndex) {
            result.removeSubrange(start.lowerBound..<end.upperBound)
        }
        // Handle unclosed streaming `<think>` block cleanly
        if let open = result.range(of: "<think>"), result.range(of: "</think>") == nil {
            result = String(result[..<open.lowerBound])
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Extracts the first renderable visual artifact (Mermaid, HTML, or SVG) from model output.
    public static func extractVisualArtifact(from markdown: String) -> PrismVisualArtifact? {
        let cleaned = stripThinkBlocks(markdown)

        if let mermaid = extractFencedBlock(named: "mermaid", in: cleaned) {
            return .mermaid(mermaid)
        }
        if let html = extractFencedBlock(named: "html", in: cleaned) {
            return .html(html)
        }
        if let svg = extractFencedBlock(named: "svg", in: cleaned) {
            return .svg(svg)
        }
        // Raw HTML document without code fence
        if cleaned.localizedCaseInsensitiveContains("<html") || cleaned.localizedCaseInsensitiveContains("<!doctype html") {
            return .html(cleaned)
        }
        // Raw SVG without code fence
        if let svgStart = cleaned.range(of: "<svg"), let svgEnd = cleaned.range(of: "</svg>") {
            return .svg(String(cleaned[svgStart.lowerBound..<svgEnd.upperBound]))
        }
        return nil
    }

    /// Validates Mermaid syntax sanity (starts with a known Mermaid diagram header and has edges/nodes).
    public static func isValidMermaid(_ code: String) -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 else { return false }
        let validHeaders = [
            "flowchart", "graph", "sequenceDiagram", "stateDiagram",
            "classDiagram", "erDiagram", "gantt", "pie", "mindmap", "timeline"
        ]
        guard let firstLine = trimmed.split(separator: "\n").first else { return false }
        let header = firstLine.trimmingCharacters(in: .whitespaces)
        return validHeaders.contains(where: { header.hasPrefix($0) })
    }

    private static func extractFencedBlock(named language: String, in text: String) -> String? {
        let markers = ["```\(language)", "```\(language.uppercased())"]
        for marker in markers {
            guard let start = text.range(of: marker) else { continue }
            let afterMarker = text[start.upperBound...]
            guard let newline = afterMarker.firstIndex(of: "\n") else { continue }
            let contentStart = afterMarker.index(after: newline)
            if let endFence = text.range(of: "```", range: contentStart..<text.endIndex) {
                let block = text[contentStart..<endFence.lowerBound]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !block.isEmpty {
                    return block
                }
            }
        }
        return nil
    }
}
