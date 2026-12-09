import AppKit
import Foundation
import Observation
import SwiftUI

// MARK: - Brand Accent & Scoped Preference Keys (Rule R06)

public enum TickerTheme {
    /// Electric Sky / Broadcast Cyan — Ticker's signature accent color.
    public static let accent = Color(red: 0.06, green: 0.68, blue: 0.94)
    public static let accentDeep = Color(red: 0.03, green: 0.50, blue: 0.76)
    public static let breaking = Color(red: 0.93, green: 0.28, blue: 0.19)
    public static let urgent = Color(red: 0.96, green: 0.62, blue: 0.12)
}

public enum TickerDefaultsKey {
    public static let hudVisible = "minibox.ticker.hudVisible"
    public static let position = "minibox.ticker.position"
    public static let speed = "minibox.ticker.speed"
    public static let opacity = "minibox.ticker.opacity"
    public static let pauseOnHover = "minibox.ticker.pauseOnHover"
    public static let autoShowOnIncoming = "minibox.ticker.autoShowOnIncoming"
    public static let mcpEnabled = "minibox.ticker.mcpEnabled"
    public static let mcpPort = "minibox.ticker.mcpPort"
    public static let allowExternalBind = "minibox.ticker.allowExternalBind"
    public static let requireAuthToken = "minibox.ticker.requireAuthToken"
    public static let authToken = "minibox.ticker.authToken"
}

// MARK: - Enums

public enum TickerPriority: String, CaseIterable, Identifiable, Codable, Sendable {
    case normal
    case urgent
    case breaking

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .normal: return "Normal"
        case .urgent: return "Urgent"
        case .breaking: return "Breaking"
        }
    }

    public var badgeLabel: String? {
        switch self {
        case .normal: return nil
        case .urgent: return "ALERT"
        case .breaking: return "BREAKING"
        }
    }

    public var sortRank: Int {
        switch self {
        case .breaking: return 0
        case .urgent: return 1
        case .normal: return 2
        }
    }

    public var accentColor: Color {
        switch self {
        case .normal: return TickerTheme.accent
        case .urgent: return TickerTheme.urgent
        case .breaking: return TickerTheme.breaking
        }
    }

    public static func normalized(from raw: String?) -> TickerPriority {
        guard let raw else { return .normal }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch cleaned {
        case "breaking", "critical", "high", "p0", "red":
            return .breaking
        case "urgent", "alert", "important", "warn", "warning", "p1", "amber":
            return .urgent
        default:
            return .normal
        }
    }
}

public enum TickerPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case top
    case bottom
    case floating

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .top: return "Top Bar"
        case .bottom: return "Bottom Bar"
        case .floating: return "Floating"
        }
    }

    public var symbolName: String {
        switch self {
        case .top: return "rectangle.topthird.inset.filled"
        case .bottom: return "rectangle.bottomthird.inset.filled"
        case .floating: return "macwindow"
        }
    }
}

public enum TickerSpeed: String, CaseIterable, Identifiable, Codable, Sendable {
    case slow
    case normal
    case fast

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .slow: return "Slow"
        case .normal: return "Normal"
        case .fast: return "Fast"
        }
    }

    public var shortLabel: String {
        switch self {
        case .slow: return "0.7×"
        case .normal: return "1.0×"
        case .fast: return "1.5×"
        }
    }

    /// Horizontal marquee velocity in points per second (right-to-left).
    public var pointsPerSecond: Double {
        switch self {
        case .slow: return 42
        case .normal: return 68
        case .fast: return 108
        }
    }

    public var next: TickerSpeed {
        switch self {
        case .slow: return .normal
        case .normal: return .fast
        case .fast: return .slow
        }
    }
}

public enum TickerTab: String, CaseIterable, Identifiable, Sendable {
    case board = "Live Board"
    case mcp = "MCP & Agents"

    public var id: String { rawValue }
}

// MARK: - News Item Model

