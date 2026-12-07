## Summary

<!-- Briefly describe what this PR adds or fixes. -->

## Type of Change

- [ ] New Mini-App (`Sources/<Name>Tool/`)
- [ ] Feature / improvement to existing Mini-App or Host Shell
- [ ] Bug fix
- [ ] Tests / CI / Documentation

## Screenshots / Demo

<!--
REQUIRED for all new mini-apps and UI changes!
Drag & drop at least one screenshot, GIF, or screen recording below.
(Pro tip: capture one with MiniBox SnapShot via ⌘⇧X and paste it right here!)
-->

## How to Test

1.
2.
3.

## Checklist

- [ ] `./scripts/validate-structure.sh` passes locally
- [ ] `./scripts/test.sh` passes locally (including unit tests for new behavior)
- [ ] `./scripts/build-app.sh` builds a clean `MiniBox.app` bundle
- [ ] If adding a new mini-app:
  - [ ] Lives in `Sources/<Name>Tool/` and depends only on `MiniBoxCore`
  - [ ] Registered in `Sources/MiniBoxCatalog/MiniBoxCatalog.swift` and `Package.swift`
  - [ ] Includes unit tests under `Tests/MiniBoxTests/`
  - [ ] Includes screenshot(s) or demo GIF above
