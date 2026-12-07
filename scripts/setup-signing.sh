#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="${MINIBOX_SIGN_IDENTITY:-MiniBox Local Dev}"
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"

if security find-certificate -c "$CERT_NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "✅ Local code-signing certificate '$CERT_NAME' already exists in login keychain."
  security find-identity -p codesigning "$KEYCHAIN" | grep -F "$CERT_NAME" || true
  exit 0
fi

echo "==> Creating persistent local code-signing certificate '$CERT_NAME'..."
echo "    This gives MiniBox.app a stable macOS code signature so Screen Recording"
echo "    permission persists across local rebuilds and updates."

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.conf" <<EOF
[ req ]
default_bits       = 2048
distinguished_name = req_distinguished_name
x509_extensions    = v3_codesign
prompt             = no

[ req_distinguished_name ]
CN = ${CERT_NAME}

[ v3_codesign ]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
subjectKeyIdentifier = hash
EOF

openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/cert.conf" \
  2>/dev/null

# Export PKCS#12 with legacy-compatible macOS keychain encryption
PASS="minibox-local-cert-import"
openssl pkcs12 -export \
  -legacy \
  -out "$TMP_DIR/cert.p12" \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -passout "pass:${PASS}" \
  2>/dev/null || \
openssl pkcs12 -export \
  -out "$TMP_DIR/cert.p12" \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -passout "pass:${PASS}" \
  2>/dev/null

security import "$TMP_DIR/cert.p12" \
  -k "$KEYCHAIN" \
  -P "$PASS" \
  -T /usr/bin/codesign \
  -T /usr/bin/security >/dev/null

echo "✅ Installed '$CERT_NAME' into $KEYCHAIN."
echo "    Future runs of ./scripts/build-app.sh will automatically sign MiniBox.app with it."
