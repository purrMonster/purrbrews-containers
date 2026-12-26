#!/usr/bin/env bash
#
# update-prepare.sh: run by scripts/update-node.sh before Authelia is updated, so that nothing about
# korat or the bot groups (PRs 182, 183) waits on a hand in LLDAP's UI. Through LLDAP's own API on
# 127.0.0.1:17170, with the same calls as ../lldap/lldap-bootstrap.sh (never that script itself: it
# puts users in the admins group):
#   - the groups service_accounts, llm_api_group, perch_api_group, opencloud_bot_accounts and
#     purrbrews_wall_display exist
#   - korat exists, in service_accounts and lldap_password_manager, and Authelia's
#     AUTHELIA_LDAP_PASSWORD signs it in. If it doesn't, a new password is made here, set in LLDAP and
#     written to Authelia's secrets.env.local (a copy of that file is kept beside it). Never printed.
#   - luwak, abyssinian and scottishfold are out of the household group and stay in service_accounts;
#     scottishfold is in lldap_strict_readonly
# Nobody is ever added to an admin group.
#
#   update-prepare.sh <node dir> [--dry-run]
#     exit 0: nothing (left) to do; 10 (dry run): it would change something; anything else: failed
#
# shellcheck disable=SC2016  # GraphQL $variables are literal
set -euo pipefail
set +x
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../_lib/common.sh
source "$here/../../_lib/common.sh"
load_node "${1:?usage: update-prepare.sh <node dir> [--dry-run]}"
DRY=0; [[ "${2:-}" != --dry-run ]] || DRY=1
LLDAP_URL="http://127.0.0.1:17170"
GROUPS_WANTED=(service_accounts llm_api_group perch_api_group opencloud_bot_accounts purrbrews_wall_display)
BOTS=(luwak abyssinian scottishfold)
changes=0
command -v jq >/dev/null || die "jq isn't installed (sudo apt-get install jq)"

say()  { echo "  authelia (prepare): $*"; }
would() { changes=1; if [[ $DRY -eq 1 ]]; then say "would $*"; return 1; fi; say "$*"; return 0; }

login() {  # login <user>: the token, from the password on stdin
  jq -Rs --arg u "$1" '{username: $u, password: .}' \
    | curl -fsS -X POST "$LLDAP_URL/auth/simple/login" -H "Content-Type: application/json" --data-binary @- 2>/dev/null \
    | jq -r '.token // empty'
}
graphql() {  # graphql <query> [variables]
  local body response
  body="$(jq -n --arg q "$1" --argjson v "${2:-{\}}" '{query: $q, variables: $v}')"
  response="$(curl -fsS -X POST "$LLDAP_URL/api/graphql" -H @<(printf 'Authorization: Bearer %s\n' "$TOKEN") \
    -H "Content-Type: application/json" --data-binary @- <<< "$body")" || die "LLDAP's API didn't answer"
  ! jq -e '.errors' >/dev/null <<< "$response" || die "LLDAP's API refused: $(jq -c '.errors[0].message' <<< "$response")"
  printf '%s' "$response"
}

TOKEN="$(env_get "$(app_dir lldap)/secrets.env.local" LLDAP_ADMIN_PASSWORD | login admin)"
[[ -n "$TOKEN" ]] || die "couldn't sign in to LLDAP as admin on $LLDAP_URL"
HOUSEHOLD="$(env_value LLDAP_HOUSEHOLD_GROUP)"; HOUSEHOLD="${HOUSEHOLD:-purrbrews_household}"
DOMAIN="$(env_value DOMAIN)"

groups_json() { graphql 'query { groups { id displayName } }'; }
gid() { jq -r --arg n "$1" '.data.groups[] | select(.displayName == $n) | .id' <<< "$GROUPS_JSON"; }
GROUPS_JSON="$(groups_json)"
for g in "${GROUPS_WANTED[@]}"; do
  [[ -z "$(gid "$g")" ]] || continue
  if would "create the group $g"; then
    graphql 'mutation($n: String!) { createGroup(name: $n) { id } }' "$(jq -n --arg n "$g" '{n: $n}')" >/dev/null
  fi