public struct TickerItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var text: String
    public var source: String
    public var category: String?
    public var priority: TickerPriority
    public var urlString: String?
    public let createdAt: Date
    public var expiresAt: Date?
    public var isPinned: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        source: String = "Tiago",
        category: String? = nil,
        priority: TickerPriority = .normal,
        urlString: String? = nil,
        createdAt: Date = Date(),
        expiresAt: Date? = nil,
        isPinned: Bool = false
    ) {
        self.id = id
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        self.source = cleanedSource.isEmpty ? "Board" : cleanedSource
        let cleanedCat = category?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.category = (cleanedCat?.isEmpty == false) ? cleanedCat : nil
        self.priority = priority
        let cleanedURL = urlString?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.urlString = (cleanedURL?.isEmpty == false) ? cleanedURL : nil
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.isPinned = isPinned
    }

    public func isExpired(at now: Date = Date()) -> Bool {
        if isPinned { return false }
        guard let expiresAt else { return false }
        return expiresAt <= now
    }

    public var url: URL? {
        guard let urlString,
              let parsed = URL(string: urlString),
              let scheme = parsed.scheme?.lowercased(),
              ["http", "https", "minibox"].contains(scheme) else {
            return nil
        }
        return parsed
    }

    public var shortAgeLabel: String {
        let seconds = max(0, Int(Date().timeIntervalSince(createdAt)))
        if seconds < 60 { return "now" }
        let mins = seconds / 60
        if mins < 60 { return "\(mins)m" }
        let hours = mins / 60
        if hours < 24 { return "\(hours)h" }
        return "\(hours / 24)d"
    }

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "id": id.uuidString,
            "text": text,
            "source": source,
            "priority": priority.rawValue,
            "pinned": isPinned,
            "created_at": ISO8601DateFormatter().string(from: createdAt)
        ]
        if let category { dict["category"] = category }
        if let urlString { dict["url"] = urlString }
        if let expiresAt { dict["expires_at"] = ISO8601DateFormatter().string(from: expiresAt) }
        return dict
    }
}

// MARK: - Scoped Configuration Store (Rule R06)

@MainActor
@Observable
public final class TickerConfigStore {
    public static let shared = TickerConfigStore()

    public nonisolated static let defaultPort: Int = 4789
    public nonisolated static let defaultOpacity: Double = 0.88

    public var isHUDVisible: Bool {
        didSet { defaults.set(isHUDVisible, forKey: TickerDefaultsKey.hudVisible) }
    }

    public var position: TickerPosition {
        didSet { defaults.set(position.rawValue, forKey: TickerDefaultsKey.position) }
    }

    public var speed: TickerSpeed {
        didSet { defaults.set(speed.rawValue, forKey: TickerDefaultsKey.speed) }
    }

    public var opacity: Double {
        didSet {
            let clamped = min(max(opacity, 0.35), 1.0)
            if clamped != opacity {
                opacity = clamped
                return
            }
            defaults.set(clamped, forKey: TickerDefaultsKey.opacity)
        }
    }

    public var pauseOnHover: Bool {
        didSet { defaults.set(pauseOnHover, forKey: TickerDefaultsKey.pauseOnHover) }
    }

    public var autoShowOnIncoming: Bool {
        didSet { defaults.set(autoShowOnIncoming, forKey: TickerDefaultsKey.autoShowOnIncoming) }
    }

    public var mcpEnabled: Bool {
        didSet { defaults.set(mcpEnabled, forKey: TickerDefaultsKey.mcpEnabled) }
    }

    public var mcpPort: Int {
        didSet {
            let clamped = min(max(mcpPort, 1024), 65535)
            if clamped != mcpPort {
                mcpPort = clamped
                return
            }
            defaults.set(clamped, forKey: TickerDefaultsKey.mcpPort)
        }
    }

    /// When `false` (default), binds strictly to `127.0.0.1` loopback.
    /// When `true`, binds to `0.0.0.0` so external agents on LAN/Tailscale can push news (auto-enables Bearer token).
    public var allowExternalBind: Bool {
        didSet {
            defaults.set(allowExternalBind, forKey: TickerDefaultsKey.allowExternalBind)
            if allowExternalBind {
                if authToken.isEmpty {
                    authToken = Self.generateRandomToken()
                }
                if !requireAuthToken {
                    requireAuthToken = true
                }
            }
        }
    }

