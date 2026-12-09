import DigestTool
import Foundation
import MiniBoxCore
import Testing

@Suite("Standalone Digest Mini-App Tests")
struct DigestTests {

    @Test("DigestMiniApp passes contract validation, exposes ⌘⇧D hotkey, and registers MiniBoxHandoff 'digest.enqueue'")
    @MainActor
    func contractValidationAndHandoff() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-digest-app-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("digest-queue.json", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suiteName = "com.tiago.minibox.digest.contract.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let previousHandler = MiniBoxHandoff.shared.onTextForDigest
        defer { MiniBoxHandoff.shared.onTextForDigest = previousHandler }

        let store = DigestStore(storageURL: storageURL)
        let config = DigestConfigStore(defaults: defaults)
        config.autoProcess = false

        let app = DigestMiniApp(store: store, config: config)
        let violations = MiniAppContractValidator.validate([app])
        #expect(violations.isEmpty, "Violations: \(violations)")
        #expect(app.id == "digest")
        #expect(app.category == .productivity)
        #expect(app.defaultHotkey?.displayString == "⇧⌘D")
        #expect(app.supportsStandaloneWindow == false)
        #expect(app.makeMainView() != nil)
        #expect(app.makeSettingsView() != nil)
        #expect(MiniBoxHandoff.shared.canQueueDigest == true)

        // Verify discoverable entity action "digest.enqueue"
        let actions = MiniBoxHandoff.shared.actions(for: .text)
        let enqueueAction = try #require(actions.first(where: { $0.id == DigestMiniApp.entityEnqueueActionID }))
        #expect(enqueueAction.targetAppID == "digest")
        #expect(enqueueAction.acceptedKinds.contains(.text))
        #expect(enqueueAction.acceptedKinds.contains(.link))

        let entity = MiniBoxEntity.text(
            "Ship v2 billing migration before 5pm UTC.",
            title: "Billing Migration",
            sourceAppID: "prism",
            sourceName: "Prism"
        )
        let dispatched = MiniBoxHandoff.shared.dispatch(entity: entity, toActionID: DigestMiniApp.entityEnqueueActionID)
        #expect(dispatched == true)
        #expect(store.activeItems.count == 1)
        #expect(store.activeItems.first?.sourceName == "Prism")
        #expect(store.activeItems.first?.rawText.contains("Billing Migration") == true)
    }

    @Test("DigestStore persists enqueue, analysis update, archive, briefing, and reload round-trip")
    @MainActor
    func storePersistenceRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-digest-tests-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("digest-queue.json", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = DigestStore(storageURL: storageURL)
        #expect(store.items.isEmpty)

        let first = store.enqueue(
            rawText: "Production alert: Redis failover triggered on eu-west-1. Need manual verification before 5pm.",
            sourceName: "Slack"
        )
        let second = store.enqueue(
            rawText: "Quarterly architecture review notes covering caching options A vs B.",
            sourceName: "Notion"
        )

        let analysis = DigestAnalysis(
            title: "Verify Redis Failover in eu-west-1",
            priority: .actToday,
            tldr: "Redis failed over in eu-west-1 and needs manual verification before 5pm.",
            keyPoints: [
                "Primary node switched automatically at 14:20 UTC.",
                "Confirm replica lag is zero before end of day."
            ],
            actionRequired: "Verify eu-west-1 Redis replica health before 5pm."
        )
        store.applyAnalysis(analysis, to: first.id)
        store.archive(id: second.id)

        let briefing = ExecutiveBriefing(
            generatedAt: Date(timeIntervalSince1970: 1_765_000_000),
            itemCount: 1,
            markdown: "## Act Today\n- **Verify eu-west-1 Redis failover** before 5pm.\n\n## Decisions Needed\nNothing pending here.\n\n## FYI / Skim\nNothing pending here."
        )
        store.saveBriefing(briefing)

        // Reload from disk into a fresh store instance
        let reloaded = DigestStore(storageURL: storageURL)
        #expect(reloaded.items.count == 2)
        #expect(reloaded.activeItems.count == 1)
        #expect(reloaded.archivedItems.count == 1)

        let reloadedFirst = try #require(reloaded.item(withID: first.id))
        #expect(reloadedFirst.title == "Verify Redis Failover in eu-west-1")
        #expect(reloadedFirst.priority == .actToday)
        #expect(reloadedFirst.status == .ready)
        #expect(reloadedFirst.keyPoints.count == 2)
        #expect(reloadedFirst.actionRequired == "Verify eu-west-1 Redis replica health before 5pm.")
        #expect(reloadedFirst.isArchived == false)

        let reloadedSecond = try #require(reloaded.item(withID: second.id))
        #expect(reloadedSecond.isArchived == true)

        #expect(reloaded.latestBriefing == briefing)

        reloaded.clearArchived()
        let afterClear = DigestStore(storageURL: storageURL)
        #expect(afterClear.items.count == 1)
        #expect(afterClear.archivedItems.isEmpty)
    }

