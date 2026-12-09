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

### 2. Prism (Selected-Text AI Card, Visual Diagrams & Multi-Harness MCP Router)

- **Zero-friction text ingestion**: highlight text in any macOS app and press `⌘⇧E` (reads via macOS Accessibility without touching your clipboard, with clean copy/restore fallback; or analyze clipboard directly via `⌃⇧E`).
- **Floating macOS glass card**: streams an instant structured summary (`TL;DR` + crisp bullets), lets you click quick chips (*Diagram*, *Visual Card*, *Explain Simply*, *Action Items*, *PT ↔ EN*) or type any follow-up command.
- **Live Visual Canvas (`WKWebView`)**: generates and renders interactive **Mermaid diagrams, SVG graphics, and HTML visual cards** directly inside the card, with 1-click Copy Image & Copy Source.
- **Configurable Per-Tier Routing (`L1` / `L2` / `L3`)**: assign any backend, model, and effort level independently per action tier:
  - **L1 · Quick Summary** (default: local **Splash** `Qwen4-35B-A3B` at `127.0.0.1:8000/v1`, `effort: low` — ~330ms TTFT, `$0`, read-only / safe from prompt injection)
  - **L2 · Visual & Diagram** (default: local **Splash** `effort: low` — ~1.7s for valid Mermaid diagrams)
  - **L3 · Agent & MCP** (default: **Codex CLI** `gpt-6-luna` `effort: medium` — also supports **Claude Code CLI**, **Pi CLI**, **OpenAI-Compatible HTTP**, and **Custom CLI** harnesses!)
- **Built-in Benchmark Lab**: run curated summary & diagram benchmarks across multiple `(Harness, Model, Effort)` profiles inside Prism to compare TTFT, total latency, and structural validity on your own Mac.
- **URL scheme triggers**: `open minibox://run/prism`, `open minibox://run/prism.clipboard`.
- **Snap → Ask Prism (Local Vision)**: press `⌘I` on any SnapShot capture (or click **Ask Prism** in the Gallery) to analyze screenshots, dashboards, stack traces, or slides directly on your local Vision-enabled Splash model.
- **De-Slop Decision Card & Auto-Visual**: 1-click **De-Slop** separates dense AI text into *Decisions Needed × Hard Facts × Hidden Risks*; **Auto-Visual** picks the best mental model (Comparison Matrix, Timeline, Mermaid Diagram, or KPI Card) automatically.

### 3. Digest (Silent Reading Queue & 1-Page Executive Briefing)

- **Zero-interruption drop (`⌘⇧D`)**: drop long PRs, RFCs, Slack threads, or AI reports into a silent background queue without stealing focus.
- **Local background triage**: processes items locally on Splash (`$0` cost, 1M context) into **Act Today**, **Decide**, and **FYI** cards, and synthesizes a calm **1-Page Executive Briefing** across your whole queue.
- **URL scheme triggers**: `open minibox://run/digest`, `open minibox://run/digest.briefing`.

### 4. AudioBrief (30-Second Spoken Briefing)

- **Rest your eyes (`⌘⇧L`)**: highlight any wall of text and listen to a natural, colleague-style 25–40s spoken briefing via local Splash + **Edge Neural** (free Microsoft neural voices: `Thalita` for PT-BR, `Andrew` for EN), **OpenAI TTS** (`marin`, `nova`, `cedar`…), or **macOS Offline** voices.
- **Language & Per-Language Voice Selection**: switch between `Auto`, `Português (BR)`, and `English (US)` with independent voice pickers and instant previews for each language.
- **Floating Mini-Player HUD**: Play/Pause, Restart, Stop, live speed toggle (`1.0×` / `1.2×` / `1.4×`), interactive language switcher, live progress bar, and collapsible script transcript.
- **URL scheme triggers**: `open minibox://run/audiobrief`, `open minibox://run/audiobrief.toggle`.

### 5. Ticker (Live Scrolling Desktop News HUD & MCP Board)

- **Broadcast-style right-to-left scrolling HUD (`⌘⇧T`)**: non-activating floating translucent news ribbon docked at the **Top**, **Bottom**, or **Floating** anywhere on screen — pauses smoothly on hover, highlights `BREAKING` / `ALERT` items, and opens links or copies headlines on click.
- **Embedded Streamable HTTP MCP Server (`http://127.0.0.1:4789/mcp`)**: zero external dependencies (Apple `Network.framework`). Any AI agent (Claude Code, Codex, Cursor, T3 Code, Antigravity, or external agents with optional `0.0.0.0` bind + Bearer token auth) can call `ticker_post`, `ticker_list`, `ticker_dismiss`, `ticker_clear`, `ticker_set_visible`, and `ticker_status` — or push via REST `POST /api/items`.
- **URL scheme triggers**: `open minibox://run/ticker`, `open minibox://run/ticker.post`.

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
