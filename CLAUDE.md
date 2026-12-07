# MiniBox — Modular macOS Utilities Suite

MiniBox is a native Swift/AppKit/SwiftUI macOS menu-bar utility suite built to host a growing collection of focused mini-apps.

## Architecture

- **`MiniBoxCore`** (`Sources/MiniBoxCore/`): Shared SDK for every mini-app — `MiniApp` protocol, `MiniAppRegistry`, Carbon global `HotkeyManager`, `ToastHUD`, and `Permissions`.
- **`SnapShotTool`** (`Sources/SnapShotTool/`): Mini-app #1 — Flameshot-style screen capture overlay with live drawing, arrows, shapes, highlighter, inline text, pixelate redaction, numbered step badges, pin-to-screen, PNG save, and instant Retina clipboard copy.
- **`MiniBoxApp`** (`Sources/MiniBoxApp/`): Host shell — Menu Bar status item, searchable Launcher Hub window, Settings window with shortcut recorder, and `minibox://run/<id>` URL scheme router.

## Adding a New Mini-App

1. Create a new Swift target folder `Sources/<YourTool>/` and add it to `Package.swift`.
2. Conform a class to `MiniApp` (`Sources/MiniBoxCore/MiniApp.swift`):
   - For overlay/instant tools: implement `triggerPrimaryAction()` and `menuActions`.
   - For windowed tools (JSON formatter, color picker, clipboard history, etc.): also implement `makeMainView() -> AnyView?`.
   - Optional: implement `makeSettingsView() -> AnyView?` to get a dedicated tab in Settings automatically.
3. Register one line in `Sources/MiniBoxApp/AppRegistration.swift`:
   ```swift
   registry.register(YourMiniApp())
   ```
4. Rebuild and install:
   ```bash
   ./scripts/build-app.sh --install
   ```

## Build & Test

```bash
swift test
./scripts/build-app.sh --install
open /Applications/MiniBox.app
```