    @Test("DigestEngine.parseAnalysisJSON parses clean JSON, fenced JSON, think blocks, and priority variants")
    func parseAnalysisJSONResilience() throws {
        // 1. Clean JSON
        let cleanJSON = """
        {
          "title": "Ship Billing Migration",
          "priority": "actToday",
          "tldr": "Billing v2 migration must finish before midnight UTC.",
          "keyPoints": ["Webhook secret rotated", "Zero downtime window approved"],
          "actionRequired": "Run final dry-run and flip feature flag"
        }
        """
        let clean = try DigestEngine.parseAnalysisJSON(cleanJSON)
        #expect(clean.title == "Ship Billing Migration")
        #expect(clean.priority == .actToday)
        #expect(clean.tldr == "Billing v2 migration must finish before midnight UTC.")
        #expect(clean.keyPoints == ["Webhook secret rotated", "Zero downtime window approved"])
        #expect(clean.actionRequired == "Run final dry-run and flip feature flag")

        // 2. Markdown fenced JSON with loose priority
        let fencedJSON = """
        Sure! Here is the structured summary:
        ```json
        {
          "title": "Choose Vector DB Vendor",
          "priority": "Decisions Needed",
          "tldr": "Team needs to pick between Qdrant and pgvector by Friday.",
          "keyPoints": ["pgvector keeps infra simpler", "Qdrant gives 2x recall at 10M vectors"],
          "actionRequired": "Approve preferred vendor in RFC"
        }
        ```
        """
        let fenced = try DigestEngine.parseAnalysisJSON(fencedJSON)
        #expect(fenced.title == "Choose Vector DB Vendor")
        #expect(fenced.priority == .decide)
        #expect(fenced.keyPoints.count == 2)
        #expect(fenced.actionRequired == "Approve preferred vendor in RFC")

        // 3. <think> prefix + snake_case keys + "none" action + priority normalization
        let withThink = """
        <think>
        Let me classify this carefully. It looks purely informational, so priority = "FYI / Skim".
        </think>
        {
          "title": "Q4 Latency Benchmark Notes",
          "priority": "ACT_TODAY",
          "tl_dr": "p99 dropped 38% after switching to local inference.",
          "key_points": ["TTFT fell from 420ms to 190ms", "Zero API spend"],
          "action_required": "none"
        }
        """
        let parsedThink = try DigestEngine.parseAnalysisJSON(withThink)
        #expect(parsedThink.title == "Q4 Latency Benchmark Notes")
        #expect(parsedThink.priority == .actToday)
        #expect(parsedThink.tldr == "p99 dropped 38% after switching to local inference.")
        #expect(parsedThink.keyPoints == ["TTFT fell from 420ms to 190ms", "Zero API spend"])
        #expect(parsedThink.actionRequired == nil)

        // 4. Priority normalization edge cases
        #expect(DigestPriority.normalized(from: "actToday") == .actToday)
        #expect(DigestPriority.normalized(from: "act_today") == .actToday)
        #expect(DigestPriority.normalized(from: "Act Today") == .actToday)
        #expect(DigestPriority.normalized(from: "decide") == .decide)
        #expect(DigestPriority.normalized(from: "Decision") == .decide)
        #expect(DigestPriority.normalized(from: "fyi") == .fyi)
        #expect(DigestPriority.normalized(from: "skim") == .fyi)
        #expect(DigestPriority.normalized(from: "unknown-value") == .fyi)

        // 5. Invalid payload throws
        #expect(throws: DigestEngineError.self) {
            _ = try DigestEngine.parseAnalysisJSON("<think>oops</think> Not valid JSON at all.")
        }
    }

    @Test("DigestPreferences & DigestConfigStore obey minibox.digest.* namespace and persist multi-provider AI profiles")
    @MainActor
    func configStoreMultiProviderPersistence() throws {
        #expect(DigestPreferences.aiProfileKey.hasPrefix("minibox.digest."))
        #expect(DigestPreferences.endpointURLKey.hasPrefix("minibox.digest."))
        #expect(DigestPreferences.autoProcessKey.hasPrefix("minibox.digest."))

        let suiteName = "com.tiago.minibox.digest.config.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Default Splash local profile
        let store = DigestConfigStore(defaults: defaults)
        #expect(store.aiProfile.backend == .splashLocal)
        #expect(store.aiProfile.model == "auto")
        #expect(store.aiProfile.effort == .low)
        #expect(store.autoProcess == true)

        // Switch to OpenAI API
        store.aiProfile = MiniBoxAIProfile(
            backend: .openAI,
            model: "gpt-4.1-mini",
            effort: .medium,
            apiKey: "sk-test-openai"
        )
        store.autoProcess = false

        let reloadedOpenAI = DigestConfigStore(defaults: defaults)
        #expect(reloadedOpenAI.aiProfile.backend == .openAI)
        #expect(reloadedOpenAI.aiProfile.model == "gpt-4.1-mini")
        #expect(reloadedOpenAI.aiProfile.effort == .medium)
        #expect(reloadedOpenAI.aiProfile.apiKey == "sk-test-openai")
        #expect(reloadedOpenAI.autoProcess == false)

        // Switch to Anthropic API
        reloadedOpenAI.aiProfile = MiniBoxAIProfile(
            backend: .anthropic,
            model: "claude-sonnet-4-5",
            effort: .high
        )

        let reloadedAnthropic = DigestConfigStore(defaults: defaults)
        #expect(reloadedAnthropic.aiProfile.backend == .anthropic)
        #expect(reloadedAnthropic.aiProfile.model == "claude-sonnet-4-5")
        #expect(reloadedAnthropic.aiProfile.effort == .high)

        // Switch back to Splash with custom endpoint (verifies backwards-compatible endpointURLKey sync)
        reloadedAnthropic.aiProfile = MiniBoxAIProfile(
            backend: .splashLocal,
            model: "auto",
            effort: .low,
            endpointURL: "http://127.0.0.1:9000/v1"
        )
        #expect(DigestPreferences.endpointURL(in: defaults) == "http://127.0.0.1:9000/v1")
    }

    @Test("DigestMiniApp registers digest_enqueue & digest_list MCP tools and Command Palette provider")
    @MainActor
    func mcpToolsAndCommandSearchRegistration() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-digest-mcp-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("digest-queue.json", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suiteName = "com.tiago.minibox.digest.mcp.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = DigestStore(storageURL: storageURL)
        let config = DigestConfigStore(defaults: defaults)
        config.autoProcess = false

        let app = DigestMiniApp(store: store, config: config)
        _ = app // retain during test

        // Verify MCP tool registration
        let enqueueTool = try #require(MiniBoxMCPRegistry.shared.tool(named: DigestMiniApp.mcpEnqueueToolName))
        let listTool = try #require(MiniBoxMCPRegistry.shared.tool(named: DigestMiniApp.mcpListToolName))
        #expect(enqueueTool.ownerAppID == "digest")
        #expect(listTool.ownerAppID == "digest")

        // Invoke digest_enqueue via MiniBoxMCPRegistry
        let enqueueResult = try #require(await MiniBoxMCPRegistry.shared.invoke(
            name: DigestMiniApp.mcpEnqueueToolName,
            arguments: [
                "text": "Urgent RFC: Rotate signing keys before Friday 18:00 UTC.",
                "source": "Claude Code",
                "auto_process": false
            ]
        ))
        #expect(enqueueResult.isError == false)
        #expect(store.activeItems.count == 1)

        // Apply analysis & briefing so digest_list returns rich structured data
        let itemID = try #require(store.activeItems.first?.id)
        store.applyAnalysis(
            DigestAnalysis(
                title: "Rotate Signing Keys Before Friday",
                priority: .actToday,
                tldr: "Rotate production signing keys before Friday 18:00 UTC.",
                keyPoints: ["Zero-downtime dual-key window"],
                actionRequired: "Execute key rotation runbook"
            ),
            to: itemID
        )
        store.saveBriefing(
            ExecutiveBriefing(
                itemCount: 1,
                markdown: "## Act Today\n- **Rotate Signing Keys** before Friday."
            )
        )

        // Invoke digest_list filtered by priority
        let listResult = try #require(await MiniBoxMCPRegistry.shared.invoke(
            name: DigestMiniApp.mcpListToolName,
            arguments: [
                "priority": "actToday",
                "limit": 10
            ]
        ))
        #expect(listResult.isError == false)
        #expect(listResult.text.contains("Rotate Signing Keys Before Friday"))
        #expect(listResult.text.contains("latestBriefing"))

        // Verify Command Palette search provider returns matching item & quick actions
        let itemMatches = MiniBoxCommandSearch.shared.search(query: "Signing Keys", category: .digest)
        #expect(itemMatches.contains(where: { $0.title == "Rotate Signing Keys Before Friday" }))

        let actionMatches = MiniBoxCommandSearch.shared.search(query: "Executive Briefing", category: .action)
        #expect(actionMatches.contains(where: { $0.title == "Generate Executive Briefing" }))
    }
}
