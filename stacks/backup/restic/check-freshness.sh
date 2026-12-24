#!/usr/bin/env bash
#
# check-freshness.sh: the morning check (purrbrews-backup-check.timer,
# 06:00). A failed job alerts on its own; this catches the jobs that never
# ran at all: a dead timer, a node that was off, a key that stopped being
# accepted. Each of these must be younger than MAX_AGE_HOURS:
#
#   - every node's latest `files` snapshot    (a node with a <app>/backup file)
#   - the dump store's latest `dumps` snapshot
#   - the newest dump each node pushed here   (a node with pg/mongo/sqlite lines)
#   - the last good Drive sync
#
# The list of nodes comes from the repo (whoever has backup files), so a new
# node is checked the day its first backup file lands, and nobody has to
# remember to add it here.
#
# The result also goes to Gatus on sieve, one reading per node and one for the
# Drive copy, for purrCafe's backup card (GATUS_BACKUP_TOKEN in secrets.hub.conf;
# blank = not sent). Best effort: it never changes this script's exit code.
#
#   sudo ../../stacks/backup/restic/check-freshness.sh           alerts on anything stale
#   sudo ../../stacks/backup/restic/check-freshness.sh --quiet   only the exit code and the alert
#
set -Eeuo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../_lib/common.sh
source "$DIR/../../_lib/common.sh"
# shellcheck source=../../_lib/restic-env.sh
source "$LIB/restic-env.sh"
load_node "$(this_node_dir)"
[[ $EUID -eq 0 ]] || die "run with sudo: the repository is reached with root's backup key."
MAX_AGE_HOURS="${MAX_AGE_HOURS:-26}"
QUIET=0
[[ "${1:-}" == --quiet ]] && QUIET=1
DUMP_DIR="$(env_value DUMP_DIR)"; DUMP_DIR="${DUMP_DIR:-/srv/dumps}"
STATE=/var/lib/purrbrews

say() { [[ $QUIET -eq 1 ]] || echo "$@"; }

