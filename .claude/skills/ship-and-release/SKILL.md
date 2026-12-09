---
name: ship-and-release
description: Sync with main, verify with ./scripts/ai-verify.sh, commit small and cleanly, and ship changes through MiniBox's automatic GitHub Release + Auto-Update pipeline.
---

# Skill: Ship & Auto-Release a MiniBox Change

Use this skill whenever finishing ANY feature, fix, or improvement in `tyagow/minibox` so changes stay conflict-free and reach all users via MiniBox's Auto-Updater.

## Step 1 — Sync Before Starting (or Before Committing)
```bash
git fetch origin && git pull --rebase origin main
```
Resolve any conflict immediately on a small diff before adding more changes.

## Step 2 — Run the Verification Gate
```bash
./scripts/ai-verify.sh
```
Confirm exit code `0` and `AI_VERIFY=PASS` (structure rules R01–R16, all Swift Testing suites, release build, `plutil -lint`, and `codesign --verify`).

## Step 3 — Commit Small & Immediately
Ship **one cohesive feature or fix per commit** — do not leave finished work uncommitted across multiple tasks:
```bash
git status -s
git add <changed-files>
git commit -m "<concise imperative summary of the single change>"
```
- Never commit `.build/`, `dist/`, `.DS_Store`, `.env`, or `project.yaml`.
- Only add `[skip release]` to the commit message if the commit intentionally must NOT publish an auto-update build.

## Step 4 — Install Locally (Optional on macOS)
```bash
(pkill -x MiniBox || true) && sleep 0.5 && ./scripts/build-app.sh --install && open /Applications/MiniBox.app
```

## Step 5 — Push / Open PR → Automatic Release to All Users
- **Normal feature/fix:** Open a PR (with screenshot/GIF if UI changed) and merge to `main`.
  - `.github/workflows/release.yml` automatically detects the app change on `main`, auto-bumps the patch version (`v2.1.x`), builds + signs `MiniBox.app`, generates `MiniBox-vX.Y.Z-macos-arm64.zip` + `.sha256`, and publishes the GitHub Release.
  - Every user running MiniBox `v2.1.0+` gets notified automatically and updates with 1 click (**Update & Relaunch**).
- **Intentional minor/major release (e.g. `2.2.0`):**
  ```bash
  ./scripts/release.sh 2.2.0 --push
  ```
