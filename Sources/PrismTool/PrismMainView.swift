import AppKit
import MiniBoxCore
import SwiftUI

private enum PrismHubTab: String, CaseIterable, Identifiable {
    case workspace = "Workspace"
    case routing = "Routing (L1–L3)"
    case benchmark = "Benchmark Lab"

    var id: String { rawValue }
}

public struct PrismMainView: View {
    @Bindable private var config = PrismConfigStore.shared
    let onLaunchWithText: (String) -> Void
    let onLaunchFromClipboard: () -> Void

    @State private var activeTab: PrismHubTab = .workspace
    @State private var scratchInput: String = PrismBenchmarkCase.builtInCases[0].sampleText
    @State private var splashModelDetected: String?

    // Benchmark state
    @State private var benchProfiles: [PrismProfile] = [
        PrismProfile(backend: .splashLocal, model: "auto", effort: .off),
        PrismProfile(backend: .splashLocal, model: "auto", effort: .low),
        PrismProfile(backend: .codexCLI, model: "gpt-6-luna", effort: .low)
    ]
    @State private var benchRows: [PrismBenchmarkRow] = []
    @State private var isBenchmarking = false
    @State private var selectedRow: PrismBenchmarkRow?

    public init(
        onLaunchWithText: @escaping (String) -> Void,
        onLaunchFromClipboard: @escaping () -> Void
    ) {
        self.onLaunchWithText = onLaunchWithText
        self.onLaunchFromClipboard = onLaunchFromClipboard
    }

    public var body: some View {
        MiniAppStageContainer(
            title: "Prism",
            subtitle: "Select text anywhere → ⌘⇧E for instant summary, live diagrams & MCP actions.",
            symbolName: "diamond.fill",
            statusColor: splashModelDetected != nil ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber,
            statusHelp: splashModelDetected != nil ? "Splash local engine reachable at 127.0.0.1:8000" : "Splash local engine offline",
            accent: Color(red: 0.36, green: 0.44, blue: 0.96),
            scrollable: false,
            showsHeaderDivider: true
        ) {
            Picker("", selection: $activeTab) {
                ForEach(PrismHubTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 280)
        } content: {
            Group {
                switch activeTab {
                case .workspace:
                    workspaceTab
                case .routing:
                    routingTab
                case .benchmark:
                    benchmarkTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            splashModelDetected = await PrismHarnessRunner.shared.probeSplashModel()
        }
    }

    // MARK: - Workspace Tab

    private var workspaceTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Active Tier Overview Strip
                HStack(spacing: 10) {
                    tierSummaryBadge(.quickSummary, profile: config.routing.summary)
                    tierSummaryBadge(.visualCanvas, profile: config.routing.visual)
                    tierSummaryBadge(.agentAction, profile: config.routing.agent)
                }

                // Try Prism directly on pasted/edited text
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("TEST PRISM CARD")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Use Clipboard") {
                            onLaunchFromClipboard()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    TextEditor(text: $scratchInput)
                        .font(.system(size: 12.5, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .frame(minHeight: 130, maxHeight: 190)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(MiniBoxTheme.subtleFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
                        )

                    HStack {
                        Text("Tip: Select text in Slack, Chrome, or code and press ⌘⇧E anytime.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        MiniAppActionButton(
                            "Open Floating Card",
                            symbolName: "diamond.fill",
                            keycap: "⌘⇧E",
                            variant: .primary,
                            isDisabled: scratchInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ) {
                            onLaunchWithText(scratchInput)
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func tierSummaryBadge(_ tier: PrismTier, profile: PrismProfile) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tier.label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(profile.badgeLabel)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(MiniBoxTheme.subtleFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
        )
        .onTapGesture {
            activeTab = .routing
        }
    }

    // MARK: - Routing Tab (Per-Tier Backend + Model + Effort)

    private var routingTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Configure which harness, model, and effort level runs for each action tier.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset Defaults") {
                        config.resetDefaults()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                tierEditorCard(tier: .quickSummary, profile: $config.routing.summary)
                tierEditorCard(tier: .visualCanvas, profile: $config.routing.visual)
                tierEditorCard(tier: .agentAction, profile: $config.routing.agent)
            }
            .padding(24)
        }
    }

    private func tierEditorCard(tier: PrismTier, profile: Binding<PrismProfile>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tier.label)
                    .font(.system(size: 13.5, weight: .bold))
                Text(tier.description)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("HARNESS / PROVIDER")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Picker("", selection: profile.backend) {
                        ForEach(PrismBackend.allCases) { backend in
                            Text(backend.displayName).tag(backend)
                        }
                    }
                    .labelsHidden()
                    .onChange(of: profile.wrappedValue.backend) { _, newBackend in
                        profile.wrappedValue.model = newBackend.defaultModel
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 4) {
                    Text("MODEL")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("Model ID", text: profile.model)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 4) {
                    Text("EFFORT")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Picker("", selection: profile.effort) {
                        ForEach(PrismEffort.allCases) { eff in
                            Text(eff.label).tag(eff)
                        }
                    }
                    .labelsHidden()
                }
                .frame(width: 105)
            }

            // Quick model preset chips for the chosen backend
            HStack(spacing: 6) {
                Text("Presets:")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                ForEach(profile.wrappedValue.backend.suggestedModels, id: \.self) { suggestion in
                    Button(suggestion) {
                        profile.wrappedValue.model = suggestion
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(MiniBoxTheme.subtleFill))
                    .overlay(Capsule().strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.7))
                }
            }

            if profile.wrappedValue.backend == .splashLocal || profile.wrappedValue.backend == .openAICompatible {
                HStack(spacing: 10) {
                    TextField("Endpoint URL (e.g. http://127.0.0.1:8000/v1)", text: profile.endpointURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                    if profile.wrappedValue.backend == .openAICompatible {
                        TextField("API Key Env Var (optional)", text: profile.apiKeyEnvVar)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                            .frame(width: 190)
                    }
                }
            }

            if profile.wrappedValue.backend == .customCLI {
                TextField("Shell command (reads stdin; env: PRISM_PROMPT_FILE, PRISM_MODEL, PRISM_EFFORT)", text: profile.customCommand)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(MiniBoxTheme.subtleFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(MiniBoxTheme.hairline, lineWidth: 0.8)
        )
    }

    // MARK: - Benchmark Lab Tab

    private var benchmarkTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Compare TTFT, total latency & syntax validity across your local models and harnesses.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text("Profiles: \(benchProfiles.map(\.badgeLabel).joined(separator: "  vs  "))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Button {
                    runBenchmark()
                } label: {
                    HStack(spacing: 6) {
                        if isBenchmarking {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "stopwatch")
                        }
                        Text(isBenchmarking ? "Running…" : "Run Benchmark")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(MiniBoxTheme.accentGradient))
                }
                .buttonStyle(.plain)
                .disabled(isBenchmarking)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)

