#!/usr/bin/env bash
#
# rollout-2026-12-25.sh: puts the releases of 24 and 25 December on the node it runs on.
# The same line works on every node; it finds out which one it is. Run it on the nodes in this order:
#   1. sieve       makes GATUS_BACKUP_TOKEN, which cellar asks for
#   2. cellar      sends its backup times to Gatus on sieve
#   3. grinder     opens its firewall for percolator and prints CAFE_LUWAK_SPEAK_KEY, which percolator asks for
#   4. percolator  updates purrCafe, which reads luwak on grinder
# If sieve and cellar have to wait, grinder can go alone; only purrCafe's backup times stay empty.
#
#   bash rollout.sh                 update this node to GitHub's main (shows what changes, asks first)
#   bash rollout.sh <full commit>   the same, to one reviewed commit
#   bash rollout.sh --check         what runs here beside what main pins; changes nothing
#   bash rollout.sh --with-perch    cellar only: also start persianPerch (its ROLLOUT.md, step A, comes first)
#   bash rollout.sh --back          this node as it was before the first run
#
# Run as barista, not with sudo. Safe to run again: what is up to date stays as it is, and tabbyTally is
# copied before its database changes. Only apps that run already are updated; nothing else is started.
# --back on grinder puts tabbyTally's copy back, so whatever was typed in since then is lost. It leaves grinder's
# firewall rule for percolator in place: sudo ufw status numbered, then sudo ufw delete <n>, removes it.
#
set -Eeuo pipefail

ROOT=/opt/purrbrews
STATE="$HOME/.rollout-2026-12-25"
COPIES=/root/rollout-2026-12-25
export PURRBREWS_KEEP_IMAGES=1   # the way back needs the old images, and tabbyTally's may ask for a login

log()  { printf '\n\033[1;36m==>\033[0m %s\n' "$*"; }
note() { printf '  %s\n' "$*"; }
die()  { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }
trap 'printf "\nSTOPPED at line %s. Nothing after it ran. Fix the cause and run this again, or use --back.\n" "$LINENO" >&2' ERR

ask() {  # ask <question>: anything but yes stops
  local answer=''
  read -r -p "$1 Type yes: " answer || true
  [[ "$answer" == yes ]] || die "you didn't type yes, so nothing was changed."
}

pinned() {  # pinned <app> [commit]: the app's own image line
  local file
  file="$(git -C "$ROOT" ls-tree -r --name-only "${2:-HEAD}" stacks | grep -E "^stacks/[^/]+/$1/docker-compose.yml$")"
  git -C "$ROOT" show "${2:-HEAD}:$file" | grep -oE 'ghcr\.io/purrmonster/[^ ]+' | head -n1 || true
}
running() { sudo docker inspect -f '{{.Config.Image}}' "$1" 2>/dev/null || true; }
box_of()  { if [[ "$1" == traefik-edge ]]; then echo traefik; else echo "$1"; fi; }   # its container
short()   { local s="${1%@*}"; printf '%s' "${s##*/}"; }

update() {  # update <app> [container]: only if it runs here and its image or settings changed
  local app="$1" box="${2:-$1}"
  if [[ -z "$(running "$box")" ]]; then note "$app isn't set up here, so it is left alone"; return 0; fi
  log "$app: $(short "$(running "$box")") to $(short "$(pinned "$app")")"
  ./compose.sh "$app" up -d --wait --wait-timeout 180
}

settings() {
  log "Settings (press Enter for anything you don't have yet)"
  # It ends with 1 while any app here still misses a value, also one this rollout doesn't touch.
  # compose.sh refuses an app whose own values are missing, so going on is safe.
  ./setup-secrets.sh || note "Some values are still missing (listed above). Apps that need them won't start."
}

# ── the nodes ───────────────────────────────────────────────────────────────
do_sieve() {
  settings
  log "Traefik and Gatus: the way in for cellar's backup times"
  ./compose.sh traefik-edge up -d --wait --wait-timeout 180
  ./compose.sh gatus up -d --force-recreate --wait --wait-timeout 180
  sleep 5
  [[ "$(sudo docker inspect -f '{{.State.Running}} {{.RestartCount}}' gatus)" == "true 0" ]] \
    || die "Gatus doesn't stay up: ./compose.sh gatus logs --tail 30"
  note "Gatus is up."
  log "By hand: cellar asks for GATUS_BACKUP_TOKEN. Show it here, and paste it only there:"
  note "grep ^GATUS_BACKUP_TOKEN= $ROOT/stacks/monitoring/gatus/secrets.env.local | cut -d= -f2"
}

