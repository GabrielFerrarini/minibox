import MiniBoxCatalog
import MiniBoxCore

/// Thin alias forwarding to `MiniBoxCatalog` so all mini-apps live in one testable catalog module.
@MainActor
enum AppRegistration {
    static func registerAll(into registry: MiniAppRegistry) {
        MiniBoxCatalog.registerAll(into: registry)
    }
}
