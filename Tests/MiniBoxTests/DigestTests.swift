import Foundation
import MiniBoxCore
import PrismTool
import Testing

@Suite("Unified Prism Digest Queue Tests")
struct DigestTests {

    @Test("Unified PrismMiniApp exposes silent Digest drop (⌘⇧D), briefing action, and MiniBoxHandoff wiring")
    @MainActor
    func contractValidation() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-prism-digest-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("digest-queue.json", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let previousHandler = MiniBoxHandoff.shared.onTextForDigest
        defer { MiniBoxHandoff.shared.onTextForDigest = previousHandler }

        let store = DigestStore(storageURL: storageURL)
        let app = PrismMiniApp(digestStore: store)
        let violations = MiniAppContractValidator.validate([app])
        #expect(violations.isEmpty, "Violations: \(violations)")
        #expect(app.supportsStandaloneWindow == false)

        let dropShortcut = try #require(app.additionalShortcuts.first(where: { $0.id == PrismMiniApp.digestDropActionID }))
        #expect(dropShortcut.defaultHotkey?.displayString == "⇧⌘D")
        #expect(app.additionalShortcuts.contains(where: { $0.id == PrismMiniApp.digestBriefingActionID }))
        #expect(MiniBoxHandoff.shared.canQueueDigest == true)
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

    @Test("DigestPreferences keys follow minibox.digest.* namespace and persist cleanly")
    func preferencesNamespaceAndPersistence() throws {
        #expect(DigestPreferences.endpointURLKey.hasPrefix("minibox.digest."))
        #expect(DigestPreferences.autoProcessKey.hasPrefix("minibox.digest."))

        let suiteName = "com.tiago.minibox.digest.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        DigestPreferences.registerDefaults(in: defaults)
        #expect(DigestPreferences.endpointURL(in: defaults) == DigestPreferences.defaultEndpointURL)
        #expect(DigestPreferences.autoProcess(in: defaults) == true)

        DigestPreferences.setEndpointURL("http://127.0.0.1:9000/v1", in: defaults)
        DigestPreferences.setAutoProcess(false, in: defaults)

        #expect(DigestPreferences.endpointURL(in: defaults) == "http://127.0.0.1:9000/v1")
        #expect(DigestPreferences.autoProcess(in: defaults) == false)
    }
}
