import Foundation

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

/// Pure, unit-testable router for both Streamable HTTP MCP (JSON-RPC 2.0 at `/mcp`)
/// and convenience REST endpoints (`/health`, `/api/items`, `/api/channels`, `/api/feeds`).
@MainActor
public final class TickerMCPHandler {
    public static let protocolVersion = "2025-03-26"
    public static let serverName = "minibox-ticker"
    public static let serverVersion = "2.0.0"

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
                "hud_visible": config.isHUDVisible,
                "active_items": store.activeItems.count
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

        // Streamable HTTP MCP Endpoint
        if cleanPath == "/mcp" {
            if request.method == "POST" {
                return handleMCPJSONRPC(body: request.body)
            }
            if request.method == "GET" {
                return .json([
                    "service": Self.serverName,
                    "version": Self.serverVersion,
                    "protocolVersion": Self.protocolVersion,
                    "transport": "streamable-http",
                    "hint": "Send JSON-RPC 2.0 POST requests (initialize, tools/list, tools/call) to /mcp"
                ])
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

    private func handleMCPJSONRPC(body: Data) -> TickerHTTPResponse {
        guard !body.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let method = json["method"] as? String else {
            return .json(
                jsonRPCError(id: NSNull(), code: -32700, message: "Parse error: expected JSON-RPC 2.0 object"),
                statusCode: 400,
                statusText: "Bad Request"
            )
        }

        let id = json["id"]
        let params = json["params"] as? [String: Any] ?? [:]

        // JSON-RPC notifications have no `id`
        if id == nil || method.hasPrefix("notifications/") {
            return TickerHTTPResponse(statusCode: 202, statusText: "Accepted")
        }

        let rpcID = id ?? NSNull()

        switch method {
        case "initialize":
            let requestedVersion = params["protocolVersion"] as? String ?? Self.protocolVersion
            let negotiatedVersion = ["2025-03-26", "2024-11-05"].contains(requestedVersion)
                ? requestedVersion
                : Self.protocolVersion
            let result: [String: Any] = [
                "protocolVersion": negotiatedVersion,
                "capabilities": [
                    "tools": ["listChanged": false]
                ],
                "serverInfo": [
                    "name": Self.serverName,
                    "version": Self.serverVersion
                ],
                "instructions": "MiniBox Ticker is a live scrolling macOS desktop news HUD. Use ticker_post (with optional dedupe_key, details, channel, and symbol) to publish or update concise headlines, ticker_update to mutate items, ticker_channels to manage channels, and ticker_subscribe_feed to manage RSS/Atom feeds."
            ]
            return .json(jsonRPCResult(id: rpcID, result: result))

        case "ping":
            return .json(jsonRPCResult(id: rpcID, result: [:]))

        case "tools/list":
            return .json(jsonRPCResult(id: rpcID, result: ["tools": Self.toolDefinitions]))

        case "tools/call":
            guard let toolName = params["name"] as? String else {
                return .json(jsonRPCError(id: rpcID, code: -32602, message: "Missing required param: name"))
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            let toolResult = executeTool(name: toolName, arguments: args)
            return .json(jsonRPCResult(id: rpcID, result: toolResult))

        default:
            return .json(jsonRPCError(id: rpcID, code: -32601, message: "Method not found: \(method)"))
        }
    }

    // MARK: - MCP Tool Execution

    private func executeTool(name: String, arguments: [String: Any]) -> [String: Any] {
        switch name {
        case "ticker_post":
            guard let rawText = arguments["text"] as? String,
                  !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return mcpToolResponse(text: "Error: 'text' is required and cannot be empty.", isError: true)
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
                return mcpToolResponse(text: "Error: could not create ticker item.", isError: true)
            }

            if config.autoShowOnIncoming {
                onSetHUDVisible?(true)
            }
            onIncomingItem?(outcome.item)

            return mcpToolJSONResponse([
                "posted": true,
                "updated": outcome.wasUpdated,
                "item": outcome.item.toDictionary(),
                "active_count": store.activeItems.count,
                "hud_visible": config.isHUDVisible
            ])

        case "ticker_update":
            let rawID = (arguments["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawDedupeKey = (arguments["dedupe_key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            var parsedUUID: UUID?
            if let rawID, !rawID.isEmpty {
                guard let uuid = UUID(uuidString: rawID) else {
                    return mcpToolResponse(text: "Error: 'id' must be a valid UUID.", isError: true)
                }
                parsedUUID = uuid
            }

            let dedupeKey = (rawDedupeKey?.isEmpty == false) ? rawDedupeKey : nil
            guard parsedUUID != nil || dedupeKey != nil else {
                return mcpToolResponse(text: "Error: 'id' (UUID) or 'dedupe_key' is required.", isError: true)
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
                return mcpToolResponse(text: "Item not found on board.", isError: true)
            }

            return mcpToolJSONResponse([
                "updated": true,
                "item": updated.toDictionary(),
                "active_count": store.activeItems.count
            ])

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
            return mcpToolJSONResponse([
                "count": slice.count,
                "hud_visible": config.isHUDVisible,
                "items": slice.map { $0.toDictionary() }
            ])

        case "ticker_dismiss":
            let rawID = (arguments["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawDedupeKey = (arguments["dedupe_key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            if let rawID, !rawID.isEmpty {
                guard let uuid = UUID(uuidString: rawID) else {
                    return mcpToolResponse(text: "Error: valid UUID 'id' is required.", isError: true)
                }
                let removed = store.dismiss(id: uuid)
                if !removed {
                    return mcpToolResponse(text: "Item \(rawID) not found on board.", isError: true)
                }
                return mcpToolJSONResponse([
                    "dismissed": true,
                    "id": uuid.uuidString,
                    "active_count": store.activeItems.count
                ])
            }

            if let key = rawDedupeKey, !key.isEmpty {
                let removed = store.dismiss(dedupeKey: key)
                if !removed {
                    return mcpToolResponse(text: "Item with dedupe_key '\(key)' not found on board.", isError: true)
                }
                return mcpToolJSONResponse([
                    "dismissed": true,
                    "dedupe_key": key,
                    "active_count": store.activeItems.count
                ])
            }

            return mcpToolResponse(text: "Error: valid UUID 'id' or 'dedupe_key' is required.", isError: true)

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
            return mcpToolJSONResponse(payload)

        case "ticker_channels":
            let action = ((arguments["action"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? "list"
            switch action {
            case "", "list":
                return mcpToolJSONResponse([
                    "action": "list",
                    "channels": channelsPayload(),
                    "muted_channels": Array(config.mutedChannels).sorted()
                ])

            case "mute", "unmute":
                guard let rawChannel = arguments["channel"] as? String,
                      !rawChannel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return mcpToolResponse(text: "Error: 'channel' is required for action '\(action)'.", isError: true)
                }
                let normalized = TickerItem.normalizeChannel(rawChannel)
                config.setChannelMuted(normalized, muted: action == "mute")
                return mcpToolJSONResponse([
                    "action": action,
                    "channel": normalized,
                    "muted": config.isChannelMuted(normalized),
                    "channels": channelsPayload(),
                    "muted_channels": Array(config.mutedChannels).sorted()
                ])

            default:
                return mcpToolResponse(text: "Error: unsupported action '\(action)'. Expected 'list', 'mute', or 'unmute'.", isError: true)
            }

        case "ticker_subscribe_feed":
            let action = ((arguments["action"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? "list"
            switch action {
            case "", "list":
                return mcpToolJSONResponse([
                    "action": "list",
                    "count": store.feeds.count,
                    "feeds": store.feeds.map { $0.toDictionary() }
                ])

            case "add":
                guard let rawName = arguments["name"] as? String,
                      !rawName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return mcpToolResponse(text: "Error: 'name' is required to add a feed.", isError: true)
                }
                guard let rawURL = arguments["url"] as? String,
                      let parsedURL = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
                      let scheme = parsedURL.scheme?.lowercased(),
                      ["http", "https"].contains(scheme) else {
                    return mcpToolResponse(text: "Error: valid http/https 'url' is required to add a feed.", isError: true)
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
                return mcpToolJSONResponse([
                    "action": "add",
                    "subscribed": true,
                    "feed": saved.toDictionary(),
                    "feed_count": store.feeds.count
                ])

            case "remove":
                guard let rawID = arguments["id"] as? String,
                      let uuid = UUID(uuidString: rawID.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    return mcpToolResponse(text: "Error: valid UUID 'id' is required to remove a feed.", isError: true)
                }
                let removed = store.removeFeed(id: uuid)
                if !removed {
                    return mcpToolResponse(text: "Feed \(rawID) not found.", isError: true)
                }
                return mcpToolJSONResponse([
                    "action": "remove",
                    "removed": true,
                    "id": uuid.uuidString,
                    "feed_count": store.feeds.count
                ])

            default:
                return mcpToolResponse(text: "Error: unsupported action '\(action)'. Expected 'list', 'add', or 'remove'.", isError: true)
            }

        case "ticker_set_visible":
            guard let visible = arguments["visible"] as? Bool else {
                return mcpToolResponse(text: "Error: boolean 'visible' is required.", isError: true)
            }
            config.isHUDVisible = visible
            onSetHUDVisible?(visible)
            return mcpToolJSONResponse([
                "hud_visible": visible,
                "active_count": store.activeItems.count
            ])

        case "ticker_status":
            return mcpToolJSONResponse([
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
                "port": config.mcpPort
            ])

        default:
            return mcpToolResponse(text: "Unknown tool: \(name)", isError: true)
        }
    }

    // MARK: - REST Helpers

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