done
[[ $DRY -eq 1 ]] || GROUPS_JSON="$(groups_json)"
for g in lldap_password_manager lldap_strict_readonly; do
  [[ -n "$(gid "$g")" ]] || die "LLDAP has no built-in group $g"
done

member_of() {  # member_of <user>: its group names, or "missing"
  local info
  if ! info="$(graphql 'query($u: String!) { user(userId: $u) { groups { displayName } } }' "$(jq -n --arg u "$1" '{u: $u}')" 2>/dev/null)"; then
    echo missing; return 0
  fi
  jq -r '.data.user.groups[].displayName' <<< "$info"
}
add() {  # add <user> <group>
  local id; id="$(gid "$2")"
  if [[ -z "$id" ]]; then would "add $1 to $2 (created above)" || true; return 0; fi
  if would "add $1 to $2"; then
    graphql 'mutation($u: String!, $g: Int!) { addUserToGroup(userId: $u, groupId: $g) { ok } }' \
      "$(jq -n --arg u "$1" --argjson g "$id" '{u: $u, g: $g}')" >/dev/null
  fi
}
remove() {  # remove <user> <group>
  if would "take $1 out of $2"; then
    graphql 'mutation($u: String!, $g: Int!) { removeUserFromGroup(userId: $u, groupId: $g) { ok } }' \
      "$(jq -n --arg u "$1" --argjson g "$(gid "$2")" '{u: $u, g: $g}')" >/dev/null
  fi
}

# korat
groups_now="$(member_of korat)"
if [[ "$groups_now" == missing ]]; then
  if would "create korat"; then
    graphql 'mutation($u: CreateUserInput!) { createUser(user: $u) { id } }' \
      "$(jq -n --arg mail "korat@${DOMAIN}" '{u: {id: "korat", email: $mail, displayName: "korat (Authelia bind)"}}')" >/dev/null
  fi
  groups_now=''
fi
for g in service_accounts lldap_password_manager; do grep -qxF "$g" <<< "$groups_now" || add korat "$g"; done

secrets="$here/secrets.env.local"
current="$(env_get "$secrets" AUTHELIA_LDAP_PASSWORD)"
if is_placeholder "$current" || [[ -z "$(printf '%s' "$current" | login korat)" ]]; then
  if would "give korat a new password and put it in Authelia's AUTHELIA_LDAP_PASSWORD (not shown)"; then
    new="$(openssl rand -hex 32)"
    # LLDAP sets passwords over OPAQUE, which its bundled tool speaks; token and password go on stdin.
    printf '%s\n%s\n' "$TOKEN" "$new" | sudo docker exec -i lldap sh -c '
      set -eu
      IFS= read -r token
      IFS= read -r LLDAP_USER_PASSWORD
      export LLDAP_USER_PASSWORD
      exec /app/lldap_set_password --base-url http://localhost:17170 --token "$token" --username korat
    ' >/dev/null 2>&1 || die "setting korat's password in LLDAP failed; Authelia's file wasn't touched"
    [[ ! -f "$secrets" ]] || cp -p "$secrets" "$secrets.before-korat"
    env_put "$secrets" AUTHELIA_LDAP_PASSWORD "$new"
    unset new
    [[ -n "$(env_get "$secrets" AUTHELIA_LDAP_PASSWORD | login korat)" ]] || die "korat still can't sign in with the new password"
    say "korat signs in with the password Authelia has now"
  fi
fi
unset current

# the bots
for b in "${BOTS[@]}"; do
  groups_now="$(member_of "$b")"
  if [[ "$groups_now" == missing ]]; then say "$b doesn't exist in LLDAP; nothing to move"; continue; fi
  ! grep -qxF "$HOUSEHOLD" <<< "$groups_now" || remove "$b" "$HOUSEHOLD"
  grep -qxF service_accounts <<< "$groups_now" || add "$b" service_accounts
done
groups_now="$(member_of scottishfold)"
[[ "$groups_now" == missing ]] || grep -qxF lldap_strict_readonly <<< "$groups_now" || add scottishfold lldap_strict_readonly

[[ $changes -eq 1 ]] || say "LLDAP already has korat and the bot groups as Authelia needs them"
if [[ $DRY -eq 1 && $changes -eq 1 ]]; then exit 10; fi
exit 0