    public var requireAuthToken: Bool {
        didSet {
            defaults.set(requireAuthToken, forKey: TickerDefaultsKey.requireAuthToken)
            if requireAuthToken && authToken.isEmpty {
                authToken = Self.generateRandomToken()
            }
        }
    }

    public var authToken: String {
        didSet { defaults.set(authToken, forKey: TickerDefaultsKey.authToken) }
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if defaults.object(forKey: TickerDefaultsKey.hudVisible) != nil {
            self.isHUDVisible = defaults.bool(forKey: TickerDefaultsKey.hudVisible)
        } else {
            self.isHUDVisible = false
        }

        if let rawPos = defaults.string(forKey: TickerDefaultsKey.position),
           let parsedPos = TickerPosition(rawValue: rawPos) {
            self.position = parsedPos
        } else {
            self.position = .top
        }

        if let rawSpeed = defaults.string(forKey: TickerDefaultsKey.speed),
           let parsedSpeed = TickerSpeed(rawValue: rawSpeed) {
            self.speed = parsedSpeed
        } else {
            self.speed = .normal
        }

        if defaults.object(forKey: TickerDefaultsKey.opacity) != nil {
            let val = defaults.double(forKey: TickerDefaultsKey.opacity)
            self.opacity = val > 0 ? min(max(val, 0.35), 1.0) : Self.defaultOpacity
        } else {
            self.opacity = Self.defaultOpacity
        }

        if defaults.object(forKey: TickerDefaultsKey.pauseOnHover) != nil {
            self.pauseOnHover = defaults.bool(forKey: TickerDefaultsKey.pauseOnHover)
        } else {
            self.pauseOnHover = true
        }

        if defaults.object(forKey: TickerDefaultsKey.autoShowOnIncoming) != nil {
            self.autoShowOnIncoming = defaults.bool(forKey: TickerDefaultsKey.autoShowOnIncoming)
        } else {
            self.autoShowOnIncoming = true
        }

        if defaults.object(forKey: TickerDefaultsKey.mcpEnabled) != nil {
            self.mcpEnabled = defaults.bool(forKey: TickerDefaultsKey.mcpEnabled)
        } else {
            self.mcpEnabled = true
        }

        let storedPort = defaults.integer(forKey: TickerDefaultsKey.mcpPort)
        self.mcpPort = (storedPort >= 1024 && storedPort <= 65535) ? storedPort : Self.defaultPort

        self.allowExternalBind = defaults.bool(forKey: TickerDefaultsKey.allowExternalBind)
        self.requireAuthToken = defaults.bool(forKey: TickerDefaultsKey.requireAuthToken)

        let storedToken = defaults.string(forKey: TickerDefaultsKey.authToken) ?? ""
        if storedToken.isEmpty {
            let fresh = Self.generateRandomToken()
            self.authToken = fresh
            defaults.set(fresh, forKey: TickerDefaultsKey.authToken)
        } else {
            self.authToken = storedToken
        }
    }

    public var mcpEndpointURL: String {
        "http://127.0.0.1:\(mcpPort)/mcp"
    }

    public var restEndpointURL: String {
        "http://127.0.0.1:\(mcpPort)/api/items"
    }

    public var bindHostLabel: String {
        allowExternalBind ? "0.0.0.0 (External / LAN)" : "127.0.0.1 (Localhost only)"
    }

    public func regenerateToken() {
        authToken = Self.generateRandomToken()
    }

    public func mcpClientConfigJSON() -> String {
        if requireAuthToken && !authToken.isEmpty {
            return """
            {
              "mcpServers": {
                "minibox-ticker": {
                  "type": "http",
                  "url": "\(mcpEndpointURL)",
                  "headers": {
                    "Authorization": "Bearer \(authToken)"
                  }
                }
              }
            }
            """
        }
        return """
        {
          "mcpServers": {
            "minibox-ticker": {
              "type": "http",
              "url": "\(mcpEndpointURL)"
            }
          }
        }
        """
    }

