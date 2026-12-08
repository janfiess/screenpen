#!/bin/zsh
# Creates a stable, self-signed code-signing identity in a project-local keychain.
# A stable signature lets macOS keep the Screen Recording permission across rebuilds
# (ad-hoc signatures change with every build, so the permission would be lost each time).
set -euo pipefail
cd "$(dirname "$0")/.."

DIR=signing
KC="$PWD/$DIR/screenpen.keychain-db"
PW=screenpen
NAME="Screenpen Local Signing"

if [[ -f "$KC" ]]; then
  echo "Signing keychain exists: $KC"
  exit 0
fi

mkdir -p $DIR
TMP=$(mktemp -d)
cat > $TMP/cert.cnf <<EOF
[ req ]
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = $NAME
[ ext ]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout $TMP/key.pem -out $TMP/cert.pem -config $TMP/cert.cnf 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey $TMP/key.pem -in $TMP/cert.pem \
  -name "$NAME" -out $TMP/id.p12 -passout pass:$PW 2>/dev/null

security create-keychain -p $PW "$KC"
security set-keychain-settings "$KC"          # no auto-lock
security unlock-keychain -p $PW "$KC"
security import $TMP/id.p12 -k "$KC" -P $PW -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k $PW "$KC" >/dev/null
rm -rf $TMP
echo "Created signing identity '$NAME' in $KC"
