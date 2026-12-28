#!/usr/bin/env bash
#
# sign-in.sh: puts the "Sign in with Authelia" button on Forgejo's login page. Run it on grinder as barista, once, and
# again whenever FORGEJO_OIDC_CLIENT_SECRET is new. Forgejo keeps this in its database, so the compose file can't hold it.
# It adds or updates one sign-in source and touches no account, note or token.
#
set -Eeuo pipefail
sudo docker exec -u git forgejo sh -euc '
  issuer="${FORGEJO__server__ROOT_URL%/}"; issuer="https://authelia.${issuer#https://git.}"
  case "$FORGEJO_OIDC_CLIENT_SECRET" in ""|REPLACE_ME) echo "FORGEJO_OIDC_CLIENT_SECRET is not set on this node yet"; exit 1 ;; esac
  id="$(forgejo admin auth list | awk "\$2 == \"Authelia\" { print \$1 }")"
  if [ -n "$id" ]; then set -- update-oauth --id "$id"; else set -- add-oauth; fi
  forgejo admin auth "$@" --name Authelia --provider openidConnect --key forgejo --secret "$FORGEJO_OIDC_CLIENT_SECRET" \
    --auto-discover-url "$issuer/.well-known/openid-configuration" --scopes profile --scopes email
  forgejo admin auth list | awk "NR == 1 || \$2 == \"Authelia\""
'
