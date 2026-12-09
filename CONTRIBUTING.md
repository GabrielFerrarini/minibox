# Contributing to MiniBox

MiniBox is an open-source modular macOS utility suite built so anyone can ship focused, native macOS mini-apps without reinventing the Menu Bar shell, global hotkeys, launcher hub, settings UI, or packaging pipeline.

Whether you want to build a brand-new mini-app or polish an existing one, you are welcome here.

---

## Core Principles

1. **100% AI-Friendly & Rule-Driven** — Read [`CLAUDE.md`](CLAUDE.md) (symlinked as `AGENTS.md`) and [`minibox.rules.json`](minibox.rules.json) first. Every invariant is enforced automatically by `./scripts/ai-verify.sh`.
2. **Sync First, Commit Small & Often** — Always `git fetch origin && git pull --rebase origin main` before starting. Ship one cohesive feature or fix per commit/PR so contributors and AI agents stay conflict-free.
3. **Small & Focused** — Every mini-app should solve one real macOS workflow cleanly and fast.
4. **Native & Zero-Bloat** — Swift 6, AppKit, SwiftUI, and Apple system frameworks first. Zero third-party dependencies by default.
5. **Strict Isolation** — Mini-apps live in `Sources/<Name>Tool/`, depend only on `MiniBoxCore`, and never import sibling `*Tool` modules. Collaborate across tools via `MiniBoxHandoff`, `MiniBoxMCPRegistry`, and `MiniBoxCommandSearch`. `MiniBoxCore` never imports any `*Tool` module.
6. **Tested, Visually Proven & Auto-Shipped** — Every PR must pass `./scripts/ai-verify.sh`, include visual proof (screenshot/GIF) for UI changes, and once merged to `main`, `.github/workflows/release.yml` automatically publishes a new GitHub Release delivered by MiniBox's Auto-Updater.

---

## Quickstart: Adding a New Mini-App

### 1. Scaffold the module

Run the built-in generator from the repository root:

```bash
./scripts/new-miniapp.sh ColorDrop \
  --category capture \
  --symbol eyedropper \
  --tagline "Pick any pixel color on screen and copy HEX/RGB."
```

This creates:
- `Sources/ColorDropTool/ColorDropMiniApp.swift` (`MiniApp` conformance)
- `Sources/ColorDropTool/ColorDropMainView.swift` (starter SwiftUI view)
- `Tests/MiniBoxTests/ColorDropTests.swift` (starter contract & unit tests)

### 2. Wire it into `Package.swift` and `MiniBoxCatalog`

1. In `Package.swift`:
   - Add `.library(name: "ColorDropTool", targets: ["ColorDropTool"])` under `products`.
   - Add `.target(name: "ColorDropTool", dependencies: ["MiniBoxCore"], path: "Sources/ColorDropTool")` under `targets`.
   - Add `"ColorDropTool"` to `MiniBoxCatalog` and `MiniBoxTests` dependencies.
2. In `Sources/MiniBoxCatalog/MiniBoxCatalog.swift`:
   ```swift
   import ColorDropTool
   // inside registerAll(into:):
   registry.register(ColorDropMiniApp())
   ```

MiniBox will automatically wire your mini-app into:
- Top Menu Bar dropdown
- Searchable Launcher Hub card
- Global Shortcut recorder in Settings (and Hub)
- URL deep link (`minibox://run/<your-id>`)
- Automated contract tests (`MiniAppContractTests`)

### 3. Follow the `MiniApp` Contract

Every mini-app is automatically verified in CI by `MiniAppContractValidator`:
- `id`: unique lowercase kebab-case (`a-z`, `0-9`, `-`, max 32 chars)
- `name`: non-empty display name
- `tagline`: concise one-liner (≤ 160 characters)
- `symbolName`: valid macOS SF Symbol name
- `menuActions`: unique action IDs with non-empty titles
- `defaultHotkey`: optional (`nil` is preferred for most mini-apps so shortcuts stay conflict-free; if set, must include at least one modifier and must not collide with any existing mini-app!)

### 4. Validate, Test, and Build Locally (Single Gate)

Run the single verification gate before committing or opening a PR:

```bash
./scripts/ai-verify.sh   # runs validate-structure.sh + test.sh + build-app.sh (must output AI_VERIFY=PASS)
```

To test your changes live in `/Applications/MiniBox.app`:

```bash
pkill -x MiniBox || true
./scripts/build-app.sh --install
open /Applications/MiniBox.app
```

> **Automatic Releases:** Every PR merged to `main` touching app code automatically triggers `.github/workflows/release.yml`, bumping the patch version (`v2.1.x`) and publishing a GitHub Release that MiniBox's Auto-Updater delivers to all users. For minor/major bumps, update `VERSION` or run `./scripts/release.sh <version> --push`.

---

## Pull Request Requirements

Every PR is checked automatically by GitHub Actions (`.github/workflows/ci.yml` and `.github/workflows/pr-checks.yml`):

1. **Screenshot or Demo GIF (Required for UI & New Mini-Apps)**
   - Any PR that adds a new mini-app or modifies UI views must include at least one **screenshot, GIF, or short video** directly in the PR description!
   - Tip: You can take and annotate one right inside MiniBox with **SnapShot** (`⌘⇧X`) and paste directly into the GitHub PR box.
   - Purely internal refactors/docs/CI changes with no visual impact are exempt (or can be labeled `no-screenshot-needed` by a maintainer).
2. **Repository Structure Check Passes** (`./scripts/validate-structure.sh`)
3. **Unit & Contract Tests Pass** (`./scripts/test.sh` — Swift 6 strict concurrency, zero failures)
4. **Release `.app` Bundle Builds & Verifies** (`./scripts/build-app.sh`, valid `Info.plist`, valid `codesign`)
5. **Clear PR Description** — Fill out the PR template explaining what changed and how to test it.

---

## Great Mini-App Ideas (Contributions Welcome!)

- **ColorDrop** — Screen eyedropper with HEX / RGB / SwiftUI color copy & palette history
- **ClipStack** — Lightweight searchable text & image clipboard history
- **JsonLens** — Instant JSON / JWT / Base64 pretty-printer & validator
- **FocusTick** — Minimal Pomodoro / interval timer right in the top Menu Bar
- **PixelRuler** — On-screen pixel distance & alignment ruler overlay
- **KeepAwake** — One-click macOS `caffeinate` toggle in the Menu Bar
- **ImgShrink** — Drag-and-drop PNG/JPEG/WebP compressor & resizer

Have another idea? Open a **New Mini-App Proposal** issue or jump straight into a PR!
