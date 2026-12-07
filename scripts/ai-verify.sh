#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "============================================================"
echo " MiniBox AI Verification Gate (./scripts/ai-verify.sh)"
echo "============================================================"

echo ""
echo "[1/4] Structure, boundaries & rule manifest..."
./scripts/validate-structure.sh

echo ""
echo "[2/4] Unit tests & MiniApp contract invariants..."
./scripts/test.sh

echo ""
echo "[3/4] Release macOS .app bundle build..."
./scripts/build-app.sh

echo ""
echo "[4/4] Bundle integrity & code signature verification..."
test -x dist/MiniBox.app/Contents/MacOS/MiniBox
test -f dist/MiniBox.app/Contents/Resources/AppIcon.icns
plutil -lint dist/MiniBox.app/Contents/Info.plist
codesign --verify --deep --strict dist/MiniBox.app

echo ""
echo "============================================================"
echo " AI_VERIFY=PASS"
echo " Ready for PR — remember to attach a screenshot/GIF for UI!"
echo "============================================================"
