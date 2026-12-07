import Foundation
import Observation

@MainActor
@Observable
public final class MiniAppRegistry {
    public private(set) var apps: [any MiniApp] = []
    public private(set) var disabledIDs: Set<String> = []
    public private(set) var customHotkeys: [String: HotkeyDescriptor] = [:]
    public private(set) var clearedHotkeyIDs: Set<String> = []
    public private(set) var hotkeyActiveByID: [String: Bool] = [:]
    public private(set) var recentAppIDs: [String] = []

    /// Callback invoked when a windowed mini-app should open in a standalone window.
    public var onOpenStandaloneWindow: (@MainActor (any MiniApp) -> Void)?

    private let defaults: UserDefaults
    private let hotkeyManager: HotkeyManager?

    private static let disabledKey = "minibox.disabledAppIDs"
    private static let hotkeysKey = "minibox.customHotkeys"
    private static let clearedHotkeysKey = "minibox.clearedHotkeys"
    private static let recentKey = "minibox.recentAppIDs"

    public init(defaults: UserDefaults = .standard, registerSystemHotkeys: Bool = true) {
        self.defaults = defaults
        self.hotkeyManager = registerSystemHotkeys ? HotkeyManager.shared : nil
        loadPersistedState()
    }

    public func register(_ app: any MiniApp) {
        guard !apps.contains(where: { $0.id == app.id }) else { return }
        apps.append(app)
        syncHotkey(for: app)
    }

    public func app(withID id: String) -> (any MiniApp)? {
        apps.first(where: { $0.id == id })
    }

    public var enabledApps: [any MiniApp] {
        apps.filter { isEnabled($0.id) }
    }

    public func isEnabled(_ appID: String) -> Bool {
        !disabledIDs.contains(appID)
    }

    public func setEnabled(_ enabled: Bool, for appID: String) {
        if enabled {
            disabledIDs.remove(appID)
        } else {
            disabledIDs.insert(appID)
        }
        persistState()
        if let app = app(withID: appID) {
            syncHotkey(for: app)
        }
    }

    public func hotkey(for app: any MiniApp) -> HotkeyDescriptor? {
        if clearedHotkeyIDs.contains(app.id) {
            return nil
        }
        return customHotkeys[app.id] ?? app.defaultHotkey
    }

    public func setHotkey(_ hotkey: HotkeyDescriptor?, for appID: String) {
        if let hotkey {
            customHotkeys[appID] = hotkey
            clearedHotkeyIDs.remove(appID)
        } else {
            customHotkeys.removeValue(forKey: appID)
            clearedHotkeyIDs.insert(appID)
        }
        persistState()
        if let app = app(withID: appID) {
            syncHotkey(for: app)
        }
    }

    public func resetHotkey(for appID: String) {
        customHotkeys.removeValue(forKey: appID)
        clearedHotkeyIDs.remove(appID)
        persistState()
        if let app = app(withID: appID) {
            syncHotkey(for: app)
        }
    }

    public func launch(_ appID: String) {
        guard let app = app(withID: appID), isEnabled(appID) else { return }
        recordRecent(appID)
        if app.supportsStandaloneWindow {
            onOpenStandaloneWindow?(app)
        }
        app.triggerPrimaryAction()
    }

    /// Supports URL triggers such as `minibox://run/snapshot`.
    @discardableResult
    public func handleURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "minibox" else { return false }
        let host = url.host?.lowercased()
        let pathComponent = url.pathComponents.dropFirst().first
        if host == "run", let appID = pathComponent, app(withID: appID) != nil {
            launch(appID)
            return true
        }
        if let host, app(withID: host) != nil {
            launch(host)
            return true
        }
        return false
    }

    private func recordRecent(_ appID: String) {
        recentAppIDs.removeAll(where: { $0 == appID })
        recentAppIDs.insert(appID, at: 0)
        if recentAppIDs.count > 10 {
            recentAppIDs = Array(recentAppIDs.prefix(10))
        }
        defaults.set(recentAppIDs, forKey: Self.recentKey)
    }

    public func isHotkeyRegistered(for appID: String) -> Bool {
        hotkeyActiveByID[appID] ?? false
    }

    private func syncHotkey(for app: any MiniApp) {
        guard let hotkeyManager else { return }
        guard isEnabled(app.id), let descriptor = hotkey(for: app) else {
            hotkeyManager.unregister(id: app.id)
            hotkeyActiveByID[app.id] = false
            return
        }
        let appID = app.id
        let ok = hotkeyManager.register(id: appID, hotkey: descriptor) { [weak self] in
            self?.launch(appID)
        }
        hotkeyActiveByID[appID] = ok
    }

    private func loadPersistedState() {
        if let disabled = defaults.array(forKey: Self.disabledKey) as? [String] {
            disabledIDs = Set(disabled)
        }
        if let cleared = defaults.array(forKey: Self.clearedHotkeysKey) as? [String] {
            clearedHotkeyIDs = Set(cleared)
        }
        if let recent = defaults.array(forKey: Self.recentKey) as? [String] {
            recentAppIDs = recent
        }
        if let data = defaults.data(forKey: Self.hotkeysKey),
           let decoded = try? JSONDecoder().decode([String: HotkeyDescriptor].self, from: data) {
            customHotkeys = decoded
        }
    }

    private func persistState() {
        defaults.set(Array(disabledIDs), forKey: Self.disabledKey)
        defaults.set(Array(clearedHotkeyIDs), forKey: Self.clearedHotkeysKey)
        if let encoded = try? JSONEncoder().encode(customHotkeys) {
            defaults.set(encoded, forKey: Self.hotkeysKey)
        }
    }
}
