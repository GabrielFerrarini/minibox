#!/usr/bin/env bash
set -euo pipefail

# Installs a zero-drag local Git `pre-push` hook that runs `./scripts/ai-verify.sh --fast`
# (~3-8s: structure + AppKit/Swift6 static auditor + diff-aware incremental tests).
# Intentionally leaves `git commit` untouched so local commits stay instant.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS_DIR="$(git -C "$ROOT_DIR" rev-parse --git-path hooks)"
HOOK_PATH="${HOOKS_DIR}/pre-push"

mkdir -p "$HOOKS_DIR"
cat > "$HOOK_PATH" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(git rev-parse --show-toplevel)"
cd "$ROOT_DIR"

echo "==> MiniBox pre-push gate (./scripts/ai-verify.sh --fast)..."
./scripts/ai-verify.sh --fast
EOF

chmod +x "$HOOK_PATH"
echo "✅ Installed fast MiniBox pre-push hook at: ${HOOK_PATH}"
echo "   Runs L0 static/AppKit audit + diff-aware tests before push (bypass with: git push --no-verify)."
