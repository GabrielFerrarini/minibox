# GitHub Copilot Instructions — MiniBox

MiniBox is an AI-driven open-source modular macOS utility suite (Swift 6, AppKit + SwiftUI, macOS 14+).
Follow the canonical rules in `CLAUDE.md` and `minibox.rules.json`.

## Mandatory Checklist for Every Change
- **Sync & small commits:** Always `git fetch origin && git pull --rebase origin main` before starting. Commit and open a PR/push each cohesive feature or fix immediately once verified — never batch unrelated features.
- **New mini-app?** Scaffold with `./scripts/new-miniapp.sh <PascalCaseName> --category <cat> --symbol <sf-symbol> --tagline "<text>"`.
- **Strict module boundaries:** `Sources/<Name>Tool/` imports only `MiniBoxCore` + Apple frameworks. Never cross-import sibling `*Tool` modules. Never import `*Tool` inside `MiniBoxCore`. Use `MiniBoxHandoff`, `MiniBoxAI`, `MiniBoxMCPRegistry`, and `MiniBoxCommandSearch` for shared capabilities.
- **Registration:** Wire every new mini-app in `Package.swift` and `Sources/MiniBoxCatalog/MiniBoxCatalog.swift`.
- **Shortcuts:** All mini-app shortcuts are user-configurable via `MiniAppRegistry` + `HotkeyManager`. `SnapShot` defaults to `⌘⇧X`; new mini-apps should default to `nil` unless requested.
- **Tests:** Add deterministic Swift Testing unit tests in `Tests/MiniBoxTests/` including `MiniAppContractValidator.validate([app])`.
- **Verification Gate:** Run `./scripts/ai-verify.sh` locally and verify `AI_VERIFY=PASS` before committing or opening a PR.
- **Auto-Update & Releases:** Every merge to `main` changing app code automatically builds & publishes a GitHub Release (`MiniBox-vX.Y.Z-macos-arm64.zip` + `.sha256`) picked up by `MiniBoxUpdater`. Never break `com.tiago.minibox`, `VERSION`, or `MiniBoxUpdater.swift`.
- **PR Evidence:** Include at least one screenshot or demo GIF in the PR description for any UI change or new mini-app.
