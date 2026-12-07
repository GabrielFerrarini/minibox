# MiniBox — Modular macOS Utilities Suite

MiniBox is a native Swift/AppKit/SwiftUI macOS menu-bar utility suite built to host a growing collection of focused mini-apps.

## Architecture

- **`MiniBoxCore`** (`Sources/MiniBoxCore/`): Shared SDK for every mini-app — `MiniApp` protocol, `MiniAppRegistry`, Carbon global `HotkeyManager`, `ToastHUD`, and `Permissions`.
- **`SnapShotTool`** (`Sources/SnapShotTool/`): Mini-app #1 — Flameshot-style screen capture overlay with live drawing, arrows, shapes, highlighter, inline text, pixelate redaction, numbered step badges, pin-to-screen, PNG save, and instant Retina clipboard copy.
- **`MiniBoxApp`** (`Sources/MiniBoxApp/`): Host shell — Menu Bar status item, searchable Launcher Hub window, Settings window with shortcut recorder, and `minibox://run/<id>` URL scheme router.

## Adding a New Mini-App

1. Scaffold with `./scripts/new-miniapp.sh <Name> --category <cat> --symbol <sf-symbol> --tagline "..."`
2. Add the target in `Package.swift` and wire it into `MiniBoxCatalog` and `MiniBoxTests`.
3. Register one line in `Sources/MiniBoxCatalog/MiniBoxCatalog.swift`:
   ```swift
   registry.register(YourMiniApp())
   ```
4. Validate, test, and install:
   ```bash
   ./scripts/validate-structure.sh
   ./scripts/test.sh
   ./scripts/build-app.sh --install
   ```

## Build & Test

```bash
swift test
./scripts/build-app.sh --install
open /Applications/MiniBox.app
```
