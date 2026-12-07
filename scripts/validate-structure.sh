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

echo "==> Validating MiniBox repository structure & AI rules..."

# 1. Required repository governance & AI rule files
for required_file in \
  "Package.swift" \
  "README.md" \
  "CONTRIBUTING.md" \
  "CLAUDE.md" \
  "AGENTS.md" \
  "minibox.rules.json" \
  "LICENSE" \
  ".cursor/rules/minibox-contributor.mdc" \
  ".github/copilot-instructions.md" \
  ".claude/skills/add-miniapp/SKILL.md" \
  ".github/PULL_REQUEST_TEMPLATE.md" \
  "Sources/MiniBoxCore/MiniApp.swift" \
  "Sources/MiniBoxCore/MiniAppContractValidator.swift" \
  "Sources/MiniBoxCatalog/MiniBoxCatalog.swift"; do
  if [[ ! -f "$required_file" && ! -L "$required_file" ]]; then
    fail "Missing required file: $required_file"
  fi
done

# 2. Validate minibox.rules.json is valid JSON
if command -v python3 >/dev/null 2>&1; then
  if ! python3 -m json.tool minibox.rules.json >/dev/null 2>&1; then
    fail "minibox.rules.json is not valid JSON"
  else
    pass "minibox.rules.json is valid JSON"
  fi
fi

# 3. Shell script syntax and executable bit checks
for script in scripts/*.sh; do
  if ! bash -n "$script"; then
    fail "Shell syntax error in $script"
  fi
  if [[ ! -x "$script" ]]; then
    fail "Script is not executable (run chmod +x): $script"
  fi
done
pass "All scripts/*.sh pass syntax and permission checks"

# 4. Validate every *Tool mini-app module under Sources/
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

  # Enforce R01: *Tool modules must never import sibling *Tool modules, MiniBoxCatalog, or MiniBoxApp
  FORBIDDEN_IMPORTS="$(grep -rnE '^import ([A-Za-z0-9]+Tool|MiniBoxCatalog|MiniBoxApp)$' "$dir"/ || true)"
  if [[ -n "$FORBIDDEN_IMPORTS" ]]; then
    fail "Rule R01 violated in '$MODULE' (forbidden cross-module import):\n$FORBIDDEN_IMPORTS"
  fi

  # Enforce R10: every *Tool module must be imported/tested in Tests/MiniBoxTests/
  if ! grep -rq "import ${MODULE}" Tests/MiniBoxTests/*.swift 2>/dev/null; then
    fail "Rule R10 violated: '$MODULE' has no test file importing it under Tests/MiniBoxTests/"
  fi

  pass "Mini-app module '$MODULE' passes wiring, isolation (R01), and test coverage (R10)"
done

if [[ "$TOOL_COUNT" -lt 1 ]]; then
  fail "No Sources/*Tool mini-app modules found"
fi

# 5. Ensure no build artifacts or unwanted local files are tracked in Git
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  BAD_TRACKED="$(git ls-files | grep -E '(^\.build/|^dist/|\.DS_Store$|\.env$|project\.yaml$)' || true)"
  if [[ -n "$BAD_TRACKED" ]]; then
    fail "Disallowed files tracked in Git:\n$BAD_TRACKED"
  else
    pass "No build artifacts or disallowed local files tracked in Git"
  fi
fi

# 6. Enforce R02: MiniBoxCore stays platform-clean (never imports any *Tool, Catalog, or App module)
CORE_LEAKS="$(grep -rnE '^import ([A-Za-z0-9]+Tool|MiniBoxCatalog|MiniBoxApp)$' Sources/MiniBoxCore/ || true)"
if [[ -n "$CORE_LEAKS" ]]; then
  fail "Rule R02 violated: MiniBoxCore must not import tool/catalog/app modules:\n$CORE_LEAKS"
else
  pass "MiniBoxCore is pure (R02 — zero upward dependencies)"
fi

if [[ "$ERRORS" -gt 0 ]]; then
  echo ""
  echo "Structure validation failed with $ERRORS error(s)." >&2
  exit 1
fi

echo ""
echo "🎉 MiniBox structure & AI rule validation passed ($TOOL_COUNT mini-app module(s) checked)."