do_cellar() {
  settings
  log "The backup check, which now also sends its times to Gatus"
  local out
  out="$(sudo "$ROOT/stacks/backup/restic/check-freshness.sh" 2>&1)" || note "It found something stale, or couldn't look:"
  printf '%s\n' "$out"
  if grep -q "couldn't send" <<< "$out"; then
    note "The times didn't reach Gatus. Is sieve done, and is the token the same on both?"
  elif ! grep -qE "^GATUS_BACKUP_TOKEN='?[^']" "$ROOT/stacks/backup/restic/secrets.env.local"; then
    note "GATUS_BACKUP_TOKEN is blank, so no times were sent. purrCafe's backup card stays empty."
  fi
  if [[ "$PERCH" == false ]]; then
    note "persianPerch isn't started without --with-perch."
    return 0
  fi
  [[ "$(short "$(pinned persian-perch)")" != persian-perch:0.1.0 ]] \
    || die "persianPerch is still pinned to 0.1.0, which can't read this fleet. Release 0.2.0 and pin it first."
  # perch has no login of its own; the fleet's runbook has an open bug where cellar skipped Authelia (2026-11-24).
  local domain app code
  # shellcheck source=/dev/null
  domain="$(source "$ROOT/stacks/_lib/common.sh"; load_node "$PWD"; env_value DOMAIN)"
  for app in scrutiny komodo; do
    code="$(curl -s -m 10 -o /dev/null -w '%{http_code}' "https://$app.$domain/" || true)"
    [[ "$code" == 302 || "$code" == 401 ]] \
      || die "https://$app.<domain> answered $code instead of asking for a login. perch would be open to the LAN."
  done
  log "persianPerch"
  ./compose.sh persian-perch up -d --wait --wait-timeout 180
}

copy_tabbytally() {
  [[ -n "$(running tabbytally)" ]] || return 0
  if [[ "$(running tabbytally)" == "$(pinned tabbytally)" ]]; then note "tabbyTally is up to date already"; return 0; fi
  # Still on the old image, so its database hasn't changed yet. On a rerun after a failed update, a fresh copy
  # replaces the earlier one in --back: the earlier copy would lose whatever was typed in since. It stays on disk.
  if [[ -f "$STATE/tabbytally-copy" ]]; then note "a copy from an earlier run exists; making a newer one"; fi
  local file
  file="$COPIES/tabbytally-$(date +%Y%m%d-%H%M%S).pgdump"
  log "tabbyTally: a copy first, because the update changes its database for good"
  ./compose.sh tabbytally stop web worker reader
  if ! { sudo install -d -m 700 "$COPIES" \
      && sudo docker exec tabbytally-postgres pg_dump -U postgres -Fc tabbytally | sudo tee "$file" > /dev/null \
      && sudo cat "$file" | sudo docker exec -i tabbytally-postgres pg_restore --list | grep -c 'TABLE DATA' > /dev/null; }; then
    ./compose.sh tabbytally start web worker reader || true
    die "the copy failed, so tabbyTally wasn't updated."
  fi
  printf '%s\n' "$file" > "$STATE/tabbytally-copy"
  note "copied to $file"
}

do_grinder() {
  settings
  log "Firewall: percolator may ask luwak for its counts"
  sudo ./firewall.sh
  local app
  for app in tabbytally luwak meowmery; do   # before anything stops
    [[ -z "$(running "$app")" ]] || ./compose.sh "$app" pull -q \
      || die "couldn't download $app. For 'unauthorized': sudo docker login ghcr.io -u purrMonster (a read:packages token)"
  done
  copy_tabbytally
  update tabbytally
  update luwak
  update meowmery
  if [[ -n "$(running luwak)" ]]; then
    log "luwak says"
    curl -fsS -m 10 localhost:8791/healthz; echo
    log "By hand: percolator asks for CAFE_LUWAK_SPEAK_KEY. Show it here, and paste it only there:"
    note "grep ^LUWAK_SPEAK_KEY= $ROOT/stacks/ai/luwak/secrets.env.local | cut -d= -f2"
  fi
}

do_percolator() {
  if [[ "$(short "$(pinned purrcafe)")" == purrcafe:1.1.0 ]]; then
    die "purrCafe is still pinned to 1.1.0, so there is nothing new for percolator. Release 1.2.0 and pin it first."
  fi
  settings
  update purrcafe
  log "Can percolator reach luwak on grinder?"
  local grinder
  grinder="$(grep -oE '^GRINDER_LAN_IP=[0-9.]+' "$ROOT/stacks/fleet.env" | cut -d= -f2)"
  curl -fsS -m 10 "http://$grinder:8791/healthz" || note "No. Run this on grinder first; it opens the firewall."
  echo
}

apps_of() {
  case "$1" in
    sieve) echo gatus traefik-edge ;; cellar) echo persian-perch ;;
    grinder) echo tabbytally luwak meowmery ;; percolator) echo purrcafe ;;
  esac
}

