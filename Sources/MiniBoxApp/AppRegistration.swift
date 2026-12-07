import MiniBoxCore
import SnapShotTool

/// Single registration point for all mini-apps hosted inside MiniBox.
///
/// To add a new mini-app:
/// 1. Create a module (e.g. `Sources/ColorDropTool/`) implementing `MiniApp`.
/// 2. Add it as a target & dependency in `Package.swift`.
/// 3. Register one line below — MiniBox automatically wires its Menu Bar actions,
///    Hub card, Global Hotkey, URL scheme (`minibox://run/<id>`), and Settings tab.
@MainActor
enum AppRegistration {
    static func registerAll(into registry: MiniAppRegistry) {
        registry.register(SnapShotMiniApp())
    }
}
