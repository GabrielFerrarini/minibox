import AppKit
import Foundation
import Observation
import SwiftUI

// MARK: - Brand Accent & Scoped Preference Keys (Rule R06)

public enum TickerTheme {
    /// Refined Broadcast Slate-Sky accent for MiniBox sidebar & defaults.
    public static let accent = Color(red: 0.24, green: 0.62, blue: 0.88)
    public static let accentDeep = Color(red: 0.14, green: 0.46, blue: 0.72)
    public static let breaking = Color(red: 0.88, green: 0.31, blue: 0.25)
    public static let urgent = Color(red: 0.90, green: 0.60, blue: 0.18)
}

public enum TickerDefaultsKey {
    public static let hudVisible = "minibox.ticker.hudVisible"
    public static let position = "minibox.ticker.position"
    public static let speed = "minibox.ticker.speed"
    public static let opacity = "minibox.ticker.opacity"
    public static let pauseOnHover = "minibox.ticker.pauseOnHover"
    public static let autoShowOnIncoming = "minibox.ticker.autoShowOnIncoming"
    public static let appearanceTheme = "minibox.ticker.appearanceTheme"
    public static let accentSwatch = "minibox.ticker.accentSwatch"
    public static let fontStyle = "minibox.ticker.fontStyle"
    public static let fontSize = "minibox.ticker.fontSize"
    public static let density = "minibox.ticker.density"
    public static let cornerRadius = "minibox.ticker.cornerRadius"
    public static let displayMode = "minibox.ticker.displayMode"
    public static let direction = "minibox.ticker.direction"
    public static let focusFilter = "minibox.ticker.focusFilter"
    public static let calmIntervalSeconds = "minibox.ticker.calmIntervalSeconds"
    public static let floatingWidthFraction = "minibox.ticker.floatingWidthFraction"
    public static let customOriginX = "minibox.ticker.customOriginX"
    public static let customOriginY = "minibox.ticker.customOriginY"
    public static let customWidth = "minibox.ticker.customWidth"
    public static let hasCustomFrame = "minibox.ticker.hasCustomFrame"
    public static let mutedChannels = "minibox.ticker.mutedChannels"
    public static let showTimestamps = "minibox.ticker.showTimestamps"
    public static let showSourceBadges = "minibox.ticker.showSourceBadges"
    public static let mcpEnabled = "minibox.ticker.mcpEnabled"
    public static let mcpPort = "minibox.ticker.mcpPort"
    public static let allowExternalBind = "minibox.ticker.allowExternalBind"
    public static let requireAuthToken = "minibox.ticker.requireAuthToken"
    public static let authToken = "minibox.ticker.authToken"
}

// MARK: - Studio Visual Themes & Typography

public enum TickerAppearanceTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case obsidianGlass = "obsidian_glass"
    case frostedLight = "frosted_light"
    case adaptiveSystem = "adaptive_system"
    case notchRibbon = "notch_ribbon"
    case amberTerminal = "amber_terminal"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .obsidianGlass: return "Obsidian Glass"
        case .frostedLight: return "Frosted Light"
        case .adaptiveSystem: return "Adaptive macOS"
        case .notchRibbon: return "Notch Ribbon"
        case .amberTerminal: return "Amber Studio"
        }
    }

    public var subtitle: String {
        switch self {
        case .obsidianGlass: return "Smoked translucent dark glass that melts into dark desktops."
        case .frostedLight: return "Crisp Apple light vibrancy with soft ink typography."
        case .adaptiveSystem: return "Automatically adapts to macOS Light & Dark Mode."
        case .notchRibbon: return "Matte obsidian edge-to-edge bezel strip."
        case .amberTerminal: return "Warm low-glare graphite with soft amber parchment text."
        }
    }

    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .obsidianGlass, .notchRibbon, .amberTerminal: return .dark
        case .frostedLight: return .light
        case .adaptiveSystem: return nil
        }
    }

    public var previewBackground: Color {
        switch self {
        case .obsidianGlass: return Color(red: 0.10, green: 0.11, blue: 0.13)
        case .frostedLight: return Color(red: 0.94, green: 0.95, blue: 0.96)
        case .adaptiveSystem: return Color(red: 0.45, green: 0.47, blue: 0.52)
        case .notchRibbon: return Color(red: 0.04, green: 0.04, blue: 0.05)
        case .amberTerminal: return Color(red: 0.11, green: 0.10, blue: 0.08)
        }
    }

    public var previewForeground: Color {
        switch self {
        case .obsidianGlass: return Color(white: 0.93)
        case .frostedLight: return Color(white: 0.14)
        case .adaptiveSystem: return Color.white
        case .notchRibbon: return Color(white: 0.92)
        case .amberTerminal: return Color(red: 0.95, green: 0.85, blue: 0.66)
        }
    }
}

