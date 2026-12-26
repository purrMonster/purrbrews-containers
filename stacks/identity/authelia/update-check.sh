#!/usr/bin/env bash
#
# update-check.sh: asked by scripts/update-node.sh before Authelia is updated. Changes nothing.
# Authelia binds to LLDAP as korat (PR 183), and its rules name one group per bot job (PR 182).
# Recreated before those exist in LLDAP, it can't sign anyone in. So it goes ahead only when:
#   - korat logs in to LLDAP with the AUTHELIA_LDAP_PASSWORD in secrets.env.local (never printed)
#   - the bot groups its rules name exist
# and it warns (without holding) about a bot still in a human group.
#
#   update-check.sh <node dir>      exit 0: go ahead; anything else: hold Authelia
#
set -uo pipefail
# shellcheck source=../../_lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../_lib/common.sh"
load_node "${1:?usage: update-check.sh <node dir>}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GROUPS_NEEDED=(service_accounts lldap_password_manager llm_api_group perch_api_group opencloud_bot_accounts purrbrews_wall_display)
BOTS=(luwak abyssinian scottishfold)
fail=0

steps() {
  cat <<'STEPS'
  Before Authelia can be updated, by hand:
    1. In LLDAP's UI: create korat (groups service_accounts and lldap_password_manager only; not
       with lldap-bootstrap.sh), and the groups llm_api_group, perch_api_group,
       opencloud_bot_accounts and purrbrews_wall_display if missing. Take luwak, abyssinian and
       scottishfold out of purrbrews_household, add scottishfold to lldap_strict_readonly; all
       three stay in service_accounts.
    2. On percolator, replace Authelia's LDAP password with korat's (setup-secrets asks for it once
       the old line is gone):
         sed -i '/^AUTHELIA_LDAP_PASSWORD=/d' /opt/purrbrews/stacks/identity/authelia/secrets.env.local
         cd /opt/purrbrews/nodes/percolator && ./setup-secrets.sh
    3. Type done where the update paused: it checks these again before Authelia goes ahead.
       (Skipped it? Later: update-fleet.sh --apply --node percolator --only authelia)
STEPS
}

# korat's login, through LLDAP's own web login on 127.0.0.1:17170; the password goes on stdin.
password="$(env_get "$here/secrets.env.local" AUTHELIA_LDAP_PASSWORD)"
if is_placeholder "$password"; then
  echo "  authelia: AUTHELIA_LDAP_PASSWORD has no value yet."; fail=1
else
  code="$(printf '%s' "$password" | python3 -c '
import json, sys, urllib.error, urllib.request
body = json.dumps({"username": "korat", "password": sys.stdin.read()}).encode()
req = urllib.request.Request("http://127.0.0.1:17170/auth/simple/login", data=body,
                             headers={"Content-Type": "application/json"})
try:
    print(urllib.request.urlopen(req, timeout=10).status)
except urllib.error.HTTPError as e:
    print(e.code)
except Exception:
    print("unreachable")
' 2>/dev/null)"
  case "$code" in
    200) echo "  authelia: korat logs in to LLDAP with the password Authelia has" ;;
    unreachable) echo "  authelia: LLDAP's login on 127.0.0.1:17170 doesn't answer"; fail=1 ;;
    *) echo "  authelia: korat can't log in to LLDAP with the password Authelia has (answer $code)"; fail=1 ;;
  esac
fi
unset password

# The groups, read-only from LLDAP's database as the file's owner (as the nightly backup reads it).
db="$(env_value DATA_DIR)/lldap/users.db"
if ! command -v sqlite3 >/dev/null; then
  echo "  authelia: sqlite3 isn't installed, so LLDAP's groups weren't checked"; fail=1
elif ! sudo test -e "$db"; then
  echo "  authelia: no LLDAP database at $db"; fail=1
else
  owner="$(sudo stat -c '%u:%g' "$db")"
  q() { sudo setpriv --reuid="${owner%:*}" --regid="${owner#*:}" --clear-groups sqlite3 -readonly -bail "$db" "$1" </dev/null; }
  have="$(q 'SELECT display_name FROM groups')" || { echo "  authelia: couldn't read LLDAP's groups"; fail=1; }
  for g in "${GROUPS_NEEDED[@]}"; do
    grep -qxF "$g" <<< "$have" || { echo "  authelia: LLDAP has no group $g"; fail=1; }
  done
  member="$(q "SELECT m.user_id FROM memberships m JOIN groups g ON g.group_id = m.group_id WHERE g.display_name = 'purrbrews_household'")" || true
  for b in "${BOTS[@]}"; do
    grep -qxF "$b" <<< "$member" && echo "  authelia: warning: $b is still in purrbrews_household (PR 182 takes it out)"
  done
fi

if [[ $fail -ne 0 ]]; then steps; exit 3; fi
exit 0
