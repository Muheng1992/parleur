#!/bin/bash
# One-time setup: creates a self-signed code signing certificate in the user's
# login keychain. Using a stable cert (instead of ad-hoc) makes macOS TCC bind
# the Accessibility grant to the cert identity, so rebuilds no longer invalidate
# the grant. This is the poor man's substitute for an Apple Developer ID cert
# (which costs $99/yr and is required for distribution to other users).
#
# Run once per machine. Safe to re-run — will skip if the cert already exists.
#
# After running this, put CODE_SIGN_IDENTITY = Parleur Local Signing in
# Config/Signing.local.xcconfig and run `xcodegen generate`. If you ever
# rotate / delete the cert, you WILL need to re-grant Accessibility once.

set -euo pipefail

CERT_NAME="Parleur Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

# Idempotent: bail out if the cert is already there.
if security find-identity -v -p codesigning "$KEYCHAIN" | grep -q "$CERT_NAME"; then
    echo "Certificate '$CERT_NAME' already exists in login keychain — nothing to do."
    echo "Set CODE_SIGN_IDENTITY = $CERT_NAME in Config/Signing.local.xcconfig, then xcodegen generate."
    exit 0
fi

TEMP_DIR=$(mktemp -d)
trap "rm -rf '$TEMP_DIR'" EXIT

cat > "$TEMP_DIR/cert.conf" <<EOF
[req]
distinguished_name = dn
prompt = no
req_extensions = v3_req

[dn]
CN = $CERT_NAME
O = Parleur Dev
OU = Local

[v3_req]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

echo "Generating key + self-signed certificate (10 year validity)…"
openssl req -x509 -newkey rsa:2048 \
    -keyout "$TEMP_DIR/key.pem" \
    -out "$TEMP_DIR/cert.pem" \
    -days 3650 \
    -nodes \
    -config "$TEMP_DIR/cert.conf" \
    -extensions v3_req \
    >/dev/null 2>&1

openssl pkcs12 -export \
    -in "$TEMP_DIR/cert.pem" \
    -inkey "$TEMP_DIR/key.pem" \
    -out "$TEMP_DIR/cert.p12" \
    -name "$CERT_NAME" \
    -passout pass: \
    >/dev/null 2>&1

echo "Importing certificate into login keychain…"
# -T /usr/bin/codesign lets codesign use it without re-prompting for keychain
# password on every invocation.
security import "$TEMP_DIR/cert.p12" \
    -k "$KEYCHAIN" \
    -P "" \
    -T /usr/bin/codesign \
    >/dev/null

echo "Marking certificate as trusted for code signing…"
# Login-keychain trust only — no sudo needed. You may see a password prompt
# from Keychain Access the first time; that is macOS confirming the trust
# decision, not a permission error.
security add-trusted-cert \
    -r trustRoot \
    -p codeSign \
    -k "$KEYCHAIN" \
    "$TEMP_DIR/cert.pem" \
    >/dev/null 2>&1 || {
    echo "⚠️  Could not auto-trust the cert. Run this once manually:"
    echo "  security add-trusted-cert -r trustRoot -p codeSign -k \"$KEYCHAIN\" \"$TEMP_DIR/cert.pem\""
    echo "Or open Keychain Access → login → Certificates → '$CERT_NAME' → double-click → Trust → When using this certificate: Always Trust."
}

echo ""
echo "✓ Done. Verify with:"
echo "  security find-identity -v -p codesigning | grep \"$CERT_NAME\""
echo ""
echo "Next: set CODE_SIGN_IDENTITY = $CERT_NAME in Config/Signing.local.xcconfig, then run xcodegen generate."
