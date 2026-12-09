import Foundation
import MiniBoxCore

public struct TickerHTTPRequest: Sendable {
    public let method: String
    public let path: String
    public let headers: [String: String]
    public let body: Data

    public init(method: String, path: String, headers: [String: String] = [:], body: Data = Data()) {
        self.method = method.uppercased()
        self.path = path
        var lowerHeaders: [String: String] = [:]
        for (k, v) in headers {
            lowerHeaders[k.lowercased()] = v
        }
        self.headers = lowerHeaders
        self.body = body
    }
}

public struct TickerHTTPResponse: Sendable {
    public let statusCode: Int
    public let statusText: String
    public let contentType: String
    public let body: Data
    public let extraHeaders: [String: String]

    public init(
        statusCode: Int,
        statusText: String,
        contentType: String = "application/json; charset=utf-8",
        body: Data = Data(),
        extraHeaders: [String: String] = [:]
    ) {
        self.statusCode = statusCode
        self.statusText = statusText
        self.contentType = contentType
        self.body = body
        self.extraHeaders = extraHeaders
    }

    public static func json(_ object: Any, statusCode: Int = 200, statusText: String = "OK") -> TickerHTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        return TickerHTTPResponse(statusCode: statusCode, statusText: statusText, body: data)
    }

    public static func text(_ string: String, statusCode: Int = 200, statusText: String = "OK") -> TickerHTTPResponse {
        TickerHTTPResponse(
            statusCode: statusCode,
            statusText: statusText,
            contentType: "text/plain; charset=utf-8",
            body: Data(string.utf8)
        )
    }

    public func serializedHTTP() -> Data {
        var lines = [
            "HTTP/1.1 \(statusCode) \(statusText)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Access-Control-Allow-Origin: *",
            "Access-Control-Allow-Methods: GET, POST, PATCH, DELETE, OPTIONS",
            "Access-Control-Allow-Headers: Content-Type, Authorization, Mcp-Session-Id, MCP-Protocol-Version",
            "MCP-Protocol-Version: 2025-03-26",
            "Connection: close"
        ]
        for (k, v) in extraHeaders {
            lines.append("\(k): \(v)")
        }
        let headerBlock = lines.joined(separator: "\r\n") + "\r\n\r\n"
        var out = Data(headerBlock.utf8)
        out.append(body)
        return out
    }
}

/// Pure, unit-testable router for the Unified MiniBox MCP Hub (Streamable HTTP JSON-RPC 2.0 at `/mcp`)
/// and convenience REST endpoints (`/health`, `/api/v1/instructions`, `/api/items`, `/api/channels`, `/api/feeds`).
@MainActor
public final class TickerMCPHandler {
    public static let protocolVersion = "2025-03-26"
    public static let serverName = "minibox-mcp-hub"
    public static let serverVersion = "3.0.0"

    private let store: TickerStore
    private let config: TickerConfigStore
    private let onSetHUDVisible: (@MainActor (Bool) -> Void)?
    private let onIncomingItem: (@MainActor (TickerItem) -> Void)?

    public init(
        store: TickerStore,
        config: TickerConfigStore,
        onSetHUDVisible: (@MainActor (Bool) -> Void)? = nil,
        onIncomingItem: (@MainActor (TickerItem) -> Void)? = nil
    ) {
        self.store = store
        self.config = config
        self.onSetHUDVisible = onSetHUDVisible
        self.onIncomingItem = onIncomingItem
    }

    public func handle(_ request: TickerHTTPRequest) -> TickerHTTPResponse {
        if let early = preflightAndAuthCheck(request) {
            return early
        }

        let cleanPath = request.path.split(separator: "?").first.map(String.init) ?? request.path

        // Streamable HTTP MCP Endpoint (synchronous path for native tools)
        if cleanPath == "/mcp" {
            if request.method == "POST" {
                return handleMCPJSONRPCSync(body: request.body)
            }
            if request.method == "GET" {
                return mcpDiscoveryResponse()
            }
            return .json(["error": "Method not allowed"], statusCode: 405, statusText: "Method Not Allowed")
        }

        return routeREST(request, cleanPath: cleanPath)
    }

    /// Async entry point used by `TickerMCPServer` and tests to invoke both native `ticker_*` tools
    /// AND cross-app async tools registered in `MiniBoxMCPRegistry.shared`.
    public func handleAsync(_ request: TickerHTTPRequest) async -> TickerHTTPResponse {
        if let early = preflightAndAuthCheck(request) {
            return early
        }

        let cleanPath = request.path.split(separator: "?").first.map(String.init) ?? request.path

        if cleanPath == "/mcp" {
            if request.method == "POST" {
                return await handleMCPJSONRPCAsync(body: request.body)
            }
            if request.method == "GET" {
                return mcpDiscoveryResponse()
            }
            return .json(["error": "Method not allowed"], statusCode: 405, statusText: "Method Not Allowed")
        }

        return routeREST(request, cleanPath: cleanPath)
    }

