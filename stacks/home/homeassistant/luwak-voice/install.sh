#!/usr/bin/env bash
#
# install.sh: teach Home Assistant luwak's sentences ("brief me", "clean the kitchen"), or take them out again.
# README.md (next to this file) has what they do and how to check them.
#
# Run as barista on the node that runs homeassistant (node.conf APPS):
#
#   bash stacks/home/homeassistant/luwak-voice/install.sh             # install or update, restart HA
#   bash stacks/home/homeassistant/luwak-voice/install.sh --remove    # take the files out, restart HA
#
# --no-restart skips the restart (it takes effect on the next one).
#
# What it changes on the node, all in $DATA_DIR/homeassistant:
#   - packages/luwak.yaml and custom_sentences/en/luwak.yaml, copied from here;
#   - configuration.yaml, only if it loads no packages yet: two lines at the end;
#   - secrets.yaml, only if the key isn't there yet: one line. It asks for the key.
# Home Assistant checks the result before the restart. If it finds a mistake, everything is put back.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../_lib/common.sh
source "$HERE/../../../_lib/common.sh"

ACTION=install RESTART=true
for arg in "$@"; do
  case "$arg" in
    --remove)     ACTION=remove ;;
    --no-restart) RESTART=false ;;
    -h|--help)    sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)            die "unknown option '$arg' (try --help)." ;;
  esac
done

not_root
load_node "$(this_node_dir)"
runs_here homeassistant || die "$NODE_NAME doesn't run homeassistant (node.conf APPS); run this where it does."
use_docker

DATA_DIR="$(env_value DATA_DIR)"; DATA_DIR="${DATA_DIR:-/srv/data}"
CONFIG="$DATA_DIR/homeassistant"
CONTAINER=homeassistant
FILES=(packages/luwak.yaml custom_sentences/en/luwak.yaml)
SECRET=luwak_speak_authorization

root() { "${SUDO[@]}" "$@"; }
root test -f "$CONFIG/configuration.yaml" || die "$CONFIG/configuration.yaml isn't there; has Home Assistant started once?"
[[ "$("${DOCKER[@]}" inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null)" == true ]] \
  || die "the $CONTAINER container isn't running; start it first (it checks the configuration)."

# ── What to put back if Home Assistant doesn't like the result ──
SAVED="$(root mktemp -d "$CONFIG/.luwak-voice.XXXXXX")"
for f in "${FILES[@]}" configuration.yaml secrets.yaml; do
  if root test -f "$CONFIG/$f"; then root install -D -m 600 "$CONFIG/$f" "$SAVED/$f"; fi
done
put_back() {
  local f
  for f in "${FILES[@]}" configuration.yaml secrets.yaml; do
    if root test -f "$SAVED/$f"; then
      # Written into the existing file, so its owner and mode stay as they were.
      if root test -f "$CONFIG/$f"; then root cp "$SAVED/$f" "$CONFIG/$f"
      else root install -D -m 644 "$SAVED/$f" "$CONFIG/$f"; fi
    else
      root rm -f "$CONFIG/$f"
    fi
  done
}
DONE=false
finish() {
  $DONE || { put_back; warn "stopped; Home Assistant's files are as they were."; }
  root rm -rf "$SAVED"
}
trap finish EXIT

check() {  # "ok" or "bad", then what Home Assistant says
  local out rc=0
  out="$("${DOCKER[@]}" exec "$CONTAINER" python3 -m homeassistant --script check_config --config /config 2>&1)" || rc=$?
  if [[ $rc -ne 0 || "$out" == *"Failed config"* ]]; then printf 'bad\n%s' "$out"; else printf 'ok\n%s' "$out"; fi
}
log "Asking Home Assistant to check its configuration as it is now (about half a minute)"
before="$(check)"
[[ "$before" == ok* ]] || warn "it already has a problem, not caused by this script; carrying on, and only stopping for a new one."

if [[ "$ACTION" == remove ]]; then
  log "Removing luwak's sentences"
  for f in "${FILES[@]}"; do root rm -f "$CONFIG/$f"; done
  note "The packages line and the key stay; without the files nothing uses them."
else
  # ── The key ──
  if root grep -qE "^$SECRET:" "$CONFIG/secrets.yaml" 2>/dev/null; then
    note "secrets.yaml already has $SECRET."
  else
    log "luwak's speaking key"
    note "On grinder: grep LUWAK_SPEAK_KEY /opt/purrbrews/stacks/ai/luwak/secrets.env.local"
    read -rsp "  Paste the value (it isn't shown): " key; echo
    key="$(clean_pasted "$key")"; key="${key#LUWAK_SPEAK_KEY=}"
    [[ "$key" =~ ^[A-Za-z0-9_-]{24,}$ ]] || die "that isn't the key: it has at least 24 letters and digits, and nothing else."
    root test -f "$CONFIG/secrets.yaml" || root install -m 600 /dev/null "$CONFIG/secrets.yaml"
    # Through stdin, so the key never shows up in the process list. The blank line covers a file without a final newline.
    printf '\n%s: "Bearer %s"\n' "$SECRET" "$key" | root tee -a "$CONFIG/secrets.yaml" >/dev/null
    unset key
  fi

  # ── Packages ──
  if root grep -qE '^[[:space:]]+packages:' "$CONFIG/configuration.yaml"; then
    root grep -qE '^[[:space:]]+packages:[[:space:]]*!include_dir_(named|merge_named)[[:space:]]+packages/?[[:space:]]*(#.*)?$' "$CONFIG/configuration.yaml" \
      || die "configuration.yaml loads its packages from somewhere else than packages/. Add to that list by hand: luwak: !include packages/luwak.yaml"
  elif root grep -qE '^homeassistant:' "$CONFIG/configuration.yaml"; then
    die "configuration.yaml has a homeassistant: block without packages. Add this line inside it, indented by two spaces, and run this again:
  packages: !include_dir_named packages"
  else
    printf '\n# luwak-voice/install.sh: loads packages/luwak.yaml\nhomeassistant:\n  packages: !include_dir_named packages\n' \
      | root tee -a "$CONFIG/configuration.yaml" >/dev/null
    note "configuration.yaml now loads packages/."
  fi

  log "Installing the files"
  for f in "${FILES[@]}"; do root install -D -m 644 "$HERE/$f" "$CONFIG/$f"; note "$CONFIG/$f"; done
fi

log "Asking Home Assistant to check the result (about half a minute)"
after="$(check)"
if [[ "$after" == bad* && "$after" != "$before" ]]; then
  printf '%s\n' "$after" | tail -n 25 >&2
  die "Home Assistant found a mistake, shown above."
fi
note "Nothing new is wrong with it."
DONE=true

if ! $RESTART; then
  note "Not restarting (--no-restart): takes effect on the next restart."
  exit 0
fi
log "Restarting Home Assistant"
bash "$NODE_DIR/compose.sh" homeassistant restart
log "Waiting for it to come back (up to 6 minutes)"
status=''
for _ in {1..72}; do
  status="$("${DOCKER[@]}" inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$CONTAINER" 2>/dev/null || true)"
  [[ "$status" == healthy ]] && break
  sleep 5
done
[[ "$status" == healthy ]] || die "Home Assistant isn't healthy yet (${status:-unknown}). Check: sudo docker logs --tail 80 $CONTAINER"
note "Home Assistant is healthy."
if [[ "$ACTION" == install ]]; then
  note "Try it without a microphone: the chat bubble at the top of the dashboard (Assist), then type: brief me"
fi