            Rectangle().fill(MiniBoxTheme.hairline).frame(height: 1)

            if benchRows.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("Click Run Benchmark to test Splash Qwen4 (Off/Low) vs Codex gpt-6-luna")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                List(benchRows) { row in
                    HStack(spacing: 10) {
                        Image(systemName: row.error != nil ? "xmark.circle.fill" : (row.validStructure ? "checkmark.circle.fill" : "exclamationmark.circle.fill"))
                            .foregroundStyle(row.error != nil ? .red : (row.validStructure ? MiniBoxTheme.signalGreen : MiniBoxTheme.signalAmber))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.caseTitle)
                                .font(.system(size: 12, weight: .semibold))
                            Text(row.profile.badgeLabel)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            if let err = row.error {
                                Text(err)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.red)
                                    .lineLimit(1)
                            } else {
                                Text(row.outputPreview)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer()

                        if let ttft = row.ttftMs, let total = row.totalMs {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("TTFT \(ttft)ms")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                Text("Total \(total)ms")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedRow = row
                    }
                }
            }
        }
        .sheet(item: $selectedRow) { row in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(row.caseTitle) — \(row.profile.badgeLabel)")
                        .font(.headline)
                    Spacer()
                    Button("Close") { selectedRow = nil }
                }
                ScrollView {
                    Text(row.fullOutput.isEmpty ? (row.error ?? "") : row.fullOutput)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(20)
            .frame(width: 560, height: 420)
        }
    }

    private func runBenchmark() {
        isBenchmarking = true
        benchRows = []
        let profiles = benchProfiles
        Task { @MainActor in
            _ = await PrismBenchmarkRunner.runSuite(profiles: profiles) { row in
                Task { @MainActor in
                    benchRows.append(row)
                }
            }
            isBenchmarking = false
        }
    }
}
