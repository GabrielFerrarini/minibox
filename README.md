# MiniBox

[![CI](https://github.com/tyagow/minibox/actions/workflows/ci.yml/badge.svg)](https://github.com/tyagow/minibox/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138)

An open-source, modular native macOS menu-bar utility suite built with Swift, AppKit, and SwiftUI — designed so anyone can build and contribute focused macOS mini-apps under one lightweight shell.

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
- **Customizable global shortcuts** (all editable in the Hub card or Settings → Shortcuts & Mini-Apps):
  - `⌘⇧X` — Capture Region & Annotate
  - `⌃⇧V` — Paste Last Screenshot (copies & auto-pastes into the active app)
  - `⌃⇧G` — Open SnapShot Gallery (browse all saved screenshots)
- **URL scheme triggers**: `open minibox://run/snapshot`, `open minibox://run/snapshot.paste-last`, `open minibox://run/snapshot.gallery`.

## Requirements

- macOS 14.0+ (Apple Silicon / Intel)
- Swift 6+ toolchain (Xcode or macOS Command Line Tools)
- macOS Screen Recording permission (prompted automatically on first SnapShot capture)

## Build, Test & Install

```bash
# Validate repository & mini-app structure
./scripts/validate-structure.sh

# Run unit & contract tests
./scripts/test.sh

# Build release .app bundle, generate icon, ad-hoc sign, and install to /Applications
./scripts/build-app.sh --install

# Launch MiniBox
open /Applications/MiniBox.app
```

## AI-Driven & Rule-Based Contributing

MiniBox is designed from the ground up for **AI coding agents** (Claude Code, Codex CLI, Cursor, Antigravity, GitHub Copilot, Devin) and humans alike to contribute new mini-apps safely and autonomously:

- **Canonical AI Rules:** [`CLAUDE.md`](CLAUDE.md) / [`AGENTS.md`](AGENTS.md) (14 enforceable `R01`–`R14` invariants + deterministic workflow)
- **Machine-Readable Spec:** [`minibox.rules.json`](minibox.rules.json)
- **Auto-Discovered Tool Rules:** [`.cursor/rules/minibox-contributor.mdc`](.cursor/rules/minibox-contributor.mdc), [`.github/copilot-instructions.md`](.github/copilot-instructions.md), and Claude Skill [`.claude/skills/add-miniapp/SKILL.md`](.claude/skills/add-miniapp/SKILL.md)
- **One-Command Scaffolder:**
  ```bash
  ./scripts/new-miniapp.sh ColorDrop \
    --category capture \
    --symbol eyedropper \
    --tagline "Pick any pixel color on screen and copy HEX/RGB."
  ```
- **Single AI Verification Gate (run before every PR):**
  ```bash
  ./scripts/ai-verify.sh   # must output AI_VERIFY=PASS
  ```

Wire the new module into `Package.swift` and `Sources/MiniBoxCatalog/MiniBoxCatalog.swift` — MiniBox automatically provides:
- Top Menu Bar entry & searchable Hub card
- Configurable Global Shortcut recorder & `minibox://run/<id>` deep link
- Automated contract validation (`MiniAppContractTests`) & macOS CI builds

> **PR Requirement:** Every PR that adds a mini-app or touches UI must include a **screenshot or demo GIF** in the PR description and pass CI (`Structure Validation`, `macOS Build, Test & Package`, and `PR Requirements Check`). Read **[CONTRIBUTING.md](CONTRIBUTING.md)** for full details.

## Architecture

```
Sources/
├── MiniBoxCore/      # Shared SDK: MiniApp protocol, MiniAppRegistry, ContractValidator, HotkeyManager, ToastHUD, Permissions
├── SnapShotTool/     # Mini-app #1: SnapShot capture, renderer, overlay canvas, toolbar, storage & gallery
├── MiniBoxCatalog/   # Single testable registration catalog for all mini-apps
└── MiniBoxApp/       # Host shell: Menu Bar item, searchable Launcher Hub, Settings & Shortcut Recorder
```

## License

MIT