public enum TickerAccentSwatch: String, CaseIterable, Identifiable, Codable, Sendable {
    case titanium
    case sage
    case indigo
    case amber
    case coral
    case sky

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .titanium: return "Titanium"
        case .sage: return "Sage"
        case .indigo: return "Indigo"
        case .amber: return "Amber"
        case .coral: return "Coral"
        case .sky: return "Sky"
        }
    }

    /// Muted, tasteful Apple-grade palette — refined and calm, never harsh neon.
    public var color: Color {
        switch self {
        case .titanium: return Color(red: 0.62, green: 0.66, blue: 0.72)
        case .sage: return Color(red: 0.34, green: 0.72, blue: 0.58)
        case .indigo: return Color(red: 0.46, green: 0.53, blue: 0.92)
        case .amber: return Color(red: 0.88, green: 0.64, blue: 0.28)
        case .coral: return Color(red: 0.88, green: 0.44, blue: 0.38)
        case .sky: return Color(red: 0.32, green: 0.68, blue: 0.88)
        }
    }
}

public enum TickerFontStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case sans
    case mono
    case serif

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sans: return "SF Pro"
        case .mono: return "SF Mono"
        case .serif: return "Editorial Serif"
        }
    }

    public var fontDesign: Font.Design {
        switch self {
        case .sans: return .default
        case .mono: return .monospaced
        case .serif: return .serif
        }
    }
}

public enum TickerDensity: String, CaseIterable, Identifiable, Codable, Sendable {
    case slim
    case compact
    case editorial

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .slim: return "Slim"
        case .compact: return "Compact"
        case .editorial: return "Editorial"
        }
    }

    public var barHeight: CGFloat {
        switch self {
        case .slim: return 28
        case .compact: return 34
        case .editorial: return 44
        }
    }
}

public enum TickerDisplayMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case scroll
    case calmFade

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .scroll: return "Smooth Scroll"
        case .calmFade: return "Calm Fade"
        }
    }
}

public enum TickerDirection: String, CaseIterable, Identifiable, Codable, Sendable {
    case rightToLeft = "rtl"
    case leftToRight = "ltr"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rightToLeft: return "Right → Left"
        case .leftToRight: return "Left → Right"
        }
    }
}

public enum TickerFocusFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all
    case breakingAndPinned = "breaking"
    case unreadOnly = "unread"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return "All"
        case .breakingAndPinned: return "Breaking & Pinned"
        case .unreadOnly: return "Unread"
        }
    }

    public var shortLabel: String {
        switch self {
        case .all: return "ALL"
        case .breakingAndPinned: return "FOCUS"
        case .unreadOnly: return "UNREAD"
        }
    }

    public var next: TickerFocusFilter {
        switch self {
        case .all: return .breakingAndPinned
        case .breakingAndPinned: return .unreadOnly
        case .unreadOnly: return .all
        }
    }
}

