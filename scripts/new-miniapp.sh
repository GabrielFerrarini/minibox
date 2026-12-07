#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  cat <<EOF
Usage: ./scripts/new-miniapp.sh <PascalCaseName> [options]

Example:
  ./scripts/new-miniapp.sh ColorDrop --category capture --symbol eyedropper --tagline "Pick any color on screen and copy HEX/RGB."

Options:
  --category <name>   One of: capture, developer, productivity, text, system (default: productivity)
  --symbol <name>     SF Symbol name (default: sparkles)
  --tagline <text>    Short one-line description (<= 160 chars)
  -h, --help          Show this help
EOF
}

if [[ $# -lt 1 || "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

RAW_NAME="$1"
shift

if [[ ! "$RAW_NAME" =~ ^[A-Z][A-Za-z0-9]{1,28}$ ]]; then
  echo "ERROR: Name '$RAW_NAME' must be PascalCase alphanumeric (e.g. ColorDrop, JsonLint, QuickTimer)." >&2
  exit 1
fi

CATEGORY="productivity"
SYMBOL="sparkles"
TAGLINE="Focused utility mini-app inside MiniBox."

while [[ $# -gt 0 ]]; do
  case "$1" in
    --category)
      CATEGORY="${2:-}"
      shift 2
      ;;
    --symbol)
      SYMBOL="${2:-}"
      shift 2
      ;;
    --tagline)
      TAGLINE="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      usage
      exit 1
      ;;
  esac
done

case "$CATEGORY" in
  capture|developer|productivity|text|system) ;;
  *)
    echo "ERROR: Invalid --category '$CATEGORY'. Choose: capture, developer, productivity, text, system." >&2
    exit 1
    ;;
esac

# Convert PascalCase -> kebab-case (e.g. ColorDrop -> color-drop)
KEBAB_ID="$(echo "$RAW_NAME" | sed -E 's/([a-z0-9])([A-Z])/\1-\2/g' | tr '[:upper:]' '[:lower:]')"
MODULE_NAME="${RAW_NAME}Tool"
TOOL_DIR="$ROOT_DIR/Sources/$MODULE_NAME"
TEST_FILE="$ROOT_DIR/Tests/MiniBoxTests/${RAW_NAME}Tests.swift"

if [[ -d "$TOOL_DIR" ]]; then
  echo "ERROR: $TOOL_DIR already exists." >&2
  exit 1
fi

mkdir -p "$TOOL_DIR"

cat > "$TOOL_DIR/${RAW_NAME}MiniApp.swift" <<EOF
import MiniBoxCore
import SwiftUI

@MainActor
public final class ${RAW_NAME}MiniApp: MiniApp {
    public let id = "${KEBAB_ID}"
    public let name = "${RAW_NAME}"
    public let tagline = "${TAGLINE}"
    public let symbolName = "${SYMBOL}"
    public let accentColor = Color.accentColor
    public let category: MiniAppCategory = .${CATEGORY}
    public let defaultHotkey: HotkeyDescriptor? = nil

    public init() {}

    public var menuActions: [MiniAppMenuAction] {
        [
            MiniAppMenuAction(
                id: "${KEBAB_ID}.open",
                title: "Open ${RAW_NAME}",
                symbolName: "${SYMBOL}"
            ) { [weak self] in
                self?.triggerPrimaryAction()
            }
        ]
    }

    public func triggerPrimaryAction() {
        // Standalone window mini-apps are automatically opened by MiniBox when makeMainView() is non-nil.
    }

    public func makeMainView() -> AnyView? {
        AnyView(${RAW_NAME}MainView())
    }
}
EOF

cat > "$TOOL_DIR/${RAW_NAME}MainView.swift" <<EOF
import MiniBoxCore
import SwiftUI

public struct ${RAW_NAME}MainView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "${SYMBOL}")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(Color.accentColor)

            Text("${RAW_NAME}")
                .font(.title2.bold())

            Text("${TAGLINE}")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            Button("Say Hello") {
                ToastHUD.shared.show(
                    title: "${RAW_NAME} Ready",
                    subtitle: "Edit Sources/${MODULE_NAME}/${RAW_NAME}MainView.swift"
                )
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(28)
        .frame(minWidth: 420, minHeight: 280)
    }
}
EOF

cat > "$TEST_FILE" <<EOF
import MiniBoxCore
import ${MODULE_NAME}
import Testing

@Suite("${RAW_NAME} Mini-App Tests")
struct ${RAW_NAME}Tests {

    @Test("${RAW_NAME}MiniApp satisfies MiniBox contract invariants")
    @MainActor
    func contractValidation() {
        let app = ${RAW_NAME}MiniApp()
        let violations = MiniAppContractValidator.validate([app])
        #expect(violations.isEmpty, "Violations: \(violations)")
    }
}
EOF

cat <<EOF
==> Scaffolded new mini-app '${RAW_NAME}' (id: '${KEBAB_ID}'):
    - Sources/${MODULE_NAME}/${RAW_NAME}MiniApp.swift
    - Sources/${MODULE_NAME}/${RAW_NAME}MainView.swift
    - Tests/MiniBoxTests/${RAW_NAME}Tests.swift

Next steps to wire it in:
  1. In Package.swift:
     - Add product: .library(name: "${MODULE_NAME}", targets: ["${MODULE_NAME}"])
     - Add target:  .target(name: "${MODULE_NAME}", dependencies: ["MiniBoxCore"], path: "Sources/${MODULE_NAME}")
     - Add "${MODULE_NAME}" to MiniBoxCatalog and MiniBoxTests dependencies.
  2. In Sources/MiniBoxCatalog/MiniBoxCatalog.swift:
     - Add: import ${MODULE_NAME}
     - Add: registry.register(${RAW_NAME}MiniApp())
  3. Validate & test locally:
     ./scripts/validate-structure.sh
     ./scripts/test.sh
     ./scripts/build-app.sh --install
EOF
