import AppKit
import Foundation

public struct MiniAppContractViolation: Equatable, Sendable, CustomStringConvertible {
    public let appID: String
    public let message: String

    public init(appID: String, message: String) {
        self.appID = appID
        self.message = message
    }

    public var description: String {
        "[\(appID)] \(message)"
    }
}

/// Validates that every registered `MiniApp` obeys MiniBox's architectural and UX invariants:
/// - Lowercase kebab-case unique IDs (required for `minibox://run/<id>` deep links)
/// - Non-empty name, concise tagline, valid SF Symbol icon
/// - Unique menu action IDs
/// - No colliding default global hotkeys across mini-apps
@MainActor
public enum MiniAppContractValidator {
    private static func isValidID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 32 else { return false }
        guard let first = id.first, (first.isASCII && (first.isLowercase || first.isNumber)) else {
            return false
        }
        return id.allSatisfy { ch in
            ch.isASCII && (ch.isLowercase || ch.isNumber || ch == "-")
        }
    }

    public static func validate(_ apps: [any MiniApp]) -> [MiniAppContractViolation] {
        var violations: [MiniAppContractViolation] = []
        var seenIDs: Set<String> = []
        var seenHotkeys: [HotkeyDescriptor: String] = [:]

        for app in apps {
            let id = app.id
            if !isValidID(id) {
                violations.append(.init(
                    appID: id,
                    message: "id '\(id)' must be lowercase kebab-case (a-z, 0-9, '-', max 32 chars)"
                ))
            }
            if !seenIDs.insert(id).inserted {
                violations.append(.init(appID: id, message: "duplicate mini-app id '\(id)'"))
            }

            if app.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                violations.append(.init(appID: id, message: "name must not be empty"))
            }
            let tagline = app.tagline.trimmingCharacters(in: .whitespacesAndNewlines)
            if tagline.isEmpty {
                violations.append(.init(appID: id, message: "tagline must not be empty"))
            } else if tagline.count > 160 {
                violations.append(.init(appID: id, message: "tagline should be concise (<= 160 chars, got \(tagline.count))"))
            }

            if app.symbolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                violations.append(.init(appID: id, message: "symbolName must not be empty"))
            } else if NSImage(systemSymbolName: app.symbolName, accessibilityDescription: nil) == nil {
                violations.append(.init(appID: id, message: "SF Symbol '\(app.symbolName)' was not found on macOS"))
            }

            var seenActionIDs: Set<String> = []
            for action in app.menuActions {
                if action.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    violations.append(.init(appID: id, message: "menu action '\(action.id)' has empty title"))
                }
                if !seenActionIDs.insert(action.id).inserted {
                    violations.append(.init(appID: id, message: "duplicate menu action id '\(action.id)'"))
                }
            }

            if let hotkey = app.defaultHotkey {
                if hotkey.carbonModifiers == 0 {
                    violations.append(.init(
                        appID: id,
                        message: "defaultHotkey must include at least one modifier key (⌘, ⇧, ⌥, or ⌃)"
                    ))
                }
                if let existingOwner = seenHotkeys[hotkey] {
                    violations.append(.init(
                        appID: id,
                        message: "defaultHotkey \(hotkey.displayString) collides with '\(existingOwner)'"
                    ))
                } else {
                    seenHotkeys[hotkey] = id
                }
            }

            var seenShortcutIDs: Set<String> = []
            for shortcut in app.additionalShortcuts {
                if shortcut.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    violations.append(.init(appID: id, message: "additional shortcut '\(shortcut.id)' has empty title"))
                }
                if !shortcut.id.hasPrefix("\(id).") {
                    violations.append(.init(appID: id, message: "additional shortcut id '\(shortcut.id)' must start with '\(id).'"))
                }
                if !seenShortcutIDs.insert(shortcut.id).inserted {
                    violations.append(.init(appID: id, message: "duplicate additional shortcut id '\(shortcut.id)'"))
                }
                if let hotkey = shortcut.defaultHotkey {
                    if hotkey.carbonModifiers == 0 {
                        violations.append(.init(
                            appID: id,
                            message: "additional shortcut '\(shortcut.id)' defaultHotkey must include a modifier"
                        ))
                    }
                    if let existingOwner = seenHotkeys[hotkey] {
                        violations.append(.init(
                            appID: id,
                            message: "additional shortcut '\(shortcut.id)' (\(hotkey.displayString)) collides with '\(existingOwner)'"
                        ))
                    } else {
                        seenHotkeys[hotkey] = shortcut.id
                    }
                }
            }
        }

        return violations
    }
}
