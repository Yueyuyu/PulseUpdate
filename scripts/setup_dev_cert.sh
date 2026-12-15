#!/bin/bash
# Optional developer-only signing identity. Does not change keychain or trust settings.
set -euo pipefail
umask 077
if [[ "${1:-}" != --generate ]]; then
  echo "Pass --generate to make a local encrypted signing identity. No Keychain import is performed."
  exit 0
fi
dir=$(mktemp -d "$HOME/.pulseupdate-signing.XXXXXXXX")
cat > "$dir/openssl.cnf" <<'CONF'
[req]
prompt = no
distinguished_name = dn
x509_extensions = codesign
[dn]
CN = PulseUpdate Local Development
[codesign]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
openssl req -newkey rsa:3072 -x509 -sha256 -days 365 -config "$dir/openssl.cnf" -keyout "$dir/key.pem" -out "$dir/cert.pem"
openssl pkcs12 -export -in "$dir/cert.pem" -inkey "$dir/key.pem" -out "$dir/identity.p12"
echo "Encrypted identity created outside the repository. Use Keychain Access for manual import."
echo "$dir/identity.p12"
