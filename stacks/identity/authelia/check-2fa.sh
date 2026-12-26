#!/usr/bin/env bash
#
# check-2fa.sh: who has a second factor in Authelia, before AUTH_POLICY goes to
# two_factor. Name everyone who signs in to anything here; it fails when one
# of them has nothing enrolled, because the switch would lock that person out.
#
#   sudo ./check-2fa.sh <login> [login ...]      on percolator, as barista
#
# Reads Authelia's database read-only: login names and how many One-Time
# Password and passkey entries each has. Never the secrets, which are
# encrypted in there anyway. Service accounts (LLM, Gatus API, OpenCloud bots,
# the wall screen) don't belong on the list: their rules stay one_factor.
#
set -Eeuo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../_lib/common.sh
source "$DIR/../../_lib/common.sh"

case "${1:-}" in
  ''|-h|--help) sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
for login in "$@"; do
  [[ "$login" =~ ^[A-Za-z0-9._@-]+$ ]] || die "bad login name: $login"
done
[[ $EUID -eq 0 ]] || die "run with sudo: Authelia's data folder belongs to root."
command -v python3 >/dev/null || die "python3 not found."

load_node "$(this_node_dir)"
DATA_DIR="$(env_value DATA_DIR)"; DATA_DIR="${DATA_DIR:-/srv/data}"
DB="$DATA_DIR/authelia/data/db.sqlite3"
[[ -f "$DB" ]] || die "$DB not found: is Authelia on this node, and has it started once?"

python3 -I - "$DB" "$@" <<'EOF'
import sqlite3, sys
db, logins = sys.argv[1], sys.argv[2:]
con = sqlite3.connect(f'file:{db}?mode=ro', uri=True)
def count(table, login):
    return con.execute(f'SELECT COUNT(*) FROM {table} WHERE username = ?', (login,)).fetchone()[0]
missing = []
for login in logins:
    totp, passkeys = count('totp_configurations', login), count('webauthn_credentials', login)
    state = 'ok' if totp or passkeys else 'NOTHING ENROLLED'
    print(f'{login:<20} one-time password: {"yes" if totp else "no ":<4} passkeys: {passkeys}   {state}')
    if not totp and not passkeys:
        missing.append(login)
    elif totp + passkeys == 1:
        print(f'{"":<20} only one way in: a lost phone means an SSH reset (README, "Lost phone")')
if missing:
    print(f'\nNot ready for two_factor: {", ".join(missing)} would be locked out.')
    sys.exit(1)
print('\nReady: everyone named has a second factor.')
EOF