// MARK: - Core Enums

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
        case .top: return "Top Edge"
        case .bottom: return "Bottom Edge"
        case .floating: return "Free Float"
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
        case .slow: return "Calm"
        case .normal: return "Smooth"
        case .fast: return "Brisk"
        }
    }

    public var shortLabel: String {
        switch self {
        case .slow: return "0.7×"
        case .normal: return "1.0×"
        case .fast: return "1.5×"
        }
    }

    /// Horizontal marquee velocity in points per second.
    public var pointsPerSecond: Double {
        switch self {
        case .slow: return 36
        case .normal: return 58
        case .fast: return 92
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
    case board = "Board"
    case design = "Design"
    case feeds = "Feeds"
    case mcp = "MCP"

    public var id: String { rawValue }
}

// MARK: - Rich News Item Model (Backwards-Compatible Codable)

public struct TickerItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var text: String
    public var details: String?
    public var source: String
    public var channel: String
    public var category: String?
    public var priority: TickerPriority
    public var urlString: String?
    public var dedupeKey: String?
    public var symbolName: String?
    public let createdAt: Date
    public var updatedAt: Date
    public var expiresAt: Date?
    public var isPinned: Bool
    public var isRead: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        details: String? = nil,
        source: String = "Tiago",
        channel: String = "general",
        category: String? = nil,
        priority: TickerPriority = .normal,
        urlString: String? = nil,
        dedupeKey: String? = nil,
        symbolName: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        expiresAt: Date? = nil,
        isPinned: Bool = false,
        isRead: Bool = false
    ) {
        self.id = id
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedDetails = details?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.details = (cleanedDetails?.isEmpty == false) ? cleanedDetails : nil
        let cleanedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        self.source = cleanedSource.isEmpty ? "Board" : cleanedSource
        let cleanedChannel = Self.normalizeChannel(channel)
        self.channel = cleanedChannel
        let cleanedCat = category?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.category = (cleanedCat?.isEmpty == false) ? cleanedCat : nil
        self.priority = priority
        let cleanedURL = urlString?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.urlString = (cleanedURL?.isEmpty == false) ? cleanedURL : nil
        let cleanedKey = dedupeKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.dedupeKey = (cleanedKey?.isEmpty == false) ? cleanedKey : nil
        let cleanedSymbol = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.symbolName = (cleanedSymbol?.isEmpty == false) ? cleanedSymbol : nil
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.expiresAt = expiresAt
        self.isPinned = isPinned
        self.isRead = isRead
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, details, source, channel, category, priority, urlString
        case dedupeKey, symbolName, createdAt, updatedAt, expiresAt, isPinned, isRead
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.text = try c.decode(String.self, forKey: .text)
        self.details = try c.decodeIfPresent(String.self, forKey: .details)
        self.source = try c.decodeIfPresent(String.self, forKey: .source) ?? "Board"
        self.channel = Self.normalizeChannel(try c.decodeIfPresent(String.self, forKey: .channel))
        self.category = try c.decodeIfPresent(String.self, forKey: .category)
        self.priority = try c.decodeIfPresent(TickerPriority.self, forKey: .priority) ?? .normal
        self.urlString = try c.decodeIfPresent(String.self, forKey: .urlString)
        self.dedupeKey = try c.decodeIfPresent(String.self, forKey: .dedupeKey)
        self.symbolName = try c.decodeIfPresent(String.self, forKey: .symbolName)
        let created = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.createdAt = created
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? created
        self.expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        self.isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        self.isRead = try c.decodeIfPresent(Bool.self, forKey: .isRead) ?? false
    }

    public static func normalizeChannel(_ raw: String?) -> String {
        guard let raw else { return "general" }
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
        return cleaned.isEmpty ? "general" : cleaned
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
        let seconds = max(0, Int(Date().timeIntervalSince(updatedAt)))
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
            "channel": channel,
            "priority": priority.rawValue,
            "pinned": isPinned,
            "read": isRead,
            "created_at": ISO8601DateFormatter().string(from: createdAt),
            "updated_at": ISO8601DateFormatter().string(from: updatedAt)
        ]
        if let details { dict["details"] = details }
        if let category { dict["category"] = category }
        if let urlString { dict["url"] = urlString }
        if let dedupeKey { dict["dedupe_key"] = dedupeKey }
        if let symbolName { dict["symbol"] = symbolName }
        if let expiresAt { dict["expires_at"] = ISO8601DateFormatter().string(from: expiresAt) }
        return dict
    }
}

// MARK: - RSS / Atom Feed Subscriptions

