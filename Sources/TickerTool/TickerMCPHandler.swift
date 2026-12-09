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
            "Access-Control-Allow-Methods: GET, POST, DELETE, OPTIONS",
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
/// and convenience REST endpoints (`/health`, `/api/items`).
@MainActor
public final class TickerMCPHandler {
    public static let protocolVersion = "2025-03-26"
    public static let serverName = "minibox-ticker"
    public static let serverVersion = "1.0.0"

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

        if cleanPath.hasPrefix("/api/items/") && request.method == "DELETE" {
            let rawID = String(cleanPath.dropFirst("/api/items/".count))
            guard let uuid = UUID(uuidString: rawID) else {
                return .json(["error": "Invalid item UUID"], statusCode: 400, statusText: "Bad Request")
            }
            let removed = store.dismiss(id: uuid)
            if removed {
                return .json(["ok": true, "dismissed_id": uuid.uuidString])
            }
            return .json(["error": "Item not found"], statusCode: 404, statusText: "Not Found")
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
                "instructions": "MiniBox Ticker is a live scrolling macOS desktop news HUD. Use ticker_post to publish concise news, alerts, or agent updates onto the user's screen."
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
            let source = (arguments["source"] as? String) ?? "MCP Agent"
            let category = arguments["category"] as? String
            let priority = TickerPriority.normalized(from: arguments["priority"] as? String)
            let url = arguments["url"] as? String
            let ttlMinutes = intValue(arguments["ttl_minutes"])
            let pinned = (arguments["pinned"] as? Bool) ?? false

            guard let item = store.post(
                text: rawText,
                source: source,
                category: category,
                priority: priority,
                urlString: url,
                ttlMinutes: ttlMinutes,
                pinned: pinned
            ) else {
                return mcpToolResponse(text: "Error: could not create ticker item.", isError: true)
            }

            if config.autoShowOnIncoming {
                onSetHUDVisible?(true)
            }
            onIncomingItem?(item)

            return mcpToolJSONResponse([
                "posted": true,
                "item": item.toDictionary(),
                "active_count": store.activeItems.count,
                "hud_visible": config.isHUDVisible
            ])

        case "ticker_list":
            let includeExpired = (arguments["include_expired"] as? Bool) ?? false
            let sourceFilter = (arguments["source"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let limit = max(1, min(intValue(arguments["limit"]) ?? 30, 100))

            var candidates = includeExpired ? store.items : store.activeItems
            if let sourceFilter, !sourceFilter.isEmpty {
                candidates = candidates.filter { $0.source.lowercased() == sourceFilter }
            }
            let slice = Array(candidates.prefix(limit))
            return mcpToolJSONResponse([
                "count": slice.count,
                "hud_visible": config.isHUDVisible,
                "items": slice.map { $0.toDictionary() }
            ])

        case "ticker_dismiss":
            guard let rawID = arguments["id"] as? String,
                  let uuid = UUID(uuidString: rawID) else {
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

        case "ticker_clear":
            let keepPinned = (arguments["keep_pinned"] as? Bool) ?? false
            let removed = store.clear(keepPinned: keepPinned)
            return mcpToolJSONResponse([
                "cleared": true,
                "removed_count": removed,
                "remaining_count": store.activeItems.count
            ])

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
                "hud_visible": config.isHUDVisible,
                "position": config.position.rawValue,
                "speed": config.speed.rawValue,
                "active_items": store.activeItems.count,
                "sources": store.distinctSources,
                "port": config.mcpPort
            ])

        default:
            return mcpToolResponse(text: "Unknown tool: \(name)", isError: true)
        }
    }

    // MARK: - REST Post Helper

    private func handleRESTPostItem(body: Data) -> TickerHTTPResponse {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let text = json["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .json(["error": "JSON body with non-empty 'text' field is required."], statusCode: 400, statusText: "Bad Request")
        }

        let source = (json["source"] as? String) ?? "Webhook"
        let category = json["category"] as? String
        let priority = TickerPriority.normalized(from: json["priority"] as? String)
        let url = json["url"] as? String
        let ttlMinutes = intValue(json["ttl_minutes"])
        let pinned = (json["pinned"] as? Bool) ?? false

        guard let item = store.post(
            text: text,
            source: source,
            category: category,
            priority: priority,
            urlString: url,
            ttlMinutes: ttlMinutes,
            pinned: pinned
        ) else {
            return .json(["error": "Failed to post item."], statusCode: 400, statusText: "Bad Request")
        }

        if config.autoShowOnIncoming {
            onSetHUDVisible?(true)
        }
        onIncomingItem?(item)

        return .json(
            ["ok": true, "item": item.toDictionary(), "active_count": store.activeItems.count],
            statusCode: 201,
            statusText: "Created"
        )
    }

    // MARK: - Tool Schemas & JSON-RPC Helpers

    public static let toolDefinitions: [[String: Any]] = [
        [
            "name": "ticker_post",
            "description": "Post a news headline, status update, or alert onto the user's live scrolling macOS desktop Ticker HUD.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "text": [
                        "type": "string",
                        "description": "Concise news headline or update to scroll right-to-left across the HUD."
                    ],
                    "source": [
                        "type": "string",
                        "description": "Short sender badge (e.g. 'Claude', 'Midas', 'CI', 'Tiago', 'News')."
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
            "name": "ticker_list",
            "description": "List news items currently on the MiniBox Ticker HUD board.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "include_expired": ["type": "boolean", "description": "Include expired items."],
                    "source": ["type": "string", "description": "Optional filter by source name."],
                    "limit": ["type": "integer", "description": "Maximum items to return (default 30)."]
                ]
            ]
        ],
        [
            "name": "ticker_dismiss",
            "description": "Remove a specific headline from the Ticker HUD by its UUID.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "id": ["type": "string", "description": "UUID of the ticker item to remove."]
                ],
                "required": ["id"]
            ]
        ],
        [
            "name": "ticker_clear",
            "description": "Clear headlines from the Ticker HUD board.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "keep_pinned": ["type": "boolean", "description": "When true, preserves pinned headlines."]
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
            "description": "Read current Ticker HUD visibility, speed, position, active headline count, and connected sources.",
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
