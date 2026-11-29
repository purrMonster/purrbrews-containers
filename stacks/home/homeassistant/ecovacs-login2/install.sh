#!/usr/bin/env bash
#
# install.sh: run Home Assistant 2026.11.2's Ecovacs integration with the
# login fix from DeebotUniverse/client.py PR #1920 ("Use the app's login2 flow
# to fix login error 1013") instead of the built-in one, or go back to the
# built-in one.
#
# Ecovacs setup fails: the password login returns 1013 (device verification),
# and the follow-up user/sendEmailVerifyCode returns 0003 "Parameter error"
# (home-assistant/core#194725). The PR logs in the way the current app does
# (user/login2), which asks for an emailed code through a request that works.
# README.md (next to this file) has the why, what's changed, and when to remove it.
#
# Run as barista on the node that runs homeassistant (node.conf APPS):
#
#   bash stacks/home/homeassistant/ecovacs-login2/install.sh             # install or update, restart HA
#   bash stacks/home/homeassistant/ecovacs-login2/install.sh --remove    # back to the built-in ecovacs, recreate HA
#
# --no-restart skips the restart (it takes effect on the next one).
# --force installs even when the running release isn't 2026.11.2, or its
#         deebot-client already has the login2 flow.
#
# What it changes on the node: $DATA_DIR/homeassistant/custom_components/ecovacs
# (copied from ./ecovacs, root-owned like the rest of /config), then a restart
# of the homeassistant container, during which Home Assistant installs
# deebot-client 18.8.0 into the container (the image has 18.7.0). Way back:
# --remove, which also recreates the container so the image's own 18.7.0 is
# back.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../_lib/common.sh
source "$HERE/../../../_lib/common.sh"

ACTION=install RESTART=true FORCE=false
for arg in "$@"; do
  case "$arg" in
    --remove)     ACTION=remove ;;
    --no-restart) RESTART=false ;;
    --force)      FORCE=true ;;
    -h|--help)    sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)            die "unknown option '$arg' (try --help)." ;;
  esac
done

not_root
load_node "$(this_node_dir)"
runs_here homeassistant || die "$NODE_NAME doesn't run homeassistant (node.conf APPS); run this where it does."
use_docker

DATA_DIR="$(env_value DATA_DIR)"; DATA_DIR="${DATA_DIR:-/srv/data}"
CC="$DATA_DIR/homeassistant/custom_components"
TARGET="$CC/ecovacs"
SRC="$HERE/ecovacs"
CONTAINER=homeassistant
# The release ./ecovacs was taken from. Its code is that release's, so on any
# other release it would replace a newer built-in integration with an older one.
MADE_FOR=2026.11.2

running() { [[ "$("${DOCKER[@]}" inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null)" == true ]]; }

in_container() { "${DOCKER[@]}" exec "$CONTAINER" "$@"; }

wait_healthy() {
  # The compose healthcheck has a 5-minute start period; a big setup is slow.
  log "Waiting for it to come back (up to 6 minutes)"
  local status=''
  for _ in {1..72}; do
    status="$("${DOCKER[@]}" inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$CONTAINER" 2>/dev/null || true)"
    [[ "$status" == healthy ]] && break
    sleep 5
  done
  if [[ "$status" == healthy ]]; then
    note "Home Assistant is healthy."
  else
    warn "Home Assistant isn't healthy yet (status: ${status:-unknown}). Check: sudo docker logs --tail 80 $CONTAINER"
  fi
}

show_log() {
  local since="$1"
  log "Ecovacs lines in the log since the restart"
  "${DOCKER[@]}" logs --since "$since" "$CONTAINER" 2>&1 \
    | grep -iE 'custom integration ecovacs|requirements for ecovacs|deebot.client|components\.ecovacs|\[ecovacs\]' \
    | tail -n 20 || note "(none yet)"
}

deebot_version() {
  in_container python3 -c 'import importlib.metadata as m; print(m.version("deebot-client"))' 2>/dev/null || true
}

if [[ "$ACTION" == remove ]]; then
  if [[ -d "$TARGET" ]]; then
    log "Removing $TARGET (the built-in Ecovacs integration takes over again)"
    "${SUDO[@]}" rm -rf "$TARGET"
  else
    note "$TARGET isn't there; nothing to remove."
    RESTART=false
  fi
  if $RESTART; then
    since="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    # Recreate rather than restart: Home Assistant installed deebot-client
    # 18.8.0 into the container, and only a fresh container has the image's own.
    log "Recreating the Home Assistant container"
    bash "$NODE_DIR/compose.sh" homeassistant up -d --force-recreate homeassistant
    wait_healthy
    show_log "$since"
    note "deebot-client in the container: $(deebot_version)"
  else
    note "Not restarting: takes effect when the container is next recreated (./compose.sh homeassistant up -d --force-recreate homeassistant)."
  fi
  exit 0
fi

[[ -f "$SRC/manifest.json" && -f "$SRC/_deebot_auth.py" ]] || die "$SRC is incomplete; is this checkout complete?"

if running; then
  ha="$(in_container python3 -c 'from homeassistant.const import __version__; print(__version__)' 2>/dev/null || true)"
  if [[ "$ha" != "$MADE_FOR" ]]; then
    if $FORCE; then
      warn "Home Assistant is ${ha:-unknown}, not $MADE_FOR; installing anyway (--force)."
    else
      die "Home Assistant is ${ha:-unknown}, but ./ecovacs is $MADE_FOR's integration. Check whether ${ha:-this release} fixes core#194725 first (README.md, \"Remove it\"); --force to install anyway."
    fi
  fi
  # Once the image's deebot-client logs in with login2 itself, this is only in the way.
  if in_container python3 -c 'import inspect, sys, deebot_client.authentication as a; sys.exit("user/login2" not in inspect.getsource(a))' 2>/dev/null; then
    if $FORCE; then
      warn "this release's deebot-client already has the login2 flow; installing anyway (--force)."
    else
      die "this release's deebot-client already has the login2 flow. Use --remove instead (or --force)."
    fi
  fi
else
  note "The $CONTAINER container isn't running; skipping the release checks."
fi

version="$(grep -oE '"version": *"[^"]+"' "$SRC/manifest.json" | cut -d'"' -f4)"
log "Installing Ecovacs ${version} to $TARGET"
"${SUDO[@]}" mkdir -p "$CC"
if [[ -d "$TARGET" ]]; then
  note "Replacing the existing custom ecovacs."
  "${SUDO[@]}" rm -rf "$TARGET"
fi
"${SUDO[@]}" cp -R "$SRC" "$TARGET"
"${SUDO[@]}" find "$TARGET" -name __pycache__ -type d -prune -exec rm -rf {} +
"${SUDO[@]}" chown -R 0:0 "$TARGET"
"${SUDO[@]}" chmod -R u=rwX,go=rX "$TARGET"

if ! $RESTART; then
  note "Not restarting (--no-restart): takes effect on the next restart."
  exit 0
fi
since="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
log "Restarting Home Assistant"
bash "$NODE_DIR/compose.sh" homeassistant restart
wait_healthy
show_log "$since"
# Home Assistant installs a custom integration's requirements on startup.
note "deebot-client in the container: $(deebot_version) (18.8.0 expected)"

cat <<'EOF'

Next, in Home Assistant: Settings → Devices & services → Add integration →
Ecovacs. Cloud, your Ecovacs email and password, country India. When it asks
for a verification code, Ecovacs has emailed one: enter it within a few
minutes. The N50 Pro Omni should then appear as a device.
EOF
