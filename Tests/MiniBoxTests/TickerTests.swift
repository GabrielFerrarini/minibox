import Carbon.HIToolbox
import Foundation
import MiniBoxCore
import Testing
import TickerTool

@Suite("Ticker HUD & MCP Board Tests")
struct TickerTests {

    @Test("TickerMiniApp satisfies MiniBox contract invariants and metadata")
    @MainActor
    func contractValidation() throws {
        let suiteName = "com.tiago.minibox.ticker.contract.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-ticker-contract-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let app = TickerMiniApp(
            store: TickerStore(storageURL: tempURL),
            config: TickerConfigStore(defaults: defaults),
            startServerAutomatically: false
        )
        let violations = MiniAppContractValidator.validate([app])
        #expect(violations.isEmpty, "Violations: \(violations)")

        #expect(app.id == "ticker")
        #expect(app.name == "Ticker")
        #expect(app.symbolName == "dot.radiowaves.left.and.right")
        #expect(app.category == .productivity)
        #expect(app.supportsStandaloneWindow == false)
        #expect(app.defaultHotkey == HotkeyDescriptor(
            keyCode: UInt32(kVK_ANSI_T),
            carbonModifiers: UInt32(cmdKey | shiftKey)
        ))
        #expect(app.additionalShortcuts.contains(where: { $0.id == TickerMiniApp.quickPostActionID }))
        #expect(app.makeMainView() != nil)
        #expect(app.makeSettingsView() != nil)
    }

    @Test("TickerStore persists items, orders pinned/breaking first, and prunes expired entries")
    @MainActor
    func storePersistenceOrderingAndExpiry() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-ticker-store-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = TickerStore(storageURL: tempURL)
        let normal = try #require(store.post(text: "Normal update", source: "CI", priority: .normal))
        let breaking = try #require(store.post(text: "Breaking deploy alert", source: "Ops", priority: .breaking))
        let pinned = try #require(store.post(text: "Pinned daily focus", source: "Tiago", priority: .normal, pinned: true))

        #expect(store.activeItems.map(\.id) == [pinned.id, breaking.id, normal.id])

        // Reload from disk into a fresh store
        let reloaded = TickerStore(storageURL: tempURL)
        #expect(reloaded.activeItems.count == 3)
        #expect(reloaded.activeItems.first?.id == pinned.id)
        #expect(reloaded.activeItems[1].priority == .breaking)

        // Clear keeping pinned preserves only pinned item
        let removed = reloaded.clear(keepPinned: true)
        #expect(removed == 2)
        #expect(reloaded.activeItems.count == 1)
        #expect(reloaded.activeItems.first?.id == pinned.id)
    }

    @Test("TickerMCPHandler handles JSON-RPC 2.0 MCP initialize, tools/list, and tools/call lifecycle")
    @MainActor
    func mcpJSONRPCLifecycle() throws {
        let suiteName = "com.tiago.minibox.ticker.mcp.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-ticker-mcp-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let config = TickerConfigStore(defaults: defaults)
        let store = TickerStore(storageURL: tempURL)
        var hudVisibleUpdates: [Bool] = []
        let handler = TickerMCPHandler(
            store: store,
            config: config,
            onSetHUDVisible: { hudVisibleUpdates.append($0) }
        )

        // 1. initialize
        let initReq = try makeJSONRequest(method: "POST", path: "/mcp", body: [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": ["protocolVersion": "2025-03-26", "clientInfo": ["name": "test-agent"]]
        ])
        let initResp = handler.handle(initReq)
        #expect(initResp.statusCode == 200)
        let initJSON = try #require(JSONSerialization.jsonObject(with: initResp.body) as? [String: Any])
        let initResult = try #require(initJSON["result"] as? [String: Any])
        #expect(initResult["protocolVersion"] as? String == "2025-03-26")

        // 2. tools/list
        let listReq = try makeJSONRequest(method: "POST", path: "/mcp", body: [
            "jsonrpc": "2.0",
            "id": 2,
            "method": "tools/list"
        ])
        let listResp = handler.handle(listReq)
        let listJSON = try #require(JSONSerialization.jsonObject(with: listResp.body) as? [String: Any])
        let listResult = try #require(listJSON["result"] as? [String: Any])
        let tools = try #require(listResult["tools"] as? [[String: Any]])
        let toolNames = Set(tools.compactMap { $0["name"] as? String })
        #expect(toolNames.contains("ticker_post"))
        #expect(toolNames.contains("ticker_list"))
        #expect(toolNames.contains("ticker_dismiss"))
        #expect(toolNames.contains("ticker_clear"))
        #expect(toolNames.contains("ticker_set_visible"))
        #expect(toolNames.contains("ticker_status"))

        // 3. tools/call -> ticker_post
        let postReq = try makeJSONRequest(method: "POST", path: "/mcp", body: [
            "jsonrpc": "2.0",
            "id": 3,
            "method": "tools/call",
            "params": [
                "name": "ticker_post",
                "arguments": [
                    "text": "PR #42 merged cleanly — staging deploy live",
                    "source": "Claude Code",
                    "priority": "breaking",
                    "url": "https://github.com/tyagow/minibox"
                ]
            ]
        ])
        let postResp = handler.handle(postReq)
        #expect(postResp.statusCode == 200)
        #expect(store.activeItems.count == 1)
        #expect(store.activeItems.first?.source == "Claude Code")
        #expect(store.activeItems.first?.priority == .breaking)
        #expect(hudVisibleUpdates == [true])

        // 4. tools/call -> ticker_dismiss
        let itemID = try #require(store.activeItems.first?.id.uuidString)
        let dismissReq = try makeJSONRequest(method: "POST", path: "/mcp", body: [
            "jsonrpc": "2.0",
            "id": 4,
            "method": "tools/call",
            "params": [
                "name": "ticker_dismiss",
                "arguments": ["id": itemID]
            ]
        ])
        let dismissResp = handler.handle(dismissReq)
        #expect(dismissResp.statusCode == 200)
        #expect(store.activeItems.isEmpty)
    }

    @Test("TickerMCPHandler enforces Bearer token authentication when enabled and serves REST endpoints")
    @MainActor
    func bearerAuthAndRESTEndpoints() throws {
        let suiteName = "com.tiago.minibox.ticker.auth.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("minibox-ticker-auth-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let config = TickerConfigStore(defaults: defaults)
        config.requireAuthToken = true
        let token = config.authToken
        #expect(token.hasPrefix("mbt_"))

        let store = TickerStore(storageURL: tempURL)
        let handler = TickerMCPHandler(store: store, config: config)

        // Health endpoint stays accessible without auth
        let healthResp = handler.handle(TickerHTTPRequest(method: "GET", path: "/health"))
        #expect(healthResp.statusCode == 200)

        // Unauthenticated POST is rejected with 401
        let unauthReq = try makeJSONRequest(method: "POST", path: "/api/items", body: [
            "text": "Should be blocked"
        ])
        #expect(handler.handle(unauthReq).statusCode == 401)
        #expect(store.activeItems.isEmpty)

        // Authenticated POST succeeds with 201
        let authReq = try makeJSONRequest(
            method: "POST",
            path: "/api/items",
            headers: ["Authorization": "Bearer \(token)"],
            body: ["text": "External agent alert", "source": "Midas", "priority": "urgent"]
        )
        let authResp = handler.handle(authReq)
        #expect(authResp.statusCode == 201)
        #expect(store.activeItems.count == 1)
        #expect(store.activeItems.first?.source == "Midas")
        #expect(store.activeItems.first?.priority == .urgent)
    }

    @Test("TickerMCPServer.tryParseHTTPRequest parses raw HTTP/1.1 POST payloads accurately")
    func httpRequestParsing() throws {
        let jsonBody = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#
        let raw = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:4789\r\nContent-Type: application/json\r\nContent-Length: \(jsonBody.utf8.count)\r\n\r\n\(jsonBody)"
        let parsed = try #require(TickerMCPServer.tryParseHTTPRequest(from: Data(raw.utf8)))
        #expect(parsed.method == "POST")
        #expect(parsed.path == "/mcp")
        #expect(parsed.headers["content-type"] == "application/json")
        #expect(String(data: parsed.body, encoding: .utf8) == jsonBody)

        // Incomplete body returns nil until remaining bytes arrive
        let partial = "POST /mcp HTTP/1.1\r\nContent-Length: 50\r\n\r\n{\"short\":true}"
        #expect(TickerMCPServer.tryParseHTTPRequest(from: Data(partial.utf8)) == nil)
    }

    private func makeJSONRequest(
        method: String,
        path: String,
        headers: [String: String] = [:],
        body: [String: Any]
    ) throws -> TickerHTTPRequest {
        let data = try JSONSerialization.data(withJSONObject: body)
        var allHeaders = headers
        allHeaders["Content-Type"] = "application/json"
        return TickerHTTPRequest(method: method, path: path, headers: allHeaders, body: data)
    }
}
