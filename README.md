# MiniBox

A modular, native macOS menu-bar utility suite built with Swift, AppKit, and SwiftUI — designed to host a growing collection of fast, focused mini-apps under one lightweight shell.

## Included Mini-Apps

### 1. SnapShot (Flameshot-style Screenshot & Annotation)

- **Instant frozen-screen capture** across single or multi-display setups via `ScreenCaptureKit` (full Retina resolution).
- **Smooth region selection & resize**: drag any of the 4 diagonal corners (with diagonal resize cursors & hover highlights) or any edge to refine your crop at any time.
- **Live annotations directly over the frozen capture**:
  - Select / Move (`V`)
  - Freehand Pen (`P`) & Highlighter (`H`)
  - Vector Arrow (`A`) & Straight Line (`L`) — hold `Shift` for 45° snap
  - Rectangle (`R`) & Ellipse (`O`) — hold `Shift` for square/circle, `Option` for filled
  - Inline Text (`T`)
  - Blur / Pixelate redaction (`B`)
  - Auto-incrementing Step Number badges (`N`)
  - 8-color palette, stroke thickness (`[` / `]` or scroll wheel), Undo/Redo (`⌘Z` / `⌘⇧Z`)
- **One-key clipboard copy**: press `Enter` or `⌘C` to copy crisp Retina PNG to clipboard with a floating confirmation HUD.
- **Always-on auto-save & Visual Gallery**: every copied or pinned screenshot is automatically saved to `~/Pictures/MiniBox/SnapShot/` (customizable) and browsable inside the **SnapShot Gallery** — preview, search, re-copy, re-annotate, pin to screen (`⌘P`), reveal in Finder, or move to Trash.
- **Customizable global shortcut**: defaults to `⌘⇧2`, editable anytime from the Hub card or Settings → Shortcuts & Mini-Apps.
- **URL scheme trigger**: `open minibox://run/snapshot`.

## Requirements

- macOS 14.0+ (Apple Silicon / Intel)
- Swift 6+ toolchain (Xcode or macOS Command Line Tools)
- macOS Screen Recording permission (prompted automatically on first SnapShot capture)

## Build, Test & Install

```bash
# Run unit tests
./scripts/test.sh

# Build release .app bundle, generate icon, ad-hoc sign, and install to /Applications
./scripts/build-app.sh --install

# Launch MiniBox
open /Applications/MiniBox.app
```

## Architecture — Prepared to Grow

```
Sources/
├── MiniBoxCore/      # Shared SDK: MiniApp protocol, MiniAppRegistry, Carbon HotkeyManager, ToastHUD, Permissions
├── SnapShotTool/     # Mini-app #1: SnapShot capture, renderer, overlay canvas, toolbar, storage & gallery
└── MiniBoxApp/       # Host shell: Menu Bar item, searchable Launcher Hub, Settings & Shortcut Recorder
```

### Adding a New Mini-App

1. Create a new Swift module under `Sources/<YourTool>/` and add it as a target in `Package.swift`.
2. Conform a type to `MiniApp` (`Sources/MiniBoxCore/MiniApp.swift`):
   - Overlay / instant action tool: implement `triggerPrimaryAction()` and `menuActions`.
   - Windowed tool (e.g., JSON formatter, color picker, clipboard history): implement `makeMainView() -> AnyView?`.
   - Optional settings tab: implement `makeSettingsView() -> AnyView?`.
3. Register one line in `Sources/MiniBoxApp/AppRegistration.swift`:
   ```swift
   registry.register(YourMiniApp())
   ```
   MiniBox automatically wires its Menu Bar entry, Launcher Hub card, customizable global hotkey, Settings tab, and `minibox://run/<id>` deep link.

## License

MIT