check() {
  local app now want
  note "checkout: $(git -C "$ROOT" rev-parse --short HEAD), main: $(git -C "$ROOT" rev-parse --short origin/main)"
  for app in $(apps_of "$NODE"); do
    now="$(running "$(box_of "$app")")"; want="$(pinned "$app" origin/main)"
    if [[ -z "$want" ]]; then note "$app: $([[ -n "$now" ]] && echo set up || echo not set up)"
    elif [[ -z "$now" ]]; then note "$app: not set up (main pins $(short "$want"))"
    elif [[ "$now" == "$want" ]]; then note "$app: $(short "$now"), up to date"
    else note "$app: $(short "$now"), main pins $(short "$want")"; fi
  done
}

back() {
  [[ -f "$STATE/commit" ]] || die "no earlier run is recorded here, so there is nothing to go back to."
  local old copy='' app
  old="$(cat "$STATE/commit")"
  [[ ! -f "$STATE/tabbytally-copy" ]] || copy="$(cat "$STATE/tabbytally-copy")"
  note "back to commit $old"
  [[ -z "$copy" ]] || note "tabbyTally's database is REPLACED by $copy; what was typed in since then is lost"
  ask "Go back?"
  [[ ! -f "$STATE/perch" ]] || ./compose.sh persian-perch down
  if [[ -n "$copy" ]]; then
    sudo test -s "$copy" || die "$copy is missing."
    ./compose.sh tabbytally stop web worker reader
  fi
  git -C "$ROOT" checkout -q --detach "$old"
  settings
  if [[ -n "$copy" ]]; then
    sudo docker exec tabbytally-postgres dropdb -U postgres --force tabbytally
    sudo docker exec tabbytally-postgres createdb -U postgres tabbytally
    sudo cat "$copy" | sudo docker exec -i tabbytally-postgres pg_restore -U postgres -d tabbytally --exit-on-error
  fi
  for app in $(apps_of "$NODE"); do
    [[ -z "$(running "$(box_of "$app")")" ]] || ./compose.sh "$app" up -d --force-recreate --wait --wait-timeout 180
  done
  mv "$STATE" "$STATE.undone-$(date +%s)"
  log "$NODE is back on $old.${copy:+ The copy stays in $COPIES.}"
}

main() {
  local want=origin/main mode=update
  PERCH=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --check) mode=check ;;
      --back) mode=back ;;
      --with-perch) PERCH=true ;;
      -h|--help) sed -n '3,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
      *) [[ "$1" =~ ^[0-9a-f]{40}$ ]] || die "unknown option or not a full commit: $1"; want="$1" ;;
    esac
    shift
  done
  [[ $EUID -ne 0 ]] || die "run this as barista, not with sudo."
  [[ -d "$ROOT/.git" ]] || die "$ROOT isn't a checkout. Run this on a node."

  local d host
  NODE=''
  host="${ROLLOUT_HOST:-$(hostname -s)}"
  for d in "$ROOT"/nodes/*/; do
    d="$(basename "$d")"
    [[ "${d,,}" != "${host,,}" ]] || NODE="$d"
  done
  case "$NODE" in
    sieve|cellar|grinder|percolator) ;;
    mochaPot) die "mochaPot isn't part of this rollout; none of these releases runs there." ;;
    *) die "'$host' isn't a node of this fleet." ;;
  esac
  [[ "$PERCH" == false || "$NODE" == cellar ]] || die "--with-perch is for cellar."
  cd "$ROOT/nodes/$NODE"
  log "$NODE"

  if [[ "$mode" != back ]]; then git -C "$ROOT" fetch -q origin; fi
  if [[ "$mode" == check ]]; then check; exit 0; fi

  [[ -z "$(git -C "$ROOT" status --porcelain)" ]] || die "$ROOT has local changes: git -C $ROOT status"
  local hour
  hour="$(TZ=Asia/Kolkata date +%-H)"
  if (( hour >= 1 && hour < 5 )); then die "the nightly backups run between 01:30 and 05:00. Try later."; fi
  if [[ "$mode" == back ]]; then back; exit 0; fi

  want="$(git -C "$ROOT" rev-parse --verify "$want^{commit}")"
  git -C "$ROOT" merge-base --is-ancestor "$want" origin/main || die "$want isn't on main, so it wasn't merged."
  git -C "$ROOT" merge-base --is-ancestor HEAD "$want" || die "this node is on a commit that $want doesn't contain."
  git -C "$ROOT" cat-file -e "$want:scripts/rollout-2026-12-25.sh" 2>/dev/null \
    || die "$want is older than this rollout. Merge its pull request first."
  check
  note "going to $(git -C "$ROOT" log -1 --format='%h %s' "$want")"
  ask "Update $NODE?"

  install -d -m 700 "$STATE"
  [[ -f "$STATE/commit" ]] || git -C "$ROOT" rev-parse HEAD > "$STATE/commit"
  if [[ "$PERCH" == true && -z "$(running persian-perch)" ]]; then touch "$STATE/perch"; fi
  git -C "$ROOT" checkout -q --detach "$want"
  "do_$NODE"
  log "$NODE is done"
  check
}

main "$@"
