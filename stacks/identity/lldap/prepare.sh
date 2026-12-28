#!/usr/bin/env bash
#
# prepare.sh: run by compose.sh before `up`. Makes LLDAP's LDAPS certificate the
# first time, and again only when a piece is missing:
#
#   ${DATA_DIR}/lldap/tls/        lldap.key and lldap.crt, which LLDAP serves on
#                                 6360 once LLDAP_LDAPS_ENABLED=true (inside its
#                                 /data, so in its backup)
#   ${DATA_DIR}/lldap-ca-public/  ca.crt, which clients trust (meowGram's bot
#                                 sign-in mounts this folder)
#
# Who needs it: meowGram checks every bot request against LLDAP and accepts only
# ldaps://. Authelia and Radicale stay on plain ldap://lldap:3890, which never
# leaves the proxy network.
#
# The certificate names `lldap`, its name on the proxy network; nothing outside
# this node reaches 6360 (no published port). A one-off private CA signs it and
# its key is thrown away at once, so there is no CA key to keep safe. Ten years.
# To replace it: delete both folders, `./compose.sh lldap up -d`, then
# `./compose.sh meowgram up -d` so meowGram reads the new ca.crt.
set -euo pipefail

DATA_DIR="${1:?usage: prepare.sh <DATA_DIR>}"
TLS="$DATA_DIR/lldap/tls"
PUB="$DATA_DIR/lldap-ca-public"

SUDO=()
[[ $EUID -eq 0 ]] || SUDO=(sudo)

if "${SUDO[@]}" test -s "$TLS/lldap.crt" && "${SUDO[@]}" test -s "$TLS/lldap.key" && "${SUDO[@]}" test -s "$PUB/ca.crt"; then
  exit 0
fi
command -v openssl >/dev/null || { echo "lldap/prepare.sh: openssl is needed (apt install openssl)." >&2; exit 1; }

echo "lldap/prepare.sh: making LLDAP's LDAPS certificate (one-off private CA, 10 years)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
(umask 077
 openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -sha256 \
   -keyout "$tmp/ca.key" -out "$tmp/ca.crt" -subj "/CN=purrBrews LLDAP CA" \
   -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
 openssl req -newkey rsa:3072 -nodes -keyout "$tmp/lldap.key" -out "$tmp/lldap.csr" -subj "/CN=lldap" 2>/dev/null
 printf 'basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:lldap\n' > "$tmp/ext"
 openssl x509 -req -in "$tmp/lldap.csr" -CA "$tmp/ca.crt" -CAkey "$tmp/ca.key" -CAcreateserial \
   -days 3650 -sha256 -extfile "$tmp/ext" -out "$tmp/lldap.crt" 2>/dev/null)
openssl verify -CAfile "$tmp/ca.crt" "$tmp/lldap.crt" >/dev/null || { echo "lldap/prepare.sh: the new certificate doesn't verify." >&2; exit 1; }

# LLDAP runs as the ops user (PUID:PGID in its compose file), which runs this script.
"${SUDO[@]}" install -d -m 700 -o "$(id -u)" -g "$(id -g)" "$TLS"
"${SUDO[@]}" install -m 600 -o "$(id -u)" -g "$(id -g)" "$tmp/lldap.key" "$TLS/lldap.key"
"${SUDO[@]}" install -m 644 -o "$(id -u)" -g "$(id -g)" "$tmp/lldap.crt" "$TLS/lldap.crt"
"${SUDO[@]}" install -d -m 755 -o 0 -g 0 "$PUB"
"${SUDO[@]}" install -m 644 -o 0 -g 0 "$tmp/ca.crt" "$PUB/ca.crt"
echo "lldap/prepare.sh: certificate ready; clients trust $PUB/ca.crt"
