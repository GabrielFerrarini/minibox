#!/usr/bin/env bash
set -euo pipefail

# Deterministic Pre-Deploy Artifact & Auto-Update Contract Verifier (L2/L3 Gate)
# Verifies bundle structure, Info.plist, Bundle ID stability, SemVer, arm64 Mach-O,
# binary size budget, strict code signature, live headless `--smoke-check`, and (when
# --zip is provided) SHA-256 + ditto unzip + post-unzip signature & smoke check.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/MiniBox.app"
EXPECTED_VERSION=""
ZIP_PATH=""
MAX_BINARY_MB="${MINIBOX_MAX_BINARY_MB:-45}"
EXPECTED_BUNDLE_ID="com.tiago.minibox"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)
      APP_BUNDLE="$2"
      shift 2
      ;;
    --expected-version)
      EXPECTED_VERSION="${2#v}"
      shift 2
      ;;
    --zip)
      ZIP_PATH="$2"
      shift 2
      ;;
    --max-binary-mb)
      MAX_BINARY_MB="$2"
      shift 2
      ;;
    *)
      echo "ERROR: Unknown option '$1'" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$EXPECTED_VERSION" && -f "$ROOT_DIR/VERSION" ]]; then
  EXPECTED_VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
  EXPECTED_VERSION="${EXPECTED_VERSION#v}"
fi

verify_app_bundle() {
  local bundle="$1"
  local label="$2"
  local bin="$bundle/Contents/MacOS/MiniBox"
  local plist="$bundle/Contents/Info.plist"
  local icon="$bundle/Contents/Resources/AppIcon.icns"

  echo "==> Verifying ${label}: ${bundle}"
  test -x "$bin" || { echo "❌ Missing executable: $bin" >&2; exit 1; }
  test -f "$icon" || { echo "❌ Missing AppIcon.icns: $icon" >&2; exit 1; }
  plutil -lint "$plist" >/dev/null

  local actual_bundle_id
  actual_bundle_id="$(plutil -extract CFBundleIdentifier raw "$plist")"
  if [[ "$actual_bundle_id" != "$EXPECTED_BUNDLE_ID" ]]; then
    echo "❌ Auto-update contract violated: CFBundleIdentifier is '$actual_bundle_id', expected '$EXPECTED_BUNDLE_ID'" >&2
    exit 1
  fi

  local actual_version
  actual_version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
  if [[ -n "$EXPECTED_VERSION" && "$actual_version" != "$EXPECTED_VERSION" ]]; then
    echo "❌ Version mismatch: Info.plist has '$actual_version', expected '$EXPECTED_VERSION'" >&2
    exit 1
  fi

  local archs
  archs="$(lipo -archs "$bin")"
  if ! echo "$archs" | grep -qw "arm64"; then
    echo "❌ Missing arm64 slice in Mach-O binary (found: $archs)" >&2
    exit 1
  fi

  local size_bytes size_mb
  size_bytes="$(stat -f%z "$bin")"
  size_mb="$(awk "BEGIN { printf \"%.1f\", $size_bytes / (1024 * 1024) }")"
  local max_bytes=$((MAX_BINARY_MB * 1024 * 1024))
  if (( size_bytes > max_bytes )); then
    echo "❌ Binary size regression: ${size_mb} MB exceeds budget of ${MAX_BINARY_MB} MB" >&2
    exit 1
  fi

  codesign --verify --deep --strict "$bundle"

  # Run live headless smoke-check on the actual signed binary inside an isolated HOME
  local tmp_home
  tmp_home="$(mktemp -d)"
  trap 'rm -rf "${tmp_home:-}"' RETURN

  local smoke_out
  if ! smoke_out="$(HOME="$tmp_home" "$bin" --smoke-check)"; then
    echo "❌ Live binary --smoke-check FAILED for ${label}:" >&2
    echo "$smoke_out" >&2
    exit 1
  fi
  if ! echo "$smoke_out" | grep -q '"status":"ok"'; then
    echo "❌ Live binary --smoke-check returned unexpected output:" >&2
    echo "$smoke_out" >&2
    exit 1
  fi

  echo "✅ ${label} verified: v${actual_version} | ${actual_bundle_id} | ${archs} | ${size_mb} MB | codesign OK"
  echo "   smoke-check: ${smoke_out}"
}

verify_app_bundle "$APP_BUNDLE" "built MiniBox.app"

if [[ -n "$ZIP_PATH" ]]; then
  echo "==> Verifying release archive & simulating MiniBoxUpdater install flow..."
  test -f "$ZIP_PATH" || { echo "❌ Missing release zip: $ZIP_PATH" >&2; exit 1; }
  local_sha="${ZIP_PATH}.sha256"
  test -f "$local_sha" || { echo "❌ Missing SHA-256 checksum file: $local_sha" >&2; exit 1; }

  (cd "$(dirname "$ZIP_PATH")" && shasum -a 256 -c "$(basename "$local_sha")")

  UNZIP_DIR="$(mktemp -d)"
  trap 'rm -rf "$UNZIP_DIR"' EXIT
  ditto -xk "$ZIP_PATH" "$UNZIP_DIR"
  verify_app_bundle "$UNZIP_DIR/MiniBox.app" "unzipped release archive MiniBox.app"
fi
