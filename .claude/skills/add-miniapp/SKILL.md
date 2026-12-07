---
name: add-miniapp
description: Scaffold, implement, test, verify, and prepare a PR for a new MiniBox macOS mini-app following all repository AI rules.
---

# Skill: Add a MiniBox Mini-App

Use this skill whenever adding a new mini-app to `tyagow/minibox`.

## Step 1 — Inspect Rules & Existing Mini-Apps
1. Read `minibox.rules.json` and `CLAUDE.md`.
2. Inspect `Sources/MiniBoxCore/MiniApp.swift` and `Sources/MiniBoxCatalog/MiniBoxCatalog.swift` to verify existing IDs and hotkeys (do not collide).

## Step 2 — Scaffold
Run:
```bash
./scripts/new-miniapp.sh <PascalCaseName> \
  --category <capture|developer|productivity|text|system> \
  --symbol <valid-sf-symbol> \
  --tagline "<concise one-liner <= 160 chars>"
```

## Step 3 — Wire Package & Catalog
1. Update `Package.swift`:
   - Add `.library(name: "<Name>Tool", targets: ["<Name>Tool"])` under `products`.
   - Add `.target(name: "<Name>Tool", dependencies: ["MiniBoxCore"], path: "Sources/<Name>Tool")` under `targets`.
   - Add `"<Name>Tool"` to `MiniBoxCatalog` and `MiniBoxTests` dependencies.
2. Update `Sources/MiniBoxCatalog/MiniBoxCatalog.swift`:
   - `import <Name>Tool`
   - `registry.register(<Name>MiniApp())`

## Step 4 — Implement & Test
- Keep pure logic in `Sendable` structs/enums separate from SwiftUI/AppKit views.
- Use `minibox.<id>.*` for any `UserDefaults` / `@AppStorage` keys.
- Leave `defaultHotkey = nil` unless explicitly specified (users can assign any global shortcut via MiniBox's Shortcut Recorder).
- Write thorough unit tests in `Tests/MiniBoxTests/<Name>Tests.swift`.

## Step 5 — Run Full AI Verification Gate
```bash
./scripts/ai-verify.sh
```
Confirm output ends with `AI_VERIFY=PASS`.

## Step 6 — Visual Proof & PR
- Capture a screenshot or short demo GIF of the working mini-app and embed it in the PR description.
- Fill out `.github/PULL_REQUEST_TEMPLATE.md` completely.
- Never modify protected CI/validator files as part of a mini-app PR.
