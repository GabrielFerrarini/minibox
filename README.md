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

### 2. Prism (Unified AI Card, Audio Briefs, Vision, History & Per-Item Memory)

- **Zero-friction text & Vision ingestion**: highlight text anywhere and press `⌘⇧E` for an interactive glass card (`⌃⇧E` for clipboard), press **`⌘⇧L`** for an instant 30-second neural **Audio Brief**, or press **`⌘I`** inside SnapShot for local Vision analysis.
- **Scalable Session History & Per-Item Memory**: 2-tier lightweight disk store (`index.json` + lazy-loaded per-session JSON) with instant search, Back/Forward (`←` / `→`) item switching, collapsible History Rail inside the floating card, editable per-item memory notes & **Distill Memory**, and **Load System Context** (built-in personas or load any `.md`/`.txt` file like `CLAUDE.md` directly into an item).
- **Neural Audio Briefs & MP3 Clipboard Export**: built-in **Edge Neural** (free Microsoft neural voices: `Thalita` for PT-BR, `Andrew` for EN), **OpenAI TTS** (`marin`, `nova`, `cedar`…), and **macOS Offline** voices, with independent `Auto / PT-BR / EN` language & per-language voice pickers, auto-saved `.mp3` files (`~/Music/MiniBox/AudioBrief/`), and 1-click **Copy MP3** (`⌘V` into Slack, WhatsApp, or Finder).
- **De-Slop, Auto-Visual & Live Visual Canvas (`WKWebView`)**: 1-click **De-Slop** (*Decisions × Hard Facts × Hidden Risks*), **Auto-Visual**, and live interactive Mermaid/HTML/SVG cards.
- **Configurable Per-Tier Routing (`L1` / `L2` / `L3`) & Benchmark Lab**: route summaries, visuals, and MCP agent actions independently across local **Splash**, **Codex CLI**, **Claude Code CLI**, **Pi CLI**, **OpenAI-Compatible HTTP**, or custom CLIs.
- **URL scheme triggers**: `open minibox://run/prism`, `open minibox://run/prism.audiobrief`, `open minibox://run/prism.clipboard`, `open minibox://run/prism.history`.

### 3. Digest (Silent Reading Queue & 1-Page Executive Briefing)

- **Zero-interruption drop (`⌘⇧D`)**: drop long PRs, RFCs, Slack threads, or AI reports into a silent background queue without stealing focus.
- **Local background triage**: processes items locally on Splash (`$0` cost, 1M context) into **Act Today**, **Decide**, and **FYI** cards, and synthesizes a calm **1-Page Executive Briefing** across your whole queue.
- **URL scheme triggers**: `open minibox://run/digest`, `open minibox://run/digest.briefing`.

### 4. Ticker (Live 120Hz Scrolling Desktop News HUD, RSS/Atom Feeds & MCP v2 Board)

- **Apple-glass right-to-left scrolling HUD (`⌘⇧T`)**: 5 studio themes (*Obsidian Glass*, *Frosted Light*, *Adaptive macOS*, *Notch Ribbon*, *Amber Studio*), 120Hz smooth marquee or **Calm Fade** mode, freely draggable & resizable across displays, auto-pause on hover, inline 1-click `×` dismiss on any headline, and rich click-to-inspect popover with Digest handoff.
- **Native RSS/Atom Feed Subscriptions & Channels**: built-in XML feed poller (Hacker News, GitHub Status, Lobsters, Swift.org, or any custom feed) with channel mute/unmute controls.
- **Embedded Streamable HTTP MCP v2 Server (`http://127.0.0.1:4789/mcp`)**: 9 MCP tools (`ticker_post` with `dedupe_key` in-place updates & `details`, `ticker_update`, `ticker_list`, `ticker_dismiss`, `ticker_clear`, `ticker_channels`, `ticker_subscribe_feed`, `ticker_set_visible`, `ticker_status`) + REST endpoints + optional `0.0.0.0` LAN bind with Bearer token auth.
- **URL scheme triggers**: `open minibox://run/ticker`, `open minibox://run/ticker.post`.

> **Global Hub Shortcut:** Press `⌘⇧M` anywhere on macOS to open or hide the MiniBox Hub (customizable in Preferences → Shortcuts & Apps).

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
├── MiniBoxCore/      # Shared SDK: MiniApp protocol, MiniBoxContainer UI primitives, MiniBoxHandoff bus, MiniAppRegistry, ContractValidator, HotkeyManager, ToastHUD, Permissions
├── SnapShotTool/     # Mini-app #1: SnapShot capture, renderer, overlay canvas, toolbar, storage, gallery & Ask Prism (⌘I)
├── PrismTool/        # Mini-app #2: Prism selected-text/Vision AI card, De-Slop Decision Card, Auto-Visual canvas, L1/L2/L3 harness router & Benchmark Lab
├── DigestTool/       # Mini-app #3: Digest silent reading queue (⌘⇧D) & 1-page Executive Briefing
├── AudioBriefTool/   # Mini-app #4: AudioBrief 30s spoken briefing (⌘⇧L) & floating mini-player HUD
├── MiniBoxCatalog/   # Single testable registration catalog for all mini-apps
└── MiniBoxApp/       # Host shell: Menu Bar item, native sidebar Hub, Settings & Shortcut Recorder
```

## License

MIT