public struct TickerFeedSubscription: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var urlString: String
    public var channel: String
    public var refreshMinutes: Int
    public var maxItems: Int
    public var isEnabled: Bool
    public var lastFetchedAt: Date?
    public var lastError: String?
    public var lastItemCount: Int

    public init(
        id: UUID = UUID(),
        name: String,
        urlString: String,
        channel: String = "news",
        refreshMinutes: Int = 15,
        maxItems: Int = 6,
        isEnabled: Bool = true,
        lastFetchedAt: Date? = nil,
        lastError: String? = nil,
        lastItemCount: Int = 0
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.urlString = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        self.channel = TickerItem.normalizeChannel(channel)
        self.refreshMinutes = max(5, min(refreshMinutes, 240))
        self.maxItems = max(1, min(maxItems, 20))
        self.isEnabled = isEnabled
        self.lastFetchedAt = lastFetchedAt
        self.lastError = lastError
        self.lastItemCount = lastItemCount
    }

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "id": id.uuidString,
            "name": name,
            "url": urlString,
            "channel": channel,
            "refresh_minutes": refreshMinutes,
            "max_items": maxItems,
            "enabled": isEnabled,
            "last_item_count": lastItemCount
        ]
        if let lastFetchedAt {
            dict["last_fetched_at"] = ISO8601DateFormatter().string(from: lastFetchedAt)
        }
        if let lastError {
            dict["last_error"] = lastError
        }
        return dict
    }

    public static let starterPresets: [TickerFeedSubscription] = [
        TickerFeedSubscription(
            name: "Hacker News",
            urlString: "https://hnrss.org/frontpage?count=6",
            channel: "tech-news",
            refreshMinutes: 15,
            maxItems: 6
        ),
        TickerFeedSubscription(
            name: "GitHub Status",
            urlString: "https://www.githubstatus.com/history.atom",
            channel: "status",
            refreshMinutes: 10,
            maxItems: 4
        ),
        TickerFeedSubscription(
            name: "Lobsters",
            urlString: "https://lobste.rs/rss",
            channel: "tech-news",
            refreshMinutes: 20,
            maxItems: 5
        ),
        TickerFeedSubscription(
            name: "Swift.org",
            urlString: "https://www.swift.org/atom.xml",
            channel: "swift",
            refreshMinutes: 60,
            maxItems: 4
        )
    ]
}

// MARK: - Scoped Configuration Store (Rule R06)

@MainActor
@Observable
public final class TickerConfigStore {
    public static let shared = TickerConfigStore()

