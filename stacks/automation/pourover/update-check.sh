#!/usr/bin/env bash
#
# update-check.sh: asked by scripts/update-node.sh before pourOver is updated. Changes nothing.
# From 0.1.2, pourOver won't start unless POUROVER_INBOUND_TOKEN is at least 24 random characters,
# so it is held here rather than stopped and left down. The token is never printed.
#
#   update-check.sh <node dir>      exit 0: go ahead; anything else: hold pourOver
#
set -uo pipefail
# shellcheck source=../../_lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../_lib/common.sh"
load_node "${1:?usage: update-check.sh <node dir>}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
token="$(env_get "$here/secrets.env.local" POUROVER_INBOUND_TOKEN)"
if is_placeholder "$token" || [[ ${#token} -lt 24 ]]; then
  unset token
  echo "  pourover: POUROVER_INBOUND_TOKEN is missing, a placeholder or shorter than 24 characters."
  echo "  To make a new one: delete its line in /opt/purrbrews/stacks/automation/pourover/secrets.env.local,"
  echo "  run ./setup-secrets.sh on grinder, and give whatever calls pourOver the new value."
  exit 3
fi
unset token
echo "  pourover: inbound token is long enough"