    public func curlPostExample() -> String {
        let authHeader = (requireAuthToken && !authToken.isEmpty)
            ? " \\\n  -H \"Authorization: Bearer \(authToken)\""
            : ""
        return """
        curl -s -X POST \(restEndpointURL) \\
          -H "Content-Type: application/json"\(authHeader) \\
          -d '{"text":"Deploy v2.4 completed — p99 down 38%","source":"CI","priority":"breaking"}'
        """
    }

    public func resetDefaults() {
        position = .top
        speed = .normal
        opacity = Self.defaultOpacity
        pauseOnHover = true
        autoShowOnIncoming = true
        mcpEnabled = true
        mcpPort = Self.defaultPort
        allowExternalBind = false
        requireAuthToken = false
    }

    public nonisolated static func generateRandomToken() -> String {
        let raw = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        return "mbt_\(raw.prefix(24))"
    }
}

// MARK: - Persistent Ticker Board Store

@MainActor
@Observable
public final class TickerStore {
    public static let shared = TickerStore()

    public nonisolated static let maxStoredItems = 100

    public private(set) var items: [TickerItem] = []
    public let storageURL: URL

    public static var defaultStorageURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("MiniBox", isDirectory: true)
            .appendingPathComponent("ticker-board.json", isDirectory: false)
    }

    public init(storageURL: URL = TickerStore.defaultStorageURL) {
        self.storageURL = storageURL
        load()
    }

    /// Non-expired items ordered by pinned → breaking → urgent → normal → newest first.
    public var activeItems: [TickerItem] {
        let now = Date()
        return items
            .filter { !$0.isExpired(at: now) }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                if lhs.priority.sortRank != rhs.priority.sortRank {
                    return lhs.priority.sortRank < rhs.priority.sortRank
                }
                return lhs.createdAt > rhs.createdAt
            }
    }

    public var distinctSources: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in activeItems {
            if seen.insert(item.source).inserted {
                result.append(item.source)
            }
        }
        return result
    }

    @discardableResult
    public func post(
        text: String,
        source: String = "Tiago",
        category: String? = nil,
        priority: TickerPriority = .normal,
        urlString: String? = nil,
        ttlMinutes: Int? = nil,
        pinned: Bool = false
    ) -> TickerItem? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        let now = Date()
        let expiresAt: Date?
        if pinned {
            expiresAt = nil
        } else if let ttl = ttlMinutes, ttl > 0 {
            expiresAt = now.addingTimeInterval(TimeInterval(ttl * 60))
        } else {
            expiresAt = nil
        }

        let item = TickerItem(
            text: cleaned,
            source: source,
            category: category,
            priority: priority,
            urlString: urlString,
            createdAt: now,
            expiresAt: expiresAt,
            isPinned: pinned
        )

        items.insert(item, at: 0)
        if items.count > Self.maxStoredItems {
            items = Array(items.prefix(Self.maxStoredItems))
        }
        save()
        return item
    }

    @discardableResult
    public func dismiss(id: UUID) -> Bool {
        let before = items.count
        items.removeAll(where: { $0.id == id })
        let removed = items.count != before
        if removed { save() }
        return removed
    }

    public func togglePin(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isPinned.toggle()
        if items[idx].isPinned {
            items[idx].expiresAt = nil
        }
        save()
    }

    @discardableResult
    public func clear(keepPinned: Bool = false) -> Int {
        let before = items.count
        if keepPinned {
            items.removeAll(where: { !$0.isPinned })
        } else {
            items.removeAll()
        }
        let removed = before - items.count
        if removed > 0 { save() }
        return removed
    }

    public func pruneExpired(now: Date = Date()) {
        let before = items.count
        items.removeAll(where: { $0.isExpired(at: now) })
        if items.count != before {
            save()
        }
    }

    public func reload() {
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL) else {
            items = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([TickerItem].self, from: data) {
            items = decoded
        } else {
            items = []
        }
    }

    private func save() {
        let fm = FileManager.default
        let dir = storageURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(items) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