    public nonisolated static let defaultPort: Int = 4789
    public nonisolated static let defaultOpacity: Double = 0.78
    public nonisolated static let defaultFontSize: Double = 12.5
    public nonisolated static let defaultCornerRadius: Double = 12.0
    public nonisolated static let defaultFloatingWidthFraction: Double = 0.66
    public nonisolated static let defaultCalmIntervalSeconds: Double = 6.0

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
            let clamped = min(max(opacity, 0.25), 1.0)
            if clamped != opacity {
                opacity = clamped
                return
            }
            defaults.set(clamped, forKey: TickerDefaultsKey.opacity)
        }
    }

    public var appearanceTheme: TickerAppearanceTheme {
        didSet { defaults.set(appearanceTheme.rawValue, forKey: TickerDefaultsKey.appearanceTheme) }
    }

    public var accentSwatch: TickerAccentSwatch {
        didSet { defaults.set(accentSwatch.rawValue, forKey: TickerDefaultsKey.accentSwatch) }
    }

    public var fontStyle: TickerFontStyle {
        didSet { defaults.set(fontStyle.rawValue, forKey: TickerDefaultsKey.fontStyle) }
    }

    public var fontSize: Double {
        didSet {
            let clamped = min(max(fontSize, 10.5), 16.5)
            if clamped != fontSize {
                fontSize = clamped
                return
            }
            defaults.set(clamped, forKey: TickerDefaultsKey.fontSize)
        }
    }

    public var density: TickerDensity {
        didSet { defaults.set(density.rawValue, forKey: TickerDefaultsKey.density) }
    }

    public var cornerRadius: Double {
        didSet {
            let clamped = min(max(cornerRadius, 0), 22)
            if clamped != cornerRadius {
                cornerRadius = clamped
                return
            }
            defaults.set(clamped, forKey: TickerDefaultsKey.cornerRadius)
        }
    }

    public var displayMode: TickerDisplayMode {
        didSet { defaults.set(displayMode.rawValue, forKey: TickerDefaultsKey.displayMode) }
    }

    public var direction: TickerDirection {
        didSet { defaults.set(direction.rawValue, forKey: TickerDefaultsKey.direction) }
    }

    public var focusFilter: TickerFocusFilter {
        didSet { defaults.set(focusFilter.rawValue, forKey: TickerDefaultsKey.focusFilter) }
    }

    public var calmIntervalSeconds: Double {
        didSet {
            let clamped = min(max(calmIntervalSeconds, 3.0), 15.0)
            if clamped != calmIntervalSeconds {
                calmIntervalSeconds = clamped
                return
            }
            defaults.set(clamped, forKey: TickerDefaultsKey.calmIntervalSeconds)
        }
    }

    public var floatingWidthFraction: Double {
        didSet {
            let clamped = min(max(floatingWidthFraction, 0.35), 0.98)
            if clamped != floatingWidthFraction {
                floatingWidthFraction = clamped
                return
            }
            defaults.set(clamped, forKey: TickerDefaultsKey.floatingWidthFraction)
        }
    }

    public var customOriginX: Double {
        didSet { defaults.set(customOriginX, forKey: TickerDefaultsKey.customOriginX) }
    }

    public var customOriginY: Double {
        didSet { defaults.set(customOriginY, forKey: TickerDefaultsKey.customOriginY) }
    }

    public var customWidth: Double {
        didSet { defaults.set(customWidth, forKey: TickerDefaultsKey.customWidth) }
    }

    public var hasCustomFrame: Bool {
        didSet { defaults.set(hasCustomFrame, forKey: TickerDefaultsKey.hasCustomFrame) }
    }

    public var mutedChannels: Set<String> {
        didSet {
            defaults.set(Array(mutedChannels).sorted(), forKey: TickerDefaultsKey.mutedChannels)
        }
    }

    public var showTimestamps: Bool {
        didSet { defaults.set(showTimestamps, forKey: TickerDefaultsKey.showTimestamps) }
    }

    public var showSourceBadges: Bool {
        didSet { defaults.set(showSourceBadges, forKey: TickerDefaultsKey.showSourceBadges) }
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

        self.isHUDVisible = defaults.object(forKey: TickerDefaultsKey.hudVisible) != nil
            ? defaults.bool(forKey: TickerDefaultsKey.hudVisible)
            : false

        self.position = defaults.string(forKey: TickerDefaultsKey.position)
            .flatMap(TickerPosition.init(rawValue:)) ?? .top

        self.speed = defaults.string(forKey: TickerDefaultsKey.speed)
            .flatMap(TickerSpeed.init(rawValue:)) ?? .normal

        if defaults.object(forKey: TickerDefaultsKey.opacity) != nil {
            let val = defaults.double(forKey: TickerDefaultsKey.opacity)
            self.opacity = val > 0 ? min(max(val, 0.25), 1.0) : Self.defaultOpacity
        } else {
            self.opacity = Self.defaultOpacity
        }

        self.appearanceTheme = defaults.string(forKey: TickerDefaultsKey.appearanceTheme)
            .flatMap(TickerAppearanceTheme.init(rawValue:)) ?? .obsidianGlass

        self.accentSwatch = defaults.string(forKey: TickerDefaultsKey.accentSwatch)
            .flatMap(TickerAccentSwatch.init(rawValue:)) ?? .titanium

        self.fontStyle = defaults.string(forKey: TickerDefaultsKey.fontStyle)
            .flatMap(TickerFontStyle.init(rawValue:)) ?? .sans

        if defaults.object(forKey: TickerDefaultsKey.fontSize) != nil {
            let sz = defaults.double(forKey: TickerDefaultsKey.fontSize)
            self.fontSize = sz > 0 ? min(max(sz, 10.5), 16.5) : Self.defaultFontSize
        } else {
            self.fontSize = Self.defaultFontSize
        }

        self.density = defaults.string(forKey: TickerDefaultsKey.density)
            .flatMap(TickerDensity.init(rawValue:)) ?? .compact

        if defaults.object(forKey: TickerDefaultsKey.cornerRadius) != nil {
            self.cornerRadius = min(max(defaults.double(forKey: TickerDefaultsKey.cornerRadius), 0), 22)
        } else {
            self.cornerRadius = Self.defaultCornerRadius
        }

        self.displayMode = defaults.string(forKey: TickerDefaultsKey.displayMode)
            .flatMap(TickerDisplayMode.init(rawValue:)) ?? .scroll

        self.direction = defaults.string(forKey: TickerDefaultsKey.direction)
            .flatMap(TickerDirection.init(rawValue:)) ?? .rightToLeft

        self.focusFilter = defaults.string(forKey: TickerDefaultsKey.focusFilter)
            .flatMap(TickerFocusFilter.init(rawValue:)) ?? .all

        if defaults.object(forKey: TickerDefaultsKey.calmIntervalSeconds) != nil {
            let v = defaults.double(forKey: TickerDefaultsKey.calmIntervalSeconds)
            self.calmIntervalSeconds = v > 0 ? min(max(v, 3.0), 15.0) : Self.defaultCalmIntervalSeconds
        } else {
            self.calmIntervalSeconds = Self.defaultCalmIntervalSeconds
        }

        if defaults.object(forKey: TickerDefaultsKey.floatingWidthFraction) != nil {
            let f = defaults.double(forKey: TickerDefaultsKey.floatingWidthFraction)
            self.floatingWidthFraction = f > 0 ? min(max(f, 0.35), 0.98) : Self.defaultFloatingWidthFraction
        } else {
            self.floatingWidthFraction = Self.defaultFloatingWidthFraction
        }

        self.customOriginX = defaults.double(forKey: TickerDefaultsKey.customOriginX)
        self.customOriginY = defaults.double(forKey: TickerDefaultsKey.customOriginY)
        self.customWidth = defaults.double(forKey: TickerDefaultsKey.customWidth)
        self.hasCustomFrame = defaults.bool(forKey: TickerDefaultsKey.hasCustomFrame)

        let savedMuted = defaults.stringArray(forKey: TickerDefaultsKey.mutedChannels) ?? []
        self.mutedChannels = Set(savedMuted.map { TickerItem.normalizeChannel($0) })

        self.showTimestamps = defaults.object(forKey: TickerDefaultsKey.showTimestamps) != nil
            ? defaults.bool(forKey: TickerDefaultsKey.showTimestamps)
            : true

        self.showSourceBadges = defaults.object(forKey: TickerDefaultsKey.showSourceBadges) != nil
            ? defaults.bool(forKey: TickerDefaultsKey.showSourceBadges)
            : true

        self.pauseOnHover = defaults.object(forKey: TickerDefaultsKey.pauseOnHover) != nil
            ? defaults.bool(forKey: TickerDefaultsKey.pauseOnHover)
            : true

        self.autoShowOnIncoming = defaults.object(forKey: TickerDefaultsKey.autoShowOnIncoming) != nil
            ? defaults.bool(forKey: TickerDefaultsKey.autoShowOnIncoming)
            : true

        self.mcpEnabled = defaults.object(forKey: TickerDefaultsKey.mcpEnabled) != nil
            ? defaults.bool(forKey: TickerDefaultsKey.mcpEnabled)
            : true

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

    public func isChannelMuted(_ channel: String) -> Bool {
        mutedChannels.contains(TickerItem.normalizeChannel(channel))
    }

    public func setChannelMuted(_ channel: String, muted: Bool) {
        let normalized = TickerItem.normalizeChannel(channel)
        var copy = mutedChannels
        if muted {
            copy.insert(normalized)
        } else {
            copy.remove(normalized)
        }
        mutedChannels = copy
    }

    public func toggleChannelMuted(_ channel: String) {
        setChannelMuted(channel, muted: !isChannelMuted(channel))
    }

    public func saveCustomFrame(_ frame: NSRect) {
        customOriginX = Double(frame.origin.x)
        customOriginY = Double(frame.origin.y)
        customWidth = Double(frame.size.width)
        hasCustomFrame = true
    }

    public func clearCustomFrame() {
        hasCustomFrame = false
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
          -d '{"text":"Deploy #412 live — p99 down 38%","details":"Canary passed on 100% traffic with zero 5xx errors.","source":"CI","channel":"deploys","priority":"breaking","dedupe_key":"deploy-412"}'
        """
    }

    public func resetDefaults() {
        position = .top
        speed = .normal
        opacity = Self.defaultOpacity
        appearanceTheme = .obsidianGlass
        accentSwatch = .titanium
        fontStyle = .sans
        fontSize = Self.defaultFontSize
        density = .compact
        cornerRadius = Self.defaultCornerRadius
        displayMode = .scroll
        direction = .rightToLeft
        focusFilter = .all
        calmIntervalSeconds = Self.defaultCalmIntervalSeconds
        floatingWidthFraction = Self.defaultFloatingWidthFraction
        hasCustomFrame = false
        mutedChannels = []
        showTimestamps = true
        showSourceBadges = true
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

// MARK: - Persistent Ticker Board + Feeds Store

public struct TickerPostOutcome: Equatable, Sendable {
    public let item: TickerItem
    public let wasUpdated: Bool

    public init(item: TickerItem, wasUpdated: Bool) {
        self.item = item
        self.wasUpdated = wasUpdated
    }
}

@MainActor
@Observable
public final class TickerStore {
    public static let shared = TickerStore()

    public nonisolated static let maxStoredItems = 150

    public private(set) var items: [TickerItem] = []
    public private(set) var feeds: [TickerFeedSubscription] = []
    public let storageURL: URL
    public let feedsStorageURL: URL

    public static var defaultStorageURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("MiniBox", isDirectory: true)
            .appendingPathComponent("ticker-board.json", isDirectory: false)
    }

    public init(
        storageURL: URL = TickerStore.defaultStorageURL,
        feedsStorageURL: URL? = nil
    ) {
        self.storageURL = storageURL
        self.feedsStorageURL = feedsStorageURL ?? storageURL
            .deletingLastPathComponent()
            .appendingPathComponent("ticker-feeds.json", isDirectory: false)
        load()
        loadFeeds()
    }

    /// Non-expired items ordered by pinned → breaking → urgent → normal → newest updated first.
    public var activeItems: [TickerItem] {
        let now = Date()
        return items
            .filter { !$0.isExpired(at: now) }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                if lhs.priority.sortRank != rhs.priority.sortRank {
                    return lhs.priority.sortRank < rhs.priority.sortRank
                }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    /// Items visible on the HUD after applying muted channels and focus filter.
    public func visibleItems(
        mutedChannels: Set<String>,
        focusFilter: TickerFocusFilter
    ) -> [TickerItem] {
        activeItems.filter { item in
            if mutedChannels.contains(item.channel) { return false }
            switch focusFilter {
            case .all:
                return true
            case .breakingAndPinned:
                return item.isPinned || item.priority == .breaking || item.priority == .urgent
            case .unreadOnly:
                return !item.isRead
            }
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

    public var distinctChannels: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in activeItems {
            if seen.insert(item.channel).inserted {
                result.append(item.channel)
            }
        }
        for feed in feeds {
            if seen.insert(feed.channel).inserted {
                result.append(feed.channel)
            }
        }
        return result
    }

    public func itemCount(inChannel channel: String) -> Int {
        let norm = TickerItem.normalizeChannel(channel)
        return activeItems.filter { $0.channel == norm }.count
    }

    /// Posts a new headline, or updates an existing item in place when `dedupeKey` matches!
    @discardableResult
    public func postWithOutcome(
        text: String,
        details: String? = nil,
        source: String = "Tiago",
        channel: String = "general",
        category: String? = nil,
        priority: TickerPriority = .normal,
        urlString: String? = nil,
        dedupeKey: String? = nil,
        symbolName: String? = nil,
        ttlMinutes: Int? = nil,
        pinned: Bool = false
    ) -> TickerPostOutcome? {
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

        let cleanedKey = dedupeKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let key = cleanedKey, !key.isEmpty,
           let existingIdx = items.firstIndex(where: { $0.dedupeKey == key }) {
            var existing = items[existingIdx]
            existing.text = cleaned
            if let details { existing.details = details.trimmingCharacters(in: .whitespacesAndNewlines) }
            let cleanedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanedSource.isEmpty { existing.source = cleanedSource }
            existing.channel = TickerItem.normalizeChannel(channel)
            if let category { existing.category = category }
            existing.priority = priority
            if let urlString { existing.urlString = urlString }
            if let symbolName { existing.symbolName = symbolName }
            existing.updatedAt = now
            existing.expiresAt = expiresAt ?? existing.expiresAt
            if pinned { existing.isPinned = true }
            existing.isRead = false
            items[existingIdx] = existing
            save()
            return TickerPostOutcome(item: existing, wasUpdated: true)
        }

        let item = TickerItem(
            text: cleaned,
            details: details,
            source: source,
            channel: channel,
            category: category,
            priority: priority,
            urlString: urlString,
            dedupeKey: cleanedKey,
            symbolName: symbolName,
            createdAt: now,
            updatedAt: now,
            expiresAt: expiresAt,
            isPinned: pinned,
            isRead: false
        )

        items.insert(item, at: 0)
        if items.count > Self.maxStoredItems {
            items = Array(items.prefix(Self.maxStoredItems))
        }
        save()
        return TickerPostOutcome(item: item, wasUpdated: false)
    }

    /// Backwards-compatible post helper returning the posted/updated `TickerItem`.
    @discardableResult
    public func post(
        text: String,
        details: String? = nil,
        source: String = "Tiago",
        channel: String = "general",
        category: String? = nil,
        priority: TickerPriority = .normal,
        urlString: String? = nil,
        dedupeKey: String? = nil,
        symbolName: String? = nil,
        ttlMinutes: Int? = nil,
        pinned: Bool = false
    ) -> TickerItem? {
        postWithOutcome(
            text: text,
            details: details,
            source: source,
            channel: channel,
            category: category,
            priority: priority,
            urlString: urlString,
            dedupeKey: dedupeKey,
            symbolName: symbolName,
            ttlMinutes: ttlMinutes,
            pinned: pinned
        )?.item
    }

    @discardableResult
    public func updateItem(
        id: UUID? = nil,
        dedupeKey: String? = nil,
        text: String? = nil,
        details: String? = nil,
        priority: TickerPriority? = nil,
        channel: String? = nil,
        urlString: String? = nil,
        pinned: Bool? = nil,
        isRead: Bool? = nil
    ) -> TickerItem? {
        let index: Int?
        if let id {
            index = items.firstIndex(where: { $0.id == id })
        } else if let dedupeKey, !dedupeKey.isEmpty {
            index = items.firstIndex(where: { $0.dedupeKey == dedupeKey })
        } else {
            index = nil
        }
        guard let idx = index else { return nil }

        var item = items[idx]
        if let text {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { item.text = trimmed }
        }
        if let details {
            let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
            item.details = trimmed.isEmpty ? nil : trimmed
        }
        if let priority { item.priority = priority }
        if let channel { item.channel = TickerItem.normalizeChannel(channel) }
        if let urlString {
            let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
            item.urlString = trimmed.isEmpty ? nil : trimmed
        }
        if let pinned {
            item.isPinned = pinned
            if pinned { item.expiresAt = nil }
        }
        if let isRead { item.isRead = isRead }
        item.updatedAt = Date()
        items[idx] = item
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

    @discardableResult
    public func dismiss(dedupeKey: String) -> Bool {
        let before = items.count
        items.removeAll(where: { $0.dedupeKey == dedupeKey })
        let removed = items.count != before
        if removed { save() }
        return removed
    }

    public func markRead(id: UUID, isRead: Bool = true) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isRead = isRead
        save()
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
    public func clear(keepPinned: Bool = false, channel: String? = nil) -> Int {
        let before = items.count
        let normalizedChannel = channel.map { TickerItem.normalizeChannel($0) }
        items.removeAll { item in
            if keepPinned && item.isPinned { return false }
            if let targetChannel = normalizedChannel, item.channel != targetChannel { return false }
            return true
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

    // MARK: - Feed Subscriptions Management

    @discardableResult
    public func addFeed(_ feed: TickerFeedSubscription) -> TickerFeedSubscription {
        if let existingIdx = feeds.firstIndex(where: { $0.urlString.lowercased() == feed.urlString.lowercased() }) {
            feeds[existingIdx] = feed
            saveFeeds()
            return feed
        }
        feeds.append(feed)
        saveFeeds()
        return feed
    }

    @discardableResult
    public func removeFeed(id: UUID) -> Bool {
        let before = feeds.count
        feeds.removeAll(where: { $0.id == id })
        let removed = feeds.count != before
        if removed { saveFeeds() }
        return removed
    }

    public func toggleFeed(id: UUID) {
        guard let idx = feeds.firstIndex(where: { $0.id == id }) else { return }
        feeds[idx].isEnabled.toggle()
        saveFeeds()
    }

    public func updateFeedFetchStatus(id: UUID, itemCount: Int, error: String?) {
        guard let idx = feeds.firstIndex(where: { $0.id == id }) else { return }
        feeds[idx].lastFetchedAt = Date()
        feeds[idx].lastItemCount = itemCount
        feeds[idx].lastError = error
        saveFeeds()
    }

    public func reload() {
        load()
        loadFeeds()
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

    private func loadFeeds() {
        guard let data = try? Data(contentsOf: feedsStorageURL) else {
            feeds = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([TickerFeedSubscription].self, from: data) {
            feeds = decoded
        } else {
            feeds = []
        }
    }

    private func saveFeeds() {
        let fm = FileManager.default
        let dir = feedsStorageURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(feeds) {
            try? data.write(to: feedsStorageURL, options: .atomic)
        }
    }
}