    private func preflightAndAuthCheck(_ request: TickerHTTPRequest) -> TickerHTTPResponse? {
        // CORS preflight
        if request.method == "OPTIONS" {
            return TickerHTTPResponse(statusCode: 204, statusText: "No Content")
        }

        let cleanPath = request.path.split(separator: "?").first.map(String.init) ?? request.path

        // Public health check (does not expose board contents)
        if request.method == "GET" && (cleanPath == "/health" || cleanPath == "/") {
            return .json([
                "ok": true,
                "service": Self.serverName,
                "version": Self.serverVersion,
                "mcp_endpoint": "/mcp",
                "rest_endpoint": "/api/items",
                "instructions_endpoint": "/api/v1/instructions",
                "hud_visible": config.isHUDVisible,
                "active_items": store.activeItems.count,
                "tool_count": allToolDefinitions().count
            ])
        }

        // Optional Bearer authentication gate
        if config.requireAuthToken {
            let expected = config.authToken.trimmingCharacters(in: .whitespacesAndNewlines)
            if !expected.isEmpty {
                let authHeader = request.headers["authorization"] ?? ""
                let provided = authHeader.hasPrefix("Bearer ")
                    ? String(authHeader.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
                    : ""
                if provided != expected {
                    return .json(
                        ["error": "Unauthorized — provide Authorization: Bearer <token>"],
                        statusCode: 401,
                        statusText: "Unauthorized"
                    )
                }
            }
        }

        return nil
    }

    private func mcpDiscoveryResponse() -> TickerHTTPResponse {
        .json([
            "service": Self.serverName,
            "version": Self.serverVersion,
            "protocolVersion": Self.protocolVersion,
            "transport": "streamable-http",
            "tool_count": allToolDefinitions().count,
            "instructions_endpoint": "/api/v1/instructions",
            "hint": "Send JSON-RPC 2.0 POST requests (initialize, tools/list, tools/call) to /mcp"
        ])
    }

    private func routeREST(_ request: TickerHTTPRequest, cleanPath: String) -> TickerHTTPResponse {
        // REST API: /api/v1/instructions
        if cleanPath == "/api/v1/instructions" {
            if request.method == "GET" {
                return handleRESTGetInstructions(request)
            }
            return .json(["error": "Method not allowed"], statusCode: 405, statusText: "Method Not Allowed")
        }

        // REST API: /api/items
        if cleanPath == "/api/items" {
            switch request.method {
            case "GET":
                let list = store.activeItems.map { $0.toDictionary() }
                return .json(["items": list, "count": list.count, "hud_visible": config.isHUDVisible])

            case "POST":
                return handleRESTPostItem(body: request.body)

            case "DELETE":
                let removed = store.clear(keepPinned: false)
                return .json(["ok": true, "removed": removed])

            default:
                return .json(["error": "Method not allowed"], statusCode: 405, statusText: "Method Not Allowed")
            }
        }

        // REST API: /api/items/<id>
        if cleanPath.hasPrefix("/api/items/") {
            let rawID = String(cleanPath.dropFirst("/api/items/".count))
            switch request.method {
            case "PATCH":
                return handleRESTPatchItem(rawID: rawID, body: request.body)

            case "DELETE":
                guard let uuid = UUID(uuidString: rawID) else {
                    return .json(["error": "Invalid item UUID"], statusCode: 400, statusText: "Bad Request")
                }
                let removed = store.dismiss(id: uuid)
                if removed {
                    return .json(["ok": true, "dismissed_id": uuid.uuidString])
                }
                return .json(["error": "Item not found"], statusCode: 404, statusText: "Not Found")

            default:
                return .json(["error": "Method not allowed"], statusCode: 405, statusText: "Method Not Allowed")
            }
        }

        // REST API: /api/channels
        if cleanPath == "/api/channels" {
            if request.method == "GET" {
                return .json([
                    "channels": channelsPayload(),
                    "muted_channels": Array(config.mutedChannels).sorted()
                ])
            }
            return .json(["error": "Method not allowed"], statusCode: 405, statusText: "Method Not Allowed")
        }

        // REST API: /api/feeds
        if cleanPath == "/api/feeds" {
            switch request.method {
            case "GET":
                let list = store.feeds.map { $0.toDictionary() }
                return .json(["feeds": list, "count": list.count])

            case "POST":
                return handleRESTAddFeed(body: request.body)

            default:
                return .json(["error": "Method not allowed"], statusCode: 405, statusText: "Method Not Allowed")
            }
        }

        // REST API: /api/feeds/<id>
        if cleanPath.hasPrefix("/api/feeds/") {
            if request.method == "DELETE" {
                let rawID = String(cleanPath.dropFirst("/api/feeds/".count))
                guard let uuid = UUID(uuidString: rawID) else {
                    return .json(["error": "Invalid feed UUID"], statusCode: 400, statusText: "Bad Request")
                }
                let removed = store.removeFeed(id: uuid)
                if removed {
                    return .json(["ok": true, "removed_id": uuid.uuidString, "count": store.feeds.count])
                }
                return .json(["error": "Feed not found"], statusCode: 404, statusText: "Not Found")
            }
            return .json(["error": "Method not allowed"], statusCode: 405, statusText: "Method Not Allowed")
        }

        return .json(["error": "Not found: \(cleanPath)"], statusCode: 404, statusText: "Not Found")
    }

    // MARK: - MCP JSON-RPC 2.0 Dispatch

    private func handleMCPJSONRPCSync(body: Data) -> TickerHTTPResponse {
        switch parseMCPRequest(body: body) {
        case .immediate(let response):
            return response
        case .toolCall(let rpcID, let toolName, let args):
            if let toolResult = executeNativeTool(name: toolName, arguments: args) {
                return .json(jsonRPCResult(id: rpcID, result: toolResult))
            }
            if MiniBoxMCPRegistry.shared.tool(named: toolName) != nil {
                let msg = "Tool '\(toolName)' requires async dispatch (use handleAsync or live HTTP /mcp)."
                config.recordMCPActivity(toolName: toolName, summary: msg, isError: true)
                return .json(jsonRPCResult(id: rpcID, result: mcpToolResponse(text: msg, isError: true)))
            }
            config.recordMCPActivity(toolName: toolName, summary: "Unknown tool", isError: true)
            return .json(jsonRPCResult(id: rpcID, result: mcpToolResponse(text: "Unknown tool: \(toolName)", isError: true)))
        }
    }

    private func handleMCPJSONRPCAsync(body: Data) async -> TickerHTTPResponse {
        switch parseMCPRequest(body: body) {
        case .immediate(let response):
            return response
        case .toolCall(let rpcID, let toolName, let args):
            if let nativeResult = executeNativeTool(name: toolName, arguments: args) {
                return .json(jsonRPCResult(id: rpcID, result: nativeResult))
            }
            if let bridged = await MiniBoxMCPRegistry.shared.invoke(name: toolName, arguments: args) {
                let summary = summarizeBridgeResult(toolName: toolName, args: args, resultText: bridged.text, isError: bridged.isError)
                config.recordMCPActivity(toolName: toolName, summary: summary, isError: bridged.isError)
                return .json(jsonRPCResult(id: rpcID, result: mcpToolResponse(text: bridged.text, isError: bridged.isError)))
            }
            config.recordMCPActivity(toolName: toolName, summary: "Unknown tool", isError: true)
            return .json(jsonRPCResult(id: rpcID, result: mcpToolResponse(text: "Unknown tool: \(toolName)", isError: true)))
        }
    }

    private enum ParsedMCPDispatch {
        case immediate(TickerHTTPResponse)
        case toolCall(rpcID: Any, toolName: String, arguments: [String: Any])
    }

    private func parseMCPRequest(body: Data) -> ParsedMCPDispatch {
        guard !body.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let method = json["method"] as? String else {
            return .immediate(.json(
                jsonRPCError(id: NSNull(), code: -32700, message: "Parse error: expected JSON-RPC 2.0 object"),
                statusCode: 400,
                statusText: "Bad Request"
            ))
        }

        let id = json["id"]
        let params = json["params"] as? [String: Any] ?? [:]

        // JSON-RPC notifications have no `id`
        if id == nil || method.hasPrefix("notifications/") {
            return .immediate(TickerHTTPResponse(statusCode: 202, statusText: "Accepted"))
        }

        let rpcID = id ?? NSNull()

        switch method {
        case "initialize":
            let requestedVersion = params["protocolVersion"] as? String ?? Self.protocolVersion
            let negotiatedVersion = ["2025-03-26", "2024-11-05"].contains(requestedVersion)
                ? requestedVersion
                : Self.protocolVersion
            let ins = config.agentInstructions
            let liveInstructions = """
            MiniBox MCP Hub serves the live macOS desktop Ticker HUD and bridges all enabled MiniBox mini-apps. \
            Call `minibox_agent_instructions` first to read the user's complete standing rules and tool catalog. \
            Standing focus: \(ins.topicsOfInterest). \
            Urgency policy: \(ins.urgentCriteria). \
            Preferred channels: \(ins.preferredChannels).
            """
            let result: [String: Any] = [
                "protocolVersion": negotiatedVersion,
                "capabilities": [
                    "tools": ["listChanged": true]
                ],
                "serverInfo": [
                    "name": Self.serverName,
                    "version": Self.serverVersion
                ],
                "instructions": liveInstructions
            ]
            return .immediate(.json(jsonRPCResult(id: rpcID, result: result)))

        case "ping":
            return .immediate(.json(jsonRPCResult(id: rpcID, result: [:])))

        case "tools/list":
            return .immediate(.json(jsonRPCResult(id: rpcID, result: ["tools": allToolDefinitions()])))

        case "tools/call":
            guard let toolName = params["name"] as? String else {
                return .immediate(.json(jsonRPCError(id: rpcID, code: -32602, message: "Missing required param: name")))
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            return .toolCall(rpcID: rpcID, toolName: toolName, arguments: args)

        default:
            return .immediate(.json(jsonRPCError(id: rpcID, code: -32601, message: "Method not found: \(method)")))
        }
    }

    public func allToolDefinitions() -> [[String: Any]] {
        var defs = Self.toolDefinitions
        var seen = Set(defs.compactMap { $0["name"] as? String })
        for tool in MiniBoxMCPRegistry.shared.tools {
            guard seen.insert(tool.name).inserted else { continue }
            defs.append([
                "name": tool.name,
                "description": tool.description,
                "inputSchema": tool.parsedInputSchema()
            ])
        }
        return defs
    }

    // MARK: - Native MCP Tool Execution

    private func executeNativeTool(name: String, arguments: [String: Any]) -> [String: Any]? {
        let response: [String: Any]
        let activitySummary: String

        switch name {
        case "minibox_agent_instructions":
            let format = ((arguments["format"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? "json"
            let snapshot = TickerInstructionPackSnapshot(
                config: config,
                extraMCPTools: MiniBoxMCPRegistry.shared.tools
            )
            if format == "markdown" || format == "md" || format == "text" {
                let md = TickerInstructionPackBuilder.claudeMarkdownSnippet(snapshot: snapshot)
                response = mcpToolResponse(text: md, isError: false)
                activitySummary = "Served standing instructions (markdown)"
            } else {
                let json = TickerInstructionPackBuilder.mcpInstructionsJSON(snapshot: snapshot)
                response = mcpToolResponse(text: json, isError: false)
                activitySummary = "Served standing instructions (json, \(TickerInstructionPackBuilder.allToolSummaries(extraTools: snapshot.extraTools).count) tools)"
            }

        case "ticker_post":
            guard let rawText = arguments["text"] as? String,
                  !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                response = mcpToolResponse(text: "Error: 'text' is required and cannot be empty.", isError: true)
                config.recordMCPActivity(toolName: name, summary: "Missing required 'text'", isError: true)
                return response
            }
            let details = arguments["details"] as? String
            let source = (arguments["source"] as? String) ?? "MCP Agent"
            let channel = (arguments["channel"] as? String) ?? "general"
            let category = arguments["category"] as? String
            let priority = TickerPriority.normalized(from: arguments["priority"] as? String)
            let url = arguments["url"] as? String
            let dedupeKey = arguments["dedupe_key"] as? String
            let symbol = arguments["symbol"] as? String
            let ttlMinutes = intValue(arguments["ttl_minutes"])
            let pinned = (arguments["pinned"] as? Bool) ?? false

            guard let outcome = store.postWithOutcome(
                text: rawText,
                details: details,
                source: source,
                channel: channel,
                category: category,
                priority: priority,
                urlString: url,
                dedupeKey: dedupeKey,
                symbolName: symbol,
                ttlMinutes: ttlMinutes,
                pinned: pinned
            ) else {
                response = mcpToolResponse(text: "Error: could not create ticker item.", isError: true)
                config.recordMCPActivity(toolName: name, summary: "Failed to post item", isError: true)
                return response
            }

            if config.autoShowOnIncoming {
                onSetHUDVisible?(true)
            }
            onIncomingItem?(outcome.item)

            response = mcpToolJSONResponse([
                "posted": true,
                "updated": outcome.wasUpdated,
                "item": outcome.item.toDictionary(),
                "active_count": store.activeItems.count,
                "hud_visible": config.isHUDVisible
            ])
            let verb = outcome.wasUpdated ? "Updated" : "Posted"
            activitySummary = "\(verb) [\(outcome.item.priority.rawValue)] #\(outcome.item.channel): \(truncatedSummary(outcome.item.text))"

        case "ticker_update":
            let rawID = (arguments["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawDedupeKey = (arguments["dedupe_key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            var parsedUUID: UUID?
            if let rawID, !rawID.isEmpty {
                guard let uuid = UUID(uuidString: rawID) else {
                    response = mcpToolResponse(text: "Error: 'id' must be a valid UUID.", isError: true)
                    config.recordMCPActivity(toolName: name, summary: "Invalid UUID", isError: true)
                    return response
                }
                parsedUUID = uuid
            }

            let dedupeKey = (rawDedupeKey?.isEmpty == false) ? rawDedupeKey : nil
            guard parsedUUID != nil || dedupeKey != nil else {
                response = mcpToolResponse(text: "Error: 'id' (UUID) or 'dedupe_key' is required.", isError: true)
                config.recordMCPActivity(toolName: name, summary: "Missing id or dedupe_key", isError: true)
                return response
            }

            let text = arguments["text"] as? String
            let details = arguments["details"] as? String
            let priority: TickerPriority? = (arguments["priority"] as? String).map {
                TickerPriority.normalized(from: $0)
            }
            let channel = arguments["channel"] as? String
            let url = arguments["url"] as? String
            let pinned = arguments["pinned"] as? Bool
            let isRead = arguments["read"] as? Bool

            guard let updated = store.updateItem(
                id: parsedUUID,
                dedupeKey: dedupeKey,
                text: text,
                details: details,
                priority: priority,
                channel: channel,
                urlString: url,
                pinned: pinned,
                isRead: isRead
            ) else {
                response = mcpToolResponse(text: "Item not found on board.", isError: true)
                config.recordMCPActivity(toolName: name, summary: "Item not found", isError: true)
                return response
            }

            response = mcpToolJSONResponse([
                "updated": true,
                "item": updated.toDictionary(),
                "active_count": store.activeItems.count
            ])
            activitySummary = "Updated: \(truncatedSummary(updated.text))"

        case "ticker_list":
            let includeExpired = (arguments["include_expired"] as? Bool) ?? false
            let sourceFilter = (arguments["source"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rawChannelFilter = (arguments["channel"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let limit = max(1, min(intValue(arguments["limit"]) ?? 30, 100))

            var candidates = includeExpired ? store.items : store.activeItems
            if let sourceFilter, !sourceFilter.isEmpty {
                candidates = candidates.filter { $0.source.lowercased() == sourceFilter }
            }
            if let rawChannelFilter, !rawChannelFilter.isEmpty {
                let normalizedChannel = TickerItem.normalizeChannel(rawChannelFilter)
                candidates = candidates.filter { $0.channel == normalizedChannel }
            }
            let slice = Array(candidates.prefix(limit))
            response = mcpToolJSONResponse([
                "count": slice.count,
                "hud_visible": config.isHUDVisible,
                "items": slice.map { $0.toDictionary() }
            ])
            activitySummary = "Returned \(slice.count) active item(s)"

        case "ticker_dismiss":
            let rawID = (arguments["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawDedupeKey = (arguments["dedupe_key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            if let rawID, !rawID.isEmpty {
                guard let uuid = UUID(uuidString: rawID) else {
                    response = mcpToolResponse(text: "Error: valid UUID 'id' is required.", isError: true)
                    config.recordMCPActivity(toolName: name, summary: "Invalid UUID", isError: true)
                    return response
                }
                let removed = store.dismiss(id: uuid)
                if !removed {
                    response = mcpToolResponse(text: "Item \(rawID) not found on board.", isError: true)
                    config.recordMCPActivity(toolName: name, summary: "Item not found", isError: true)
                    return response
                }
                response = mcpToolJSONResponse([
                    "dismissed": true,
                    "id": uuid.uuidString,
                    "active_count": store.activeItems.count
                ])
                activitySummary = "Dismissed item \(uuid.uuidString.prefix(8))"
            } else if let key = rawDedupeKey, !key.isEmpty {
                let removed = store.dismiss(dedupeKey: key)
                if !removed {
                    response = mcpToolResponse(text: "Item with dedupe_key '\(key)' not found on board.", isError: true)
                    config.recordMCPActivity(toolName: name, summary: "Key '\(key)' not found", isError: true)
                    return response
                }
                response = mcpToolJSONResponse([
                    "dismissed": true,
                    "dedupe_key": key,
                    "active_count": store.activeItems.count
                ])
                activitySummary = "Dismissed key '\(key)'"
            } else {
                response = mcpToolResponse(text: "Error: valid UUID 'id' or 'dedupe_key' is required.", isError: true)
                config.recordMCPActivity(toolName: name, summary: "Missing id or dedupe_key", isError: true)
                return response
            }

        case "ticker_clear":
            let keepPinned = (arguments["keep_pinned"] as? Bool) ?? false
            let rawChannel = (arguments["channel"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let targetChannel = (rawChannel?.isEmpty == false) ? rawChannel : nil
            let removed = store.clear(keepPinned: keepPinned, channel: targetChannel)
            var payload: [String: Any] = [
                "cleared": true,
                "removed_count": removed,
                "remaining_count": store.activeItems.count
            ]
            if let targetChannel {
                payload["channel"] = TickerItem.normalizeChannel(targetChannel)
            }
            response = mcpToolJSONResponse(payload)
            activitySummary = "Cleared \(removed) item(s)"

        case "ticker_channels":
            let action = ((arguments["action"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? "list"
            switch action {
            case "", "list":
                response = mcpToolJSONResponse([
                    "action": "list",
                    "channels": channelsPayload(),
                    "muted_channels": Array(config.mutedChannels).sorted()
                ])
                activitySummary = "Listed channels"

            case "mute", "unmute":
                guard let rawChannel = arguments["channel"] as? String,
                      !rawChannel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    response = mcpToolResponse(text: "Error: 'channel' is required for action '\(action)'.", isError: true)
                    config.recordMCPActivity(toolName: name, summary: "Missing channel", isError: true)
                    return response
                }
                let normalized = TickerItem.normalizeChannel(rawChannel)
                config.setChannelMuted(normalized, muted: action == "mute")
                response = mcpToolJSONResponse([
                    "action": action,
                    "channel": normalized,
                    "muted": config.isChannelMuted(normalized),
                    "channels": channelsPayload(),
                    "muted_channels": Array(config.mutedChannels).sorted()
                ])
                activitySummary = "\(action.capitalized) #\(normalized)"

            default:
                response = mcpToolResponse(text: "Error: unsupported action '\(action)'. Expected 'list', 'mute', or 'unmute'.", isError: true)
                config.recordMCPActivity(toolName: name, summary: "Unsupported action '\(action)'", isError: true)
                return response
            }

        case "ticker_subscribe_feed":
            let action = ((arguments["action"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? "list"
            switch action {
            case "", "list":
                response = mcpToolJSONResponse([
                    "action": "list",
                    "count": store.feeds.count,
                    "feeds": store.feeds.map { $0.toDictionary() }
                ])
                activitySummary = "Listed \(store.feeds.count) feed(s)"

            case "add":
                guard let rawName = arguments["name"] as? String,
                      !rawName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    response = mcpToolResponse(text: "Error: 'name' is required to add a feed.", isError: true)
                    config.recordMCPActivity(toolName: name, summary: "Missing feed name", isError: true)
                    return response
                }
                guard let rawURL = arguments["url"] as? String,
                      let parsedURL = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
                      let scheme = parsedURL.scheme?.lowercased(),
                      ["http", "https"].contains(scheme) else {
                    response = mcpToolResponse(text: "Error: valid http/https 'url' is required to add a feed.", isError: true)
                    config.recordMCPActivity(toolName: name, summary: "Invalid feed url", isError: true)
                    return response
                }
                let channel = (arguments["channel"] as? String) ?? "news"
                let refreshMinutes = intValue(arguments["refresh_minutes"]) ?? 15
                let maxItems = intValue(arguments["max_items"]) ?? 6

                let subscription = TickerFeedSubscription(
                    name: rawName,
                    urlString: parsedURL.absoluteString,
                    channel: channel,
                    refreshMinutes: refreshMinutes,
                    maxItems: maxItems
                )
                let saved = store.addFeed(subscription)
                response = mcpToolJSONResponse([
                    "action": "add",
                    "subscribed": true,
                    "feed": saved.toDictionary(),
                    "feed_count": store.feeds.count
                ])
                activitySummary = "Subscribed feed '\(saved.name)'"

            case "remove":
                guard let rawID = arguments["id"] as? String,
                      let uuid = UUID(uuidString: rawID.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    response = mcpToolResponse(text: "Error: valid UUID 'id' is required to remove a feed.", isError: true)
                    config.recordMCPActivity(toolName: name, summary: "Invalid feed UUID", isError: true)
                    return response
                }
                let removed = store.removeFeed(id: uuid)
                if !removed {
                    response = mcpToolResponse(text: "Feed \(rawID) not found.", isError: true)
                    config.recordMCPActivity(toolName: name, summary: "Feed not found", isError: true)
                    return response
                }
                response = mcpToolJSONResponse([
                    "action": "remove",
                    "removed": true,
                    "id": uuid.uuidString,
                    "feed_count": store.feeds.count
                ])
                activitySummary = "Removed feed \(uuid.uuidString.prefix(8))"

            default:
                response = mcpToolResponse(text: "Error: unsupported action '\(action)'. Expected 'list', 'add', or 'remove'.", isError: true)
                config.recordMCPActivity(toolName: name, summary: "Unsupported action '\(action)'", isError: true)
                return response
            }

        case "ticker_set_visible":
            guard let visible = arguments["visible"] as? Bool else {
                response = mcpToolResponse(text: "Error: boolean 'visible' is required.", isError: true)
                config.recordMCPActivity(toolName: name, summary: "Missing boolean 'visible'", isError: true)
                return response
            }
            config.isHUDVisible = visible
            onSetHUDVisible?(visible)
            response = mcpToolJSONResponse([
                "hud_visible": visible,
                "active_count": store.activeItems.count
            ])
            activitySummary = visible ? "Showed HUD" : "Hid HUD"

        case "ticker_status":
            response = mcpToolJSONResponse([
                "service": Self.serverName,
                "version": Self.serverVersion,
                "hud_visible": config.isHUDVisible,
                "position": config.position.rawValue,
                "speed": config.speed.rawValue,
                "theme": config.appearanceTheme.rawValue,
                "display_mode": config.displayMode.rawValue,
                "focus_filter": config.focusFilter.rawValue,
                "active_items": store.activeItems.count,
                "sources": store.distinctSources,
                "channels": store.distinctChannels,
                "muted_channels": Array(config.mutedChannels).sorted(),
                "feed_count": store.feeds.count,
                "tool_count": allToolDefinitions().count,
                "port": config.mcpPort
            ])
            activitySummary = "Read hub status"

        default:
            return nil
        }

        let isError = (response["isError"] as? Bool) ?? false
        config.recordMCPActivity(toolName: name, summary: activitySummary, isError: isError)
        return response
    }

    private func summarizeBridgeResult(toolName: String, args: [String: Any], resultText: String, isError: Bool) -> String {
        if isError {
            return truncatedSummary(resultText)
        }
        if let firstStringArg = args.values.compactMap({ $0 as? String }).first(where: { !$0.isEmpty }) {
            return truncatedSummary(firstStringArg)
        }
        return truncatedSummary(resultText.isEmpty ? "Completed \(toolName)" : resultText)
    }

    private func truncatedSummary(_ text: String, maxLength: Int = 88) -> String {
        let singleLine = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard singleLine.count > maxLength else { return singleLine }
        return String(singleLine.prefix(maxLength - 1)) + "…"
    }

    // MARK: - REST Helpers

    private func handleRESTGetInstructions(_ request: TickerHTTPRequest) -> TickerHTTPResponse {
        let snapshot = TickerInstructionPackSnapshot(
            config: config,
            extraMCPTools: MiniBoxMCPRegistry.shared.tools
        )
        let query = request.path.split(separator: "?", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
        let accept = (request.headers["accept"] ?? "").lowercased()
        let wantsPlainText = query.contains("format=text")
            || query.contains("format=markdown")
            || query.contains("format=md")
            || (accept.contains("text/plain") && !accept.contains("application/json"))

        config.recordMCPActivity(
            toolName: "GET /api/v1/instructions",
            summary: wantsPlainText ? "Fetched standing instructions (text)" : "Fetched standing instructions (json)",
            isError: false
        )

        if wantsPlainText {
            return .text(TickerInstructionPackBuilder.claudeMarkdownSnippet(snapshot: snapshot))
        }
        return .json(TickerInstructionPackBuilder.mcpInstructionsPayload(snapshot: snapshot))
    }

    private func handleRESTPostItem(body: Data) -> TickerHTTPResponse {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let text = json["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .json(["error": "JSON body with non-empty 'text' field is required."], statusCode: 400, statusText: "Bad Request")
        }

        let details = json["details"] as? String
        let source = (json["source"] as? String) ?? "Webhook"
        let channel = (json["channel"] as? String) ?? "general"
        let category = json["category"] as? String
        let priority = TickerPriority.normalized(from: json["priority"] as? String)
        let url = json["url"] as? String
        let dedupeKey = json["dedupe_key"] as? String
        let symbol = json["symbol"] as? String
        let ttlMinutes = intValue(json["ttl_minutes"])
        let pinned = (json["pinned"] as? Bool) ?? false

        guard let outcome = store.postWithOutcome(
            text: text,
            details: details,
            source: source,
            channel: channel,
            category: category,
            priority: priority,
            urlString: url,
            dedupeKey: dedupeKey,
            symbolName: symbol,
            ttlMinutes: ttlMinutes,
            pinned: pinned
        ) else {
            return .json(["error": "Failed to post item."], statusCode: 400, statusText: "Bad Request")
        }

        if config.autoShowOnIncoming {
            onSetHUDVisible?(true)
        }
        onIncomingItem?(outcome.item)
        config.recordMCPActivity(
            toolName: "POST /api/items",
            summary: "[\(outcome.item.priority.rawValue)] #\(outcome.item.channel): \(truncatedSummary(outcome.item.text))",
            isError: false
        )

        let statusCode = outcome.wasUpdated ? 200 : 201
        let statusText = outcome.wasUpdated ? "OK" : "Created"
        return .json(
            [
                "ok": true,
                "updated": outcome.wasUpdated,
                "item": outcome.item.toDictionary(),
                "active_count": store.activeItems.count
            ],
            statusCode: statusCode,
            statusText: statusText
        )
    }

    private func handleRESTPatchItem(rawID: String, body: Data) -> TickerHTTPResponse {
        guard let uuid = UUID(uuidString: rawID) else {
            return .json(["error": "Invalid item UUID"], statusCode: 400, statusText: "Bad Request")
        }
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return .json(["error": "JSON object body is required."], statusCode: 400, statusText: "Bad Request")
        }

        let text = json["text"] as? String
        let details = json["details"] as? String
        let priority: TickerPriority? = (json["priority"] as? String).map {
            TickerPriority.normalized(from: $0)
        }
        let channel = json["channel"] as? String
        let url = json["url"] as? String
        let pinned = json["pinned"] as? Bool
        let isRead = json["read"] as? Bool

        guard let updated = store.updateItem(
            id: uuid,
            text: text,
            details: details,
            priority: priority,
            channel: channel,
            urlString: url,
            pinned: pinned,
            isRead: isRead
        ) else {
            return .json(["error": "Item not found"], statusCode: 404, statusText: "Not Found")
        }

        return .json([
            "ok": true,
            "item": updated.toDictionary(),
            "active_count": store.activeItems.count
        ])
    }

    private func handleRESTAddFeed(body: Data) -> TickerHTTPResponse {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let name = json["name"] as? String,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .json(["error": "JSON body with non-empty 'name' and valid 'url' is required."], statusCode: 400, statusText: "Bad Request")
        }
        guard let rawURL = json["url"] as? String,
              let parsedURL = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parsedURL.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            return .json(["error": "Valid http/https 'url' is required."], statusCode: 400, statusText: "Bad Request")
        }

        let channel = (json["channel"] as? String) ?? "news"
        let refreshMinutes = intValue(json["refresh_minutes"]) ?? 15
        let maxItems = intValue(json["max_items"]) ?? 6

        let sub = TickerFeedSubscription(
            name: name,
            urlString: parsedURL.absoluteString,
            channel: channel,
            refreshMinutes: refreshMinutes,
            maxItems: maxItems
        )
        let saved = store.addFeed(sub)
        return .json(
            ["ok": true, "feed": saved.toDictionary(), "count": store.feeds.count],
            statusCode: 201,
            statusText: "Created"
        )
    }

    private func channelsPayload() -> [[String: Any]] {
        var ordered: [String] = []
        var seen = Set<String>()
        for channel in store.distinctChannels {
            if seen.insert(channel).inserted {
                ordered.append(channel)
            }
        }
        for muted in config.mutedChannels.sorted() {
            if seen.insert(muted).inserted {
                ordered.append(muted)
            }
        }
        return ordered.map { ch in
            [
                "name": ch,
                "item_count": store.itemCount(inChannel: ch),
                "muted": config.isChannelMuted(ch)
            ]
        }
    }

    // MARK: - Tool Schemas & JSON-RPC Helpers

    public static let toolDefinitions: [[String: Any]] = [
        [
            "name": "minibox_agent_instructions",
            "description": "Read the user's live standing rules for MiniBox Ticker & AI Agent notifications (topics of interest, breaking vs urgent vs normal criteria, preferred channels, language/style, and the full catalog of connected MiniBox MCP Hub tools).",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "format": [
                        "type": "string",
                        "enum": ["json", "markdown"],
                        "description": "Response format: 'json' (default structured payload) or 'markdown' (concise CLAUDE.md/AGENTS.md block)."
                    ]
                ]
            ]
        ],
        [
            "name": "ticker_post",
            "description": "Post a news headline, status update, or alert onto the user's live scrolling macOS desktop Ticker HUD. Provide dedupe_key to upsert an existing live item in place.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "text": [
                        "type": "string",
                        "description": "Concise news headline or update to display across the HUD."
                    ],
                    "details": [
                        "type": "string",
                        "description": "Optional secondary summary shown in the hover/click detail popover."
                    ],
                    "source": [
                        "type": "string",
                        "description": "Short sender badge (e.g. 'Claude', 'Midas', 'CI', 'Tiago', 'News')."
                    ],
                    "channel": [
                        "type": "string",
                        "description": "Logical stream channel (default 'general', e.g. 'deploys', 'market', 'tech-news')."
                    ],
                    "category": [
                        "type": "string",
                        "description": "Optional short topic tag (e.g. 'deploy', 'market', 'alert')."
                    ],
                    "priority": [
                        "type": "string",
                        "enum": ["normal", "urgent", "breaking"],
                        "description": "Visual urgency level. 'breaking' and 'urgent' highlight prominently on the HUD."
                    ],
                    "url": [
                        "type": "string",
                        "description": "Optional http/https link opened when the user clicks the headline on the HUD."
                    ],
                    "dedupe_key": [
                        "type": "string",
                        "description": "Optional stable key to update an existing headline in place instead of creating duplicates."
                    ],
                    "symbol": [
                        "type": "string",
                        "description": "Optional SF Symbol name to display alongside the headline."
                    ],
                    "ttl_minutes": [
                        "type": "integer",
                        "description": "Optional auto-expiration duration in minutes (omitted = stays until dismissed)."
                    ],
                    "pinned": [
                        "type": "boolean",
                        "description": "If true, pins the headline to the front of the ticker and prevents expiration."
                    ]
                ],
                "required": ["text"]
            ]
        ],
        [
            "name": "ticker_update",
            "description": "Update an existing headline on the Ticker HUD in place by UUID or dedupe_key.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "id": ["type": "string", "description": "UUID of the ticker item to update."],
                    "dedupe_key": ["type": "string", "description": "Dedupe key of the ticker item to update."],
                    "text": ["type": "string", "description": "Updated headline text."],
                    "details": ["type": "string", "description": "Updated detail summary."],
                    "priority": [
                        "type": "string",
                        "enum": ["normal", "urgent", "breaking"],
                        "description": "Updated urgency level."
                    ],
                    "channel": ["type": "string", "description": "Updated channel name."],
                    "url": ["type": "string", "description": "Updated link URL."],
                    "pinned": ["type": "boolean", "description": "Pin or unpin the item."],
                    "read": ["type": "boolean", "description": "Mark the item as read or unread."]
                ]
            ]
        ],
        [
            "name": "ticker_list",
            "description": "List news items currently on the MiniBox Ticker HUD board.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "include_expired": ["type": "boolean", "description": "Include expired items."],
                    "source": ["type": "string", "description": "Optional filter by source name."],
                    "channel": ["type": "string", "description": "Optional filter by channel name."],
                    "limit": ["type": "integer", "description": "Maximum items to return (default 30)."]
                ]
            ]
        ],
        [
            "name": "ticker_dismiss",
            "description": "Remove a specific headline from the Ticker HUD by its UUID or dedupe_key.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "id": ["type": "string", "description": "UUID of the ticker item to remove."],
                    "dedupe_key": ["type": "string", "description": "Dedupe key of the ticker item to remove."]
                ]
            ]
        ],
        [
            "name": "ticker_clear",
            "description": "Clear headlines from the Ticker HUD board, optionally keeping pinned items or scoping to a single channel.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "keep_pinned": ["type": "boolean", "description": "When true, preserves pinned headlines."],
                    "channel": ["type": "string", "description": "Optional channel name to clear exclusively."]
                ]
            ]
        ],
        [
            "name": "ticker_channels",
            "description": "List active Ticker channels with item counts and mute state, or mute/unmute a channel on the HUD.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "action": [
                        "type": "string",
                        "enum": ["list", "mute", "unmute"],
                        "description": "Operation to perform (default 'list')."
                    ],
                    "channel": [
                        "type": "string",
                        "description": "Channel name required when action is 'mute' or 'unmute'."
                    ]
                ]
            ]
        ],
        [
            "name": "ticker_subscribe_feed",
            "description": "List, add, or remove native RSS/Atom feed subscriptions polled directly onto the user's Ticker HUD.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "action": [
                        "type": "string",
                        "enum": ["list", "add", "remove"],
                        "description": "Operation to perform (default 'list')."
                    ],
                    "id": [
                        "type": "string",
                        "description": "Feed UUID (required for 'remove')."
                    ],
                    "name": [
                        "type": "string",
                        "description": "Display name for the feed source (required for 'add')."
                    ],
                    "url": [
                        "type": "string",
                        "description": "RSS 2.0 or Atom feed http/https URL (required for 'add')."
                    ],
                    "channel": [
                        "type": "string",
                        "description": "Channel name for ingested headlines (default 'news')."
                    ],
                    "refresh_minutes": [
                        "type": "integer",
                        "description": "Polling interval in minutes (5–240, default 15)."
                    ],
                    "max_items": [
                        "type": "integer",
                        "description": "Maximum entries ingested per poll (1–20, default 6)."
                    ]
                ]
            ]
        ],
        [
            "name": "ticker_set_visible",
            "description": "Show or hide the live scrolling Ticker HUD overlay on the user's macOS desktop.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "visible": ["type": "boolean", "description": "true to show the HUD, false to hide it."]
                ],
                "required": ["visible"]
            ]
        ],
        [
            "name": "ticker_status",
            "description": "Read current Ticker HUD visibility, theme, display mode, focus filter, speed, position, channels, feeds, and active headline count.",
            "inputSchema": [
                "type": "object",
                "properties": [:]
            ]
        ]
    ]

    private func jsonRPCResult(id: Any, result: [String: Any]) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "id": id,
            "result": result
        ]
    }

    private func jsonRPCError(id: Any, code: Int, message: String) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "id": id,
            "error": [
                "code": code,
                "message": message
            ]
        ]
    }

    private func mcpToolResponse(text: String, isError: Bool) -> [String: Any] {
        [
            "content": [
                ["type": "text", "text": text]
            ],
            "isError": isError
        ]
    }

    private func mcpToolJSONResponse(_ payload: [String: Any]) -> [String: Any] {
        let jsonStr: String
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            jsonStr = str
        } else {
            jsonStr = "{}"
        }
        return mcpToolResponse(text: jsonStr, isError: false)
    }

    private func intValue(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        if let s = value as? String { return Int(s) }
        return nil
    }
}
