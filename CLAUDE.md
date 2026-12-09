# MiniBox — AI-Driven Development & Contributor Rules

> Canonical rule file for AI coding agents (**Claude Code**, **Codex CLI**, **Cursor**, **Antigravity**, **GitHub Copilot**, **Devin**, etc.) contributing to `tyagow/minibox`.
> Machine-readable mirror: [`minibox.rules.json`](minibox.rules.json).

---

## 1. Mission & Architecture

MiniBox is a native macOS 14+ (Swift 6, AppKit + SwiftUI) modular menu-bar utility suite.
Its architecture separates the host shell from pluggable mini-apps:

```
Sources/
├── MiniBoxCore/      # Shared SDK: MiniApp protocol, MiniBoxContainer UI primitives, MiniBoxHandoff bus, MiniAppRegistry, HotkeyManager, ToastHUD, Permissions, ContractValidator
├── SnapShotTool/     # Mini-app #1: Flameshot-style capture + annotations + auto-save gallery + Ask Prism (⌘I)
├── PrismTool/        # Mini-app #2: Unified AI Comprehension Studio (⌘⇧E card, ⌃⇧E clipboard, ⌘⇧L 30s neural Audio Brief + MP3 export, ⌘⇧D silent Digest queue + 1-page Executive Briefing, Vision, De-Slop, Auto-Visual, scalable History + Per-Item Memory + System Context loader, L1/L2/L3 harness router, Benchmark Lab)
├── TickerTool/       # Mini-app #3: Live 120Hz Apple-glass scrolling desktop news HUD (⌘⇧T) + RSS/Atom feeds + embedded Streamable HTTP MCP v2 server (`127.0.0.1:4789/mcp`)
├── <YourName>Tool/   # Every community/AI mini-app lives in its own isolated module here
├── MiniBoxCatalog/   # Single testable registration point for ALL mini-apps
└── MiniBoxApp/       # Host shell: top Menu Bar item, native sidebar Hub, Settings, Shortcut Recorder
Tests/
└── MiniBoxTests/     # Unit tests + automated MiniAppContractTests (validates every registered mini-app)
```

---

## 2. Hard Invariants (MUST / MUST NOT)

Every PR is checked by `./scripts/validate-structure.sh`, `MiniAppContractTests`, and `.github/workflows/pr-checks.yml`. Follow these rules without exception:

- **R01 — Module Isolation:** Every new mini-app MUST live in `Sources/<PascalCaseName>Tool/` and MUST depend ONLY on `MiniBoxCore` (plus Apple system frameworks). It MUST NOT import sibling `*Tool` modules, `MiniBoxCatalog`, or `MiniBoxApp`.
- **R02 — Pure Core:** `Sources/MiniBoxCore/` MUST NEVER import any `*Tool` module or app-specific logic.
- **R03 — Protocol Conformance:** Every `*Tool` module MUST expose a `public final class <Name>MiniApp: MiniApp` isolated to `@MainActor`.
- **R04 — Valid Metadata:**
  - `id`: unique lowercase kebab-case matching `^[a-z0-9][a-z0-9-]{0,31}$` (drives `minibox://run/<id>`).
  - `name`: non-empty display name.
  - `tagline`: non-empty, ≤ 160 characters.
  - `symbolName`: valid macOS SF Symbol verified by `NSImage(systemSymbolName:accessibilityDescription:)`.
  - `menuActions`: unique `id`s and non-empty titles.
- **R05 — Configurable, Conflict-Free Shortcuts:**
  - Every mini-app's shortcut is automatically configurable by the user via MiniBox's Shortcut Recorder (`MiniAppRegistry` + `HotkeyManager`).
  - `SnapShot` owns default `⌘⇧X` (`HotkeyDescriptor.cmdShiftX`).
  - New mini-apps MUST set `defaultHotkey = nil` unless explicitly requested by the task/issue, and MUST NEVER collide with an existing mini-app's `defaultHotkey`.
