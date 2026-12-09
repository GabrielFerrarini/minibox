import Foundation

public struct PrismBenchmarkCase: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let tier: PrismTier
    public let instruction: String?
    public let sampleText: String

    public static let builtInCases: [PrismBenchmarkCase] = [
        PrismBenchmarkCase(
            id: "summary-incident",
            title: "Incident Summary (EN)",
            tier: .quickSummary,
            instruction: nil,
            sampleText: """
            At 14:22 UTC the checkout webhook worker started returning HTTP 502 on 18% of Stripe invoice.paid events after deploy r418 bumped connection pool max_idle from 10 to 60 without raising Postgres max_connections (100). Read replicas stayed healthy, p99 latency on /api/orders jumped from 110ms to 3.4s, and 42 orders entered pending_reconcile. Rollback to r417 restored p99 to 125ms at 14:37 UTC; replay script recovered 40/42 orders and 2 need manual refund verification.
            """
        ),
        PrismBenchmarkCase(
            id: "diagram-flow",
            title: "Architecture → Mermaid Diagram",
            tier: .visualCanvas,
            instruction: "Produce a clean Mermaid flowchart showing the full request lifecycle and failure branch.",
            sampleText: """
            User selects text in any macOS app and presses Cmd+Shift+E. Prism reads selection via Accessibility API (falling back to temporary Cmd+C copy/restore if needed). For L1 Quick Summary, Prism streams directly to local Splash Qwen4 (no tools). If the user clicks Diagram, Prism routes to L2 Visual and renders the Mermaid or HTML output inside a sandboxed WKWebView. If the user asks for an external action, Prism routes to L3 Agent (Codex/Claude CLI with MCP tools).
            """
        ),
        PrismBenchmarkCase(
            id: "summary-ptbr",
            title: "Resumo Executivo (PT-BR)",
            tier: .quickSummary,
            instruction: nil,
            sampleText: """
            Pessoal, fechamos a revisão da migração do banco de eventos para ClickHouse: o custo mensal cai de R$ 18.400 para R$ 4.900 e as queries de funil 30d caíram de 14s para 380ms. Único bloqueio antes de virar produção sexta-feira é validar o backfill dos últimos 90 dias (estimado em 3h) e garantir idempotência no consumidor Kafka caso haja rebalanceamento durante o corte.
            """
        )
    ]
}

public struct PrismBenchmarkRow: Identifiable, Sendable {
    public let id = UUID()
    public let caseTitle: String
    public let profile: PrismProfile
    public let ttftMs: Int?
    public let totalMs: Int?
    public let validStructure: Bool
    public let outputPreview: String
    public let fullOutput: String
    public let error: String?
}

public enum PrismBenchmarkRunner {
    public static func runSuite(
        profiles: [PrismProfile],
        cases: [PrismBenchmarkCase] = PrismBenchmarkCase.builtInCases,
        onRowFinished: (@Sendable (PrismBenchmarkRow) -> Void)? = nil
    ) async -> [PrismBenchmarkRow] {
        var rows: [PrismBenchmarkRow] = []

        for testCase in cases {
            for profile in profiles {
                do {
                    let res = try await PrismHarnessRunner.shared.run(
                        tier: testCase.tier,
                        profile: profile,
                        selectedText: testCase.sampleText,
                        instruction: testCase.instruction
                    )
                    let valid = evaluateValidity(tier: testCase.tier, result: res)
                    let preview = res.cleanedMarkdown
                        .replacingOccurrences(of: "\n", with: " ")
                        .prefix(120)
                    let row = PrismBenchmarkRow(
                        caseTitle: testCase.title,
                        profile: profile,
                        ttftMs: res.ttftMs,
                        totalMs: res.totalMs,
                        validStructure: valid,
                        outputPreview: String(preview),
                        fullOutput: res.cleanedMarkdown,
                        error: nil
                    )
                    rows.append(row)
                    onRowFinished?(row)
                } catch {
                    let row = PrismBenchmarkRow(
                        caseTitle: testCase.title,
                        profile: profile,
                        ttftMs: nil,
                        totalMs: nil,
                        validStructure: false,
                        outputPreview: "",
                        fullOutput: "",
                        error: error.localizedDescription
                    )
                    rows.append(row)
                    onRowFinished?(row)
                }
            }
        }
        return rows
    }

    public static func evaluateValidity(tier: PrismTier, result: PrismExecutionResult) -> Bool {
        switch tier {
        case .quickSummary:
            let hasBullets = result.cleanedMarkdown.contains("- ") || result.cleanedMarkdown.contains("* ")
            return result.cleanedMarkdown.count >= 40 && hasBullets
        case .visualCanvas:
            guard let artifact = result.visualArtifact else { return false }
            switch artifact {
            case .mermaid(let code): return PrismOutputParser.isValidMermaid(code)
            case .html(let html): return html.count >= 40
            case .svg(let svg): return svg.contains("<svg") && svg.contains("</svg>")
            }
        case .agentAction:
            return result.cleanedMarkdown.count >= 20
        }
    }
}
