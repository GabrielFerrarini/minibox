#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

ERRORS=0
fail() {
  echo "❌ STRUCTURE ERROR: $1" >&2
  ERRORS=$((ERRORS + 1))
}

pass() {
  echo "✅ $1"
}

echo "==> Validating MiniBox repository structure..."

# 1. Required repository governance files
for required_file in \
  "Package.swift" \
  "README.md" \
  "CONTRIBUTING.md" \
  "LICENSE" \
  ".github/PULL_REQUEST_TEMPLATE.md" \
  "Sources/MiniBoxCore/MiniApp.swift" \
  "Sources/MiniBoxCatalog/MiniBoxCatalog.swift"; do
  if [[ ! -f "$required_file" ]]; then
    fail "Missing required file: $required_file"
  fi
done

# 2. Shell script syntax and executable bit checks
for script in scripts/*.sh; do
  if ! bash -n "$script"; then
    fail "Shell syntax error in $script"
  fi
  if [[ ! -x "$script" ]]; then
    fail "Script is not executable (run chmod +x): $script"
  fi
done
pass "All scripts/*.sh pass syntax and permission checks"

# 3. Validate every *Tool mini-app module under Sources/
TOOL_COUNT=0
for dir in Sources/*Tool; do
  [[ -d "$dir" ]] || continue
  TOOL_COUNT=$((TOOL_COUNT + 1))
  MODULE="$(basename "$dir")"

  if ! grep -q "\"${MODULE}\"" Package.swift; then
    fail "Mini-app module '$MODULE' ($dir) is not declared in Package.swift"
  fi

  if ! grep -q "import ${MODULE}" Sources/MiniBoxCatalog/MiniBoxCatalog.swift; then
    fail "Mini-app module '$MODULE' is not imported in Sources/MiniBoxCatalog/MiniBoxCatalog.swift"
  fi

  if ! grep -rq ": MiniApp" "$dir"/*.swift 2>/dev/null; then
    fail "Mini-app module '$MODULE' has no type conforming to ': MiniApp'"
  fi

  pass "Mini-app module '$MODULE' is wired into Package.swift and MiniBoxCatalog"
done

if [[ "$TOOL_COUNT" -lt 1 ]]; then
  fail "No Sources/*Tool mini-app modules found"
fi

# 4. Ensure no build artifacts or unwanted local files are tracked in Git
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  BAD_TRACKED="$(git ls-files | grep -E '(^\.build/|^dist/|\.DS_Store$|\.env$|project\.yaml$)' || true)"
  if [[ -n "$BAD_TRACKED" ]]; then
    fail "Disallowed files tracked in Git:\n$BAD_TRACKED"
  else
    pass "No build artifacts or disallowed local files tracked in Git"
  fi
fi

# 5. Ensure MiniBoxCore stays platform-clean (does not import any *Tool module)
CORE_LEAKS="$(grep -rnE '^import [A-Za-z0-9]+Tool$' Sources/MiniBoxCore/ || true)"
if [[ -n "$CORE_LEAKS" ]]; then
  fail "MiniBoxCore must not depend on any *Tool module:\n$CORE_LEAKS"
else
  pass "MiniBoxCore has zero upward dependencies on *Tool modules"
fi

if [[ "$ERRORS" -gt 0 ]]; then
  echo ""
  echo "Structure validation failed with $ERRORS error(s)." >&2
  exit 1
fi

echo ""
echo "🎉 MiniBox structure validation passed ($TOOL_COUNT mini-app module(s) checked)."