- **R06 — Scoped Preferences:** Any `UserDefaults` / `@AppStorage` keys MUST use the prefix `minibox.<id>.*` (e.g. `minibox.color-drop.format`).
- **R07 — Zero External Dependencies by Default:** Use Swift standard library and Apple frameworks (`AppKit`, `SwiftUI`, `CoreGraphics`, `CoreImage`, `Vision`, `ScreenCaptureKit`, `AVFoundation`, etc.). Do not add external SwiftPM packages unless explicitly approved in an issue.
- **R08 — Swift 6 Strict Concurrency:** Code MUST compile with zero errors under `swiftLanguageModes: [.v6]`. Mark UI classes `@MainActor` and pure data models `Sendable`.
- **R09 — Clean Privacy & Permissions:** Never add telemetry, analytics, hidden network calls, or silent permission prompts. If a macOS TCC permission is required, check preflight first and guide the user cleanly.
- **R10 — Mandatory Tests:** Every new mini-app or bug fix MUST include deterministic unit tests in `Tests/MiniBoxTests/<Name>Tests.swift` covering core logic AND `MiniAppContractValidator.validate([app])`.
- **R11 — Protected Files:** A mini-app PR MUST NOT weaken or modify `.github/workflows/*`, `scripts/validate-structure.sh`, `scripts/ai-verify.sh`, or `Sources/MiniBoxCore/MiniAppContractValidator.swift`.
- **R12 — No Tracked Build/Local Artifacts:** Never commit `.build/`, `dist/`, `.DS_Store`, `.env`, or `project.yaml`.
- **R13 — Mandatory Local Verification Gate:** Before opening or updating a PR, the agent MUST run `./scripts/ai-verify.sh` and confirm `AI_VERIFY=PASS`.
- **R14 — Mandatory Visual Proof on PR:** Any PR adding a mini-app or changing UI MUST include at least one **screenshot, GIF, or screen recording** in the PR description (enforced by CI).

---

## 3. Deterministic Autonomous Workflow (For AI Agents)

When asked to add a new mini-app or feature to MiniBox, execute these steps in exact order:

### Step 1 — Read Context
1. Read `minibox.rules.json`, `Package.swift`, `Sources/MiniBoxCore/MiniApp.swift`, and `Sources/MiniBoxCatalog/MiniBoxCatalog.swift`.
2. Choose the UI pattern for the mini-app:
   - **Windowed tool** (most tools: JSON formatter, color picker, regex tester, notes, timer): return `AnyView(YourMainView())` from `makeMainView()` — MiniBox automatically hosts it in a standalone window!
   - **Overlay / instant action tool** (like `SnapShot`): implement `triggerPrimaryAction()` and return `nil` from `makeMainView()`.
   - **Optional settings tab**: return `AnyView(YourSettingsView())` from `makeSettingsView()`.

### Step 2 — Scaffold
```bash
./scripts/new-miniapp.sh <PascalCaseName> \
  --category <capture|developer|productivity|text|system> \
  --symbol <valid-sf-symbol> \
  --tagline "<concise description <= 160 chars>"
```

### Step 3 — Wire Registration
1. Add the library product, target, and dependencies in `Package.swift` (add to `MiniBoxCatalog` and `MiniBoxTests`).
2. Import and register `registry.register(<Name>MiniApp())` in `Sources/MiniBoxCatalog/MiniBoxCatalog.swift`.

### Step 4 — Implement Cleanly (Container Pattern + Pure Logic)
- Keep pure logic in `Sendable` types separate from SwiftUI/AppKit views so logic is 100% unit-testable without UI harnesses.
- **Shared AI Provider Key Vault (`Sources/MiniBoxCore/MiniBoxAIKeyVault.swift`):**
  - Any mini-app calling cloud AI providers (`OpenAI`, `Anthropic`, `Google Gemini`, `OpenRouter`) should resolve credentials via `MiniBoxAIKeyVault.resolveKey(for:inlineKey:customEnvVar:)` so users enter API keys once in **MiniBox Settings → AI Providers** (or export standard env vars) and every mini-app supports Cloud, Local, and CLI providers seamlessly.
