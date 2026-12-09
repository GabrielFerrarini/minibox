#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ $# -lt 1 ]]; then
  echo "Usage: ./scripts/release.sh <version> [--push]" >&2
  echo "Example: ./scripts/release.sh 2.1.1 --push" >&2
  exit 1
fi

VERSION="${1#v}"
PUSH_RELEASE="${2:-}"

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.]+)?$ ]]; then
  echo "ERROR: Invalid semantic version '$VERSION' (expected X.Y.Z)" >&2
  exit 1
fi

TAG="v${VERSION}"

if git rev-parse "$TAG" >/dev/null 2>&1; then
  echo "ERROR: Git tag '$TAG' already exists." >&2
  exit 1
fi

printf '%s\n' "$VERSION" > "$ROOT_DIR/VERSION"
echo "==> Updated VERSION to $VERSION"

echo "==> Running full verification (./scripts/ai-verify.sh)..."
./scripts/ai-verify.sh

git add "$ROOT_DIR/VERSION"
if ! git diff --cached --quiet; then
  git commit -m "Release v${VERSION}"
fi

git tag -a "$TAG" -m "MiniBox ${TAG}"
echo "==> Created tag ${TAG}"

if [[ "$PUSH_RELEASE" == "--push" ]]; then
  git push origin main
  git push origin "$TAG"
  echo "==> Pushed main and ${TAG} — GitHub Actions will build & publish the release automatically."
else
  echo "==> Dry local release ready. Run:"
  echo "    git push origin main && git push origin ${TAG}"
fi
