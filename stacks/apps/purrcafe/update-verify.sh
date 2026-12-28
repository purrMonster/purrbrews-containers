#!/usr/bin/env bash
#
# update-verify.sh: run by scripts/update-node.sh at the end of an update on this node. Changes
# nothing. purrCafe reads Home Assistant on cellar with CAFE_HA_TOKEN; PR 182 moved the bots' LLDAP
# groups, so this checks that the token still opens Home Assistant's API (the token is never printed).
#
#   update-verify.sh <node dir>     exit 0: purrCafe still reads Home Assistant
#
set -uo pipefail
# shellcheck source=../../_lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../_lib/common.sh"
load_node "${1:?usage: update-verify.sh <node dir>}"
url="http://$(env_value CELLAR_LAN_IP purrcafe):8123/api/"
token="$(env_value CAFE_HA_TOKEN purrcafe)"
if is_placeholder "$token"; then echo "  purrcafe: no CAFE_HA_TOKEN, so its home panel is off by choice; nothing to check"; exit 0; fi
code="$(printf '%s' "$token" | python3 -c '
import sys, urllib.error, urllib.request
req = urllib.request.Request(sys.argv[1], headers={"Authorization": "Bearer " + sys.stdin.read().strip()})
try:
    print(urllib.request.urlopen(req, timeout=10).status)
except urllib.error.HTTPError as e:
    print(e.code)
except Exception:
    print("unreachable")
' "$url" 2>/dev/null)"
unset token
case "$code" in
  200) echo "  purrcafe: Home Assistant answers with purrCafe's token"; exit 0 ;;
  401|403) echo "  purrcafe: Home Assistant refuses purrCafe's token ($code). In Home Assistant, as the user"
           echo "  that owns it, make a new long-lived token, then put it in CAFE_HA_TOKEN on percolator"
           echo "  (stacks/apps/purrcafe/secrets.env.local) and ./compose.sh purrcafe up -d --force-recreate" ;;
  *) echo "  purrcafe: Home Assistant on cellar doesn't answer ($code)" ;;
esac
exit 1