- **Shared Entity & Cross-App Action Bus (`Sources/MiniBoxCore/MiniBoxHandoff.swift`):**
  - Mini-apps stay 100% isolated (Rule R01 — zero cross-tool imports) while collaborating through `MiniBoxEntity` (`.text`, `.image`, `.audio`, `.link`) and `MiniBoxEntityAction`.
  - In `init()`, register your mini-app's capabilities via `MiniBoxHandoff.shared.registerEntityAction(...)` so any other mini-app can discover and dispatch entities to yours (`actions(for:excludingAppID:)`, `dispatch(entity:toActionID:)`).
  - Use direct capability probes (`canAnalyzeImages`, `canOpenInPrism`, `canListenAudioBrief`, `canQueueDigest`, `canBroadcastToTicker`, `canCaptureScreen`) to show optional cross-app buttons cleanly.
- **UI Container Pattern (`Sources/MiniBoxCore/MiniBoxContainer.swift`):**
  - Wrap windowed mini-apps in `MiniAppStageContainer(title:subtitle:symbolName:accent:...)` so every tool converges on MiniBox's Swiss-macOS chrome, typography, and spacing while keeping its own signature `accent` color and bespoke inner layout!
  - Use `MiniAppSectionHeader`, `MiniAppSurface`, `MiniAppActionButton`, `MiniAppIconButton`, and `KeycapPill` instead of ad-hoc borders/gradients.
  - For floating overlay panels, apply `.miniAppFloatingCard(darkChrome: true)`.
  - Reuse `ToastHUD.shared.show(...)` from `MiniBoxCore` for non-intrusive user feedback.

### Step 5 — Write Unit Tests
- Add thorough Swift Testing (`import Testing`) unit tests in `Tests/MiniBoxTests/<Name>Tests.swift`.
- Ensure all existing tests + `MiniAppContractTests` continue to pass.

### Step 6 — Run the Single AI Verification Gate
```bash
./scripts/ai-verify.sh
```
This runs:
1. `./scripts/validate-structure.sh` (module isolation, wiring, permissions, syntax, git hygiene)
2. `./scripts/test.sh` (all unit & contract tests)
3. `./scripts/build-app.sh` (release build, icon generation, `plutil -lint`, `codesign --verify`)

Do NOT open a PR unless `./scripts/ai-verify.sh` exits `0` with `AI_VERIFY=PASS`.

### Step 7 — Capture Visual Proof & Open PR
- Capture a screenshot of the new mini-app or UI change:
  - Interactive macOS: run `./scripts/build-app.sh --install && open /Applications/MiniBox.app`, open your mini-app, and capture it (e.g., `screencapture` or MiniBox's own `⌘⇧X`).
  - Programmatic SwiftUI snapshot (useful in automated environments): render your view with `ImageRenderer` at `scale = 2.0` to a temporary PNG and attach it to the PR description (do NOT commit temporary PNGs to the repo unless intentionally documenting in `docs/`).
- Fill out `.github/PULL_REQUEST_TEMPLATE.md` completely: descriptive title, Summary, How to Test, Screenshots/Demo embedded in the PR body, and checked Checklist.

---

## 4. Platform Gotchas (Save Yourself Debugging Cycles)

| Area | Pitfall | Correct Pattern |
|------|---------|-----------------|
| Shell scripts | macOS ships Bash 3.2; `"${ARR[@]}"` fails on empty arrays under `set -u` | Guard with `if [[ ${#ARR[@]} -gt 0 ]]; then ...` |
| CLT-only Macs | `MacOSX27.0.sdk` in CLT lacks Xcode's `SwiftUIMacros` plugin | Always run tests/builds via `./scripts/test.sh` and `./scripts/build-app.sh` (auto-handles CLT vs Xcode) |
| Swift Testing | `#expect(mutatingStruct.method())` fails in macro closure | Assign first: `let ok = s.method(); #expect(ok)` |
| AppKit coords | `CGContext` is bottom-left; `NSView(isFlipped: true)` is top-left | Keep canvas logic in flipped coords; flip transform explicitly when compositing into offscreen `CGContext` |
| Global hotkeys | Accessibility APIs require extra TCC grants | Use `MiniBoxCore.HotkeyManager` (Carbon `RegisterEventHotKey` — works without Accessibility permission) |
