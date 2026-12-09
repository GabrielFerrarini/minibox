import Foundation
import MiniBoxCore
import PrismTool
import Testing

@Suite("Prism Mini-App Tests")
struct PrismTests {

    @Test("PrismMiniApp satisfies MiniBox contract invariants")
    @MainActor
    func contractValidation() {
        let app = PrismMiniApp()
        let violations = MiniAppContractValidator.validate([app])
        #expect(violations.isEmpty, "Violations: \(violations)")
    }

    @Test("PrismOutputParser strips reasoning blocks and extracts Mermaid/HTML/SVG visuals")
    func outputParserExtractsVisuals() throws {
        let rawWithThink = """
        <think>internal reasoning steps here</think>
        Here is the flow:
        ```mermaid
        flowchart LR
            A["Selected Text"] --> B["Splash Qwen4"]
            B --> C["Visual Card"]
        ```
        """
        let cleaned = PrismOutputParser.stripThinkBlocks(rawWithThink)
        #expect(!cleaned.contains("<think>"))
        #expect(cleaned.contains("flowchart LR"))

        let artifact = try #require(PrismOutputParser.extractVisualArtifact(from: rawWithThink))
        guard case .mermaid(let code) = artifact else {
            Issue.record("Expected mermaid visual artifact")
            return
        }
        #expect(PrismOutputParser.isValidMermaid(code))

        let htmlOutput = """
        ```html
        <div class="card"><h1>Comparison</h1></div>
        ```
        """
        let htmlArtifact = try #require(PrismOutputParser.extractVisualArtifact(from: htmlOutput))
        guard case .html(let html) = htmlArtifact else {
            Issue.record("Expected HTML artifact")
            return
        }
        #expect(html.contains("Comparison"))
    }

    @Test("PrismConfigStore persists independent per-tier backend, model, and effort routing")
    @MainActor
    func routingTablePersistsPerTier() throws {
        let suiteName = "com.tiago.minibox.prism.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PrismConfigStore(defaults: defaults)
        store.routing.summary = PrismProfile(backend: .splashLocal, model: "auto", effort: .off)
        store.routing.visual = PrismProfile(backend: .claudeCLI, model: "claude-haiku-5-5", effort: .low)
        store.routing.agent = PrismProfile(backend: .codexCLI, model: "gpt-6-luna", effort: .high)

        let reloaded = PrismConfigStore(defaults: defaults)
        #expect(reloaded.routing.summary.backend == .splashLocal)
        #expect(reloaded.routing.summary.effort == .off)
        #expect(reloaded.routing.visual.backend == .claudeCLI)
        #expect(reloaded.routing.visual.model == "claude-haiku-5-5")
        #expect(reloaded.routing.agent.backend == .codexCLI)
        #expect(reloaded.routing.agent.effort == .high)
    }

    @Test("PrismAttributedMarkdownBuilder formats TL;DR, bullets, bold, and code blocks into selectable attributed text")
    @MainActor
    func attributedMarkdownBuilderFormatsCleanly() {
        let md = """
        **TL;DR:** Deploy fixed latency.
        - Root cause was `max_idle` pool mismatch.
        - **Rollback** restored p99 in 15 min.
        ```swift
        let x = 42
        ```
        """
        let attr = PrismAttributedMarkdownBuilder.build(from: md)
        let plain = attr.string
        #expect(plain.contains("TL;DR"))
        #expect(plain.contains("Deploy fixed latency."))
        #expect(plain.contains("•  Root cause was"))
        #expect(plain.contains("let x = 42"))
        #expect(!plain.contains("**"))
    }

    @Test("PrismPromptBuilder preserves multi-turn conversation history")
    func multiTurnPromptIncludesHistory() {
        let prompt = PrismPromptBuilder.userPrompt(
            selectedText: "Original snippet",
            instruction: "Explain bullet 2",
            priorTurns: [(question: "Summarize", answer: "TL;DR summary")]
        )
        #expect(prompt.contains("PRIOR CONVERSATION:"))
        #expect(prompt.contains("TL;DR summary"))
        #expect(prompt.contains("Explain bullet 2"))
        #expect(prompt.contains("Original snippet"))
    }

    @MainActor
    @Test("PrismCardSession prefers full original source text over summary for Audio Brief & Digest handoff")
    func cardSessionPrefersFullSourceOverSummary() {
        let original = "Full architectural specification with concrete latency numbers, rollout phases, and rollback thresholds."
        let session = PrismCardSession(
            ingested: IngestedText(text: original, sourceAppName: "Cursor", method: "Selection")
        )
        session.turns = [
            PrismConversationTurn(
                prompt: nil,
                markdown: "Short TL;DR summary.",
                isRunning: false,
                tier: .quickSummary
            )
        ]

        #expect(session.hasOriginalSourceText)
        #expect(session.fullSourceHandoffText == original)

        // When there is no source text (e.g. screenshot Vision), gracefully fall back to latestMarkdown
        let imageOnlySession = PrismCardSession(
            ingested: IngestedText(
                text: "",
                sourceAppName: "SnapShot",
                method: "Vision",
                imagePNGData: Data([0x89, 0x50, 0x4E, 0x47])
            )
        )
        imageOnlySession.turns = [
            PrismConversationTurn(
                prompt: nil,
                markdown: "Vision analysis of the architecture diagram.",
                isRunning: false,
                tier: .quickSummary
            )
        ]
        #expect(!imageOnlySession.hasOriginalSourceText)
        #expect(imageOnlySession.fullSourceHandoffText == "Vision analysis of the architecture diagram.")
    }
}
