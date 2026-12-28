#!/usr/bin/env bash
#
# update-prepare.sh: run by scripts/update-node.sh before Open WebUI is updated. A new version changes
# its database one way and its upgrade gate stays closed until acknowledged (docs/image-upgrades.md).
# This does those steps instead of a hand: stop Open WebUI, copy webui.db beside itself as
# webui.db.pre-<version>, put OPENWEBUI_UPGRADE_READY=<version> in this node's .env.local, start it
# again on the old version. The update then finds the gate open. (update-node.sh has also dumped the
# database into the dump store and kept a copy by then.)
#
#   update-prepare.sh <node dir> [--dry-run]
#     exit 0: nothing (left) to do; 10 (dry run): it would do the steps; anything else: failed
#
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../_lib/common.sh
source "$here/../../_lib/common.sh"
load_node "${1:?usage: update-prepare.sh <node dir> [--dry-run]}"
DRY=0; [[ "${2:-}" != --dry-run ]] || DRY=1
KEY=OPENWEBUI_UPGRADE_READY
tag="$(sed -nE 's|^[[:space:]]*image:[[:space:]]*ghcr\.io/open-webui/open-webui:([^@[:space:]]+).*|\1|p' "$here/docker-compose.yml" | head -n1)"
version="${tag#v}"; version="${version%%-*}"
[[ -n "$version" ]] || die "no Open WebUI image in docker-compose.yml"
data="$(env_value DATA_DIR)/openwebui"
db="$data/webui.db"
if ! sudo test -e "$db"; then echo "  openwebui (prepare): no database yet, nothing to acknowledge"; exit 0; fi
if [[ "$(sudo cat "$data/.upgrade-gate-$KEY" 2>/dev/null || true)" == "$version" || "$(env_value "$KEY")" == "$version" ]]; then
  echo "  openwebui (prepare): $version is acknowledged already"; exit 0
fi
if [[ $DRY -eq 1 ]]; then
  echo "  openwebui (prepare): would stop Open WebUI, copy webui.db to webui.db.pre-$version, set $KEY=$version, start it"
  exit 10
fi
compose="$NODE_DIR/compose.sh"
"$compose" openwebui stop
if ! sudo cp -a "$db" "$db.pre-$version"; then
  "$compose" openwebui start || true
  die "copying webui.db failed, so the upgrade wasn't acknowledged"
fi
env_put "$ENV_LOCAL" "$KEY" "$version"
"$compose" openwebui start
echo "  openwebui (prepare): webui.db copied to webui.db.pre-$version, $KEY=$version set"