# Which nodes back up files, and which also dump databases.
file_nodes=(); dump_nodes=()
for conf in "$NODES"/*/node.conf; do
  node="$(basename "$(dirname "$conf")")"
  # That node's apps, read in a subshell so its node.conf can't change ours.
  specs=()
  # shellcheck source=/dev/null
  mapfile -t their_apps < <(APPS=(); source "$conf"; printf '%s\n' "${APPS[@]}")
  for app in "${their_apps[@]}"; do
    spec="$(app_dir "$app")/backup"
    [[ -f "$spec" ]] && specs+=("$spec")
  done
  [[ ${#specs[@]} -gt 0 ]] || continue
  file_nodes+=("$node")
  if grep -qsE '^[[:space:]]*(pg|mongo|sqlite)[[:space:]]' "${specs[@]}"; then
    dump_nodes+=("$node")
  fi
done

stale=()
now="$(date +%s)"
limit=$(( MAX_AGE_HOURS * 3600 ))
age_h() { echo $(( ($1) / 3600 )); }

# What each reading says. A node is only as fresh as the oldest thing it needs
# for a restore, so `oldest` keeps the earliest of its snapshot and its dumps.
# Something that couldn't be checked isn't sent at all: Gatus then keeps the
# last real reading, and purrCafe shows that it is old.
declare -A oldest=() absent=() unchecked=()
seen() {  # seen <name> <epoch>
  [[ -n "${oldest[$1]:-}" ]] && (( oldest[$1] <= $2 )) || oldest[$1]="$2"
}

# ── snapshots ────────────────────────────────────────────────────────────────
restic_env
if ! reach_repo 60; then
  stale+=("the repository ($REPO_HOST) unreachable: couldn't check any snapshot")
  for node in "${file_nodes[@]}" "$NODE_NAME"; do unchecked[$node]=1; done
else
  json="$("${RESTIC[@]}" --retry-lock 30m snapshots --json --latest 1 --group-by host,tags)" \
    || { stale+=("restic snapshots failed"); json='[]'
         for node in "${file_nodes[@]}" "$NODE_NAME"; do unchecked[$node]=1; done; }
  # host<TAB>tag<TAB>epoch for the newest snapshot per host and tag.
  latest="$(python3 -c '
import datetime, json, re, sys
for group in json.load(sys.stdin) or []:
    for snap in group.get("snapshots") or []:
        # restic writes nanoseconds, which fromisoformat may not take: drop the fraction.
        stamp = re.sub(r"\.\d+", "", snap["time"]).replace("Z", "+00:00")
        when = int(datetime.datetime.fromisoformat(stamp).timestamp())
        for tag in snap.get("tags") or []:
            print(snap["hostname"], tag, when, sep="\t")
' <<< "$json" 2>/dev/null)" || latest=''
  check_snapshot() {  # check_snapshot <host> <tag>
    local when
    when="$(awk -F'\t' -v h="$1" -v t="$2" '$1 == h && $2 == t { print $3 }' <<< "$latest" | sort -n | tail -n1)"
    if [[ -z "$when" ]]; then
      stale+=("$1: no '$2' snapshot at all")
      absent[$1]="no '$2' snapshot"
      return 0
    fi
    seen "$1" "$when"
    if (( now - when > limit )); then
      stale+=("$1: last '$2' snapshot $(age_h $((now - when)))h ago")
    else
      say "ok  $1 $2 ($(age_h $((now - when)))h)"
    fi
  }
  for node in "${file_nodes[@]}"; do check_snapshot "$node" files; done
  check_snapshot "$NODE_NAME" dumps
fi

# ── dumps in the store ───────────────────────────────────────────────────────
for node in "${dump_nodes[@]}"; do
  newest="$(find "$DUMP_DIR/$node" -type f ! -name '*.partial' -printf '%T@\n' 2>/dev/null | sort -n | tail -n1)" || newest=''
  if [[ -z "$newest" ]]; then
    stale+=("$node: no dumps in $DUMP_DIR/$node")
    absent[$node]="no database dumps"
    continue
  fi
  seen "$node" "${newest%.*}"
  if (( now - ${newest%.*} > limit )); then
    stale+=("$node: newest dump $(age_h $((now - ${newest%.*})))h old")
  else
    say "ok  $node dumps ($(age_h $((now - ${newest%.*})))h)"
  fi
done

# ── Drive ────────────────────────────────────────────────────────────────────
if [[ -f "$STATE/drive-sync.ok" ]]; then
  synced="$(stat -c %Y "$STATE/drive-sync.ok")"
  seen drive "$synced"
  if (( now - synced > limit )); then
    stale+=("Drive: last good sync $(age_h $((now - synced)))h ago")
  else
    say "ok  Drive ($(age_h $((now - synced)))h)"
  fi
else
  stale+=("Drive: never synced")
  absent[drive]="never synced"
fi

# ── the readings, to Gatus ───────────────────────────────────────────────────
# Gatus stamps a pushed result with its own clock and has no field for "when
# the backup was made", so the backup's age travels as the result's duration:
# time of the backup = timestamp - duration. No duration = there is no backup.
report() {  # report <name>: one reading to sieve's gatus-api route
  local name="$1" age domain token
  local -a query
  token="$(env_value GATUS_BACKUP_TOKEN restic)"; domain="$(env_value DOMAIN)"
  is_placeholder "$token" && return 0
  is_placeholder "$domain" && return 0
  [[ -z "${unchecked[$name]:-}" ]] || return 0
  if [[ -n "${absent[$name]:-}" ]]; then
    query=(--data-urlencode success=false --data-urlencode "error=${absent[$name]}")
  else
    # Counted now, not from when the script started: restic may have waited on a lock.
    age=$(( $(date +%s) - oldest[$name] )); (( age > 0 )) || age=1
    query=(--data-urlencode "duration=${age}s")
    if (( now - oldest[$name] > limit )); then
      query+=(--data-urlencode success=false --data-urlencode "error=last backup $(age_h "$age")h ago")
    else
      query+=(--data-urlencode success=true)
    fi
  fi
  # The parameters go in the URL (-G), as Gatus reads them. The token goes in on
  # stdin, so it never shows in the process list.
  curl -fsS -m 10 -o /dev/null -G -X POST "${query[@]}" -H @- \
    "https://gatus-api.$domain/api/v1/endpoints/backup_${name,,}/external" \
    <<< "Authorization: Bearer backup-$token" \
    || warn "couldn't send $name's reading to Gatus; purrCafe keeps showing the last one"
}
for node in "${file_nodes[@]}"; do report "$node"; done
report drive

if [[ ${#stale[@]} -gt 0 ]]; then
  printf 'STALE %s\n' "${stale[@]}"
  notify "backup: ${#stale[@]} thing(s) stale" "$(printf '%s\n' "${stale[@]}")"
  exit 1
fi
say "Everything backed up within ${MAX_AGE_HOURS}h."
