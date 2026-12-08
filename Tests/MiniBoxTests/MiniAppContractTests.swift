import Foundation
import MiniBoxCatalog
import MiniBoxCore
import SwiftUI
import Testing

@Suite("MiniBox Catalog Contract Tests")
struct MiniAppContractTests {

    @Test("Every registered mini-app satisfies MiniBox contract invariants (IDs, symbols, hotkeys)")
    @MainActor
    func catalogPassesContractValidation() throws {
        let suiteName = "com.tiago.minibox.contract.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let registry = MiniAppRegistry(defaults: defaults, registerSystemHotkeys: false)
        MiniBoxCatalog.registerAll(into: registry)

        #expect(!registry.apps.isEmpty, "MiniBoxCatalog must register at least one mini-app")

        let violations = MiniAppContractValidator.validate(registry.apps)
        #expect(violations.isEmpty, "Contract violations: \(violations.map(\.description).joined(separator: "; "))")

        // Verify SnapShot exposes Paste Last + Gallery global shortcuts with non-colliding defaults
        let snapshot = try #require(registry.app(withID: "snapshot"))
        let shortcutIDs = Set(snapshot.additionalShortcuts.map(\.id))
        #expect(shortcutIDs.contains("snapshot.paste-last"))
        #expect(shortcutIDs.contains("snapshot.gallery"))
    }

    @Test("Contract validator catches duplicate IDs, bad ID format, and hotkey collisions")
    @MainActor
    func validatorDetectsViolations() {
        let validA = ContractStubApp(id: "tool-a", hotkey: .cmdShiftX)
        let dupID = ContractStubApp(id: "tool-a", hotkey: nil)
        let badID = ContractStubApp(id: "Bad_ID!", hotkey: nil)
        let dupHotkey = ContractStubApp(id: "tool-b", hotkey: .cmdShiftX)

        let violations = MiniAppContractValidator.validate([validA, dupID, badID, dupHotkey])
        let joined = violations.map(\.description).joined(separator: "\n")

        #expect(joined.contains("duplicate mini-app id 'tool-a'"))
        #expect(joined.contains("must be lowercase kebab-case"))
        #expect(joined.contains("collides with 'tool-a'"))
    }
}

@MainActor
private final class ContractStubApp: MiniApp {
    let id: String
    let name = "Stub"
    let tagline = "Valid concise tagline"
    let symbolName = "hammer.fill"
    let accentColor: Color = .blue
    let category: MiniAppCategory = .developer
    let defaultHotkey: HotkeyDescriptor?
    let menuActions: [MiniAppMenuAction] = []

    init(id: String, hotkey: HotkeyDescriptor?) {
        self.id = id
        self.defaultHotkey = hotkey
    }

    func triggerPrimaryAction() {}
}
