#!/usr/bin/env bash
# prepare.sh: run by compose.sh before `up`. meowGram 3.1's Web Push signs each
# push with one P-256 key. Made here, on percolator, the first time and never
# again: a new key means everyone turns notifications on again. Nothing prints
# it. With MEOWGRAM_WEB_PUSH_ENABLED=false the server doesn't read it.
set -euo pipefail

DIR="${1:?usage: prepare.sh <DATA_DIR>}/meowgram/secrets"
KEY="$DIR/web-push-key.pem"

SUDO=()
[[ $EUID -eq 0 ]] || SUDO=(sudo)

"${SUDO[@]}" test -s "$KEY" && exit 0
command -v openssl >/dev/null || { echo "meowgram/prepare.sh: openssl is needed (apt install openssl)." >&2; exit 1; }
"${SUDO[@]}" test -d "$DIR" || { echo "meowgram/prepare.sh: $DIR is missing (data-dirs makes it)." >&2; exit 1; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
(umask 077 && openssl ecparam -name prime256v1 -genkey -noout -out "$tmp/key.pem" 2>/dev/null)
openssl ec -in "$tmp/key.pem" -check -noout >/dev/null 2>&1 || { echo "meowgram/prepare.sh: openssl made no usable key." >&2; exit 1; }
# The server runs as 10001 and reads it; the ops user's group, as for the
# other files here (data-dirs).
"${SUDO[@]}" install -m 440 -o 10001 -g "$("${SUDO[@]}" stat -c %g "$DIR")" "$tmp/key.pem" "$KEY"
echo "meowgram/prepare.sh: Web Push key made at $KEY"
