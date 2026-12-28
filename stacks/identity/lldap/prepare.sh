#!/usr/bin/env bash
#
# prepare.sh: run by compose.sh before `up`. Makes LLDAP's LDAPS certificate the
# first time, and never again:
#
#   ${DATA_DIR}/lldap/ldaps/     cert.pem and key.pem, read by LLDAP only
#   ${DATA_DIR}/lldap-tls/       a copy of cert.pem, which meowGram's server trusts
#
# Self-signed for the one name `lldap` (the proxy network), ten years, so there is
# no CA key to look after. LLDAP doesn't start with LDAPS on and a broken pair, and
# nobody can sign in without LLDAP, so a pair that doesn't fit stops the `up` here,
# while the old container still runs.
# To replace it: delete both folders' files, then recreate lldap and meowgram.
set -euo pipefail

DATA_DIR="${1:?usage: prepare.sh <DATA_DIR>}"
OWN="$DATA_DIR/lldap/ldaps"
PUB="$DATA_DIR/lldap-tls"

SUDO=()
[[ $EUID -eq 0 ]] || SUDO=(sudo)
command -v openssl >/dev/null || { echo "lldap/prepare.sh: openssl is needed (apt install openssl)." >&2; exit 1; }

if ! "${SUDO[@]}" test -e "$OWN/cert.pem" && ! "${SUDO[@]}" test -e "$OWN/key.pem"; then
  echo "lldap/prepare.sh: making LLDAP's LDAPS certificate (10 years)"
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -sha256 -keyout "$tmp/key.pem" -out "$tmp/cert.pem" \
    -subj "/CN=lldap" -addext "subjectAltName=DNS:lldap" -addext "extendedKeyUsage=serverAuth" 2>/dev/null
  # LLDAP's own start hands everything under its folder to its user.
  "${SUDO[@]}" install -d -m 700 -o 0 -g 0 "$OWN"
  "${SUDO[@]}" install -m 600 -o 0 -g 0 "$tmp/key.pem" "$tmp/cert.pem" "$OWN/"
fi

cert="$("${SUDO[@]}" openssl x509 -in "$OWN/cert.pem" -noout -pubkey 2>/dev/null || true)"
key="$("${SUDO[@]}" openssl pkey -in "$OWN/key.pem" -pubout 2>/dev/null || true)"
if [[ -z "$cert" || "$cert" != "$key" ]]; then
  echo "lldap/prepare.sh: $OWN/cert.pem and key.pem don't belong together. Delete both and run this again." >&2
  exit 1
fi
"${SUDO[@]}" install -d -m 755 -o 0 -g 0 "$PUB"
"${SUDO[@]}" cmp -s "$OWN/cert.pem" "$PUB/cert.pem" || "${SUDO[@]}" install -m 644 -o 0 -g 0 "$OWN/cert.pem" "$PUB/cert.pem"
