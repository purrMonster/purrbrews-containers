#!/usr/bin/env bash
#
# update-node.sh: brings the node it runs on to one reviewed commit of main, and touches only the apps
# that commit changes. scripts/update-fleet.sh starts it on every node from the Mac; it can also run on
# its own, as barista in any folder:
#
#   update-node.sh plan  <commit>            what would change here; changes nothing
#   update-node.sh apply <commit> [--prune-firewall] [app...]
#                                            do it (only those apps, if named)
#   update-node.sh setup <commit>            check out <commit> and run ./setup-secrets.sh, for settings
#                                            that have to be typed or pasted (needs a terminal)
#   update-node.sh back                      the apps this update changed, back on the commit before it
#   update-node.sh relay-list [<commit>] | relay-get <app> <KEY> | relay-set <app> <KEY>
#                                            values made on another node (see "values made on one node")
# apply also takes --prune-firewall (below) and --during-backups: a one-off override of the backup
# window that waits for a running nightly backup and pauses this node's backup timers meanwhile.
#
# An app is updated when it runs here already and the commit changes its files (anything but docs,
# backup and firewall lists) or pins an image it doesn't run. Nothing that isn't running is started.
# Apply, in this order, stopping at the first failure:
#   1. checks: not root, no edits to files in git (stray files are named and left), <commit> on main and newer, not in the backup window
#   2. checks out <commit>; runs <app>/update-prepare.sh where an app has one, which does by script
#      what a hand used to (Authelia: korat and the bot groups in LLDAP; Open WebUI: its gate); then
#      asks each app before anything else: <app>/update-check.sh if it has
#      one (Authelia: can korat sign in; pourOver: is its token long enough), and an app whose image
#      upgrade is gated (prepare.sh, docs/image-upgrades.md) whether the gate is open. A no holds that
#      app, with the steps it prints; the others go on.
#      Then pulls the images, and builds those built here (:local, grinder's embedding-worker); if one
#      fails, the checkout goes back and nothing restarted
#   3. a fresh database dump (./backup.sh dump) when an app with a database is about to change, read back,
#      and a copy kept in /root/purrbrews-update/<time>, since the nightly dump replaces the dump store
#   4. ./setup-secrets.sh (it renders the configs too), or only ./render-configs.sh while a setting waits
#      for input: setup can't ask without a terminal, and an optional question it can't ask counts as
#      answered blank for good. Apps waiting for input, or with new secrets, are held instead.
#   5. sudo ./firewall.sh when a firewall list changed. It only adds rules and never touches SSH.
#      Rules it made once and no app asks for now (Komodo's and Scrutiny's old "from LAN") are listed;
#      with --prune-firewall they are deleted, only after firewall.sh added the new ones in this run,
#      only rules tagged "purrbrews <this node>: ", never one for port 22 or SSH.
#   6. each app in node.conf order: ./compose.sh <app> up -d --wait, recreated when its files or its
#      rendered config changed (a mounted config isn't reread otherwise), then healthy or stop.
#      A held app keeps the rendered config it runs with, so a restart can't pick up the new one early.
#   7. <app>/update-verify.sh for every running app that has one (purrCafe: can it still read Home
#      Assistant). A failure is reported with what to do; nothing is undone for it.
# The first commit and what was done are kept in ~/.purrbrews-update, so a rerun after a failure picks
# up where it stopped, and back knows where to go. Old images stay (PURRBREWS_KEEP_IMAGES) for back.
#
# Exit: 0 done, 2 done with apps held for later, 1 stopped by a failure, 3 refused before any change.
# Lines starting with @@ are for update-fleet.sh.
#
set -Eeuo pipefail

ROOT=/opt/purrbrews
STATE_HOME="$HOME/.purrbrews-update"
COPIES=/root/purrbrews-update
WAIT=300   # seconds an app may take to become healthy
export PURRBREWS_KEEP_IMAGES=1

log()  { printf '\n\033[1;36m==>\033[0m %s\n' "$*"; }
note() { printf '  %s\n' "$*"; }
mark() { [[ "$*" != result\ * ]] || RESULT_MARKED=1; printf '@@%s\n' "$*"; }
refuse() { printf '\nREFUSED: %s\n' "$*" >&2; mark result refused; exit 3; }
UPDATED=0; STARTING=0   # this run only: apps it finished, and whether it has begun to restart one
stop() {   # stop <what failed> [how to look]
  printf '\nSTOPPED: %s\n' "$1" >&2
  [[ -z "${2:-}" ]] || printf '  look: %s\n' "$2" >&2
  if [[ $UPDATED -gt 0 ]]; then
    printf '  The apps before it are updated; nothing after it ran.\n' >&2
  elif [[ $STARTING -eq 1 ]]; then
    printf '  No other app was restarted on this node in this run.\n' >&2
  else
    printf '  Nothing was restarted on this node in this run.\n' >&2
  fi
  printf '  Fix it and run the update again (it carries on), or go back: update-fleet.sh --back --node %s\n' "$NODE" >&2
  mark result failed
  exit 1
}

# Every way out says why and puts paused backup timers back: a failed command names its line, and
# the end of the run (or a hangup, Ctrl-C or kill) starts the timers again before it exits.
RESULT_MARKED=0; STOPPED_TIMERS=''
on_err() {  # on_err <line> <command>
  [[ $BASH_SUBSHELL -eq 0 ]] || return 0
  printf '\nSTOPPED: line %s of update-node.sh failed: %s\n' "$1" "$2" >&2
}
on_exit() {
  local code=$?
  restart_backups
  if [[ $code -ne 0 && $RESULT_MARKED -eq 0 ]]; then
    printf 'STOPPED: update-node.sh ended (exit %s) before saying why; see the line above.\n' "$code" >&2
    mark result failed
  fi
}
trap 'on_err "$LINENO" "$BASH_COMMAND"' ERR
trap on_exit EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

git_r() { git -C "$ROOT" "$@"; }

# ── what the commits say ────────────────────────────────────────────────────
apps_at() {   # apps_at <commit>: node.conf's APPS at that commit, one per line
  (
    APPS=()
    # shellcheck source=/dev/null
    source <(git_r show "$1:nodes/$NODE/node.conf")
    printf '%s\n' "${APPS[@]}"
  )
}

app_path() {  # app_path <commit> <app>: stacks/<group>/<app>, or nothing
  git_r ls-tree -r --name-only "$1" stacks | sed -nE "s#^(stacks/[^/]+/$2)/docker-compose\.yml\$#\1#p" | head -n1 || true
}

changed_files() {  # changed_files <from> <to> <path>: files that matter to a running app
  git_r diff --name-only "$1" "$2" -- "$3" | grep -vE '(\.md|/backup|/firewall|/avatars/.*)$' || true
}

pinned_images() {  # pinned_images <commit> <path>: literal image lines (none with a $ in them)
  git_r show "$1:$2/docker-compose.yml" 2>/dev/null \
    | sed -nE "s/^[[:space:]]*image:[[:space:]]*[\"']?([^\"' #]+).*/\1/p" | grep -v '\$' || true
}

# An image tagged :local is built on the node from the app's Dockerfile and is in no registry. A new build
# keeps the tag, so compose up alone would go on with the old one: update and back both build first.
# Docker's cache makes that quick when nothing the image is made of has changed.
built_here() {  # built_here <commit> <path>: one of its images is
  grep -q ':local$' < <(pinned_images "$1" "$2")
}

running_images() {  # running_images <path>: images of the app's running containers
  sudo docker ps --filter "label=com.docker.compose.project.working_dir=$ROOT/$1" --format '{{.Image}}' 2>/dev/null \
    | sort -u || true
}

image_change() {  # image_change <commit> <path>: "old → new" for each pinned image that isn't running
  local want have short
  have="$(running_images "$2")"
  while IFS= read -r want; do
    [[ -n "$want" ]] || continue
    grep -qxF "$want" <<< "$have" && continue
    short="${want%@*}"; short="${short##*/}"
    printf '%s ' "$short"
  done < <(pinned_images "$1" "$2")
}

has_database() {  # has_database <commit> <path>: its backup file dumps a database
  grep -qE '^[[:space:]]*(pg|mongo|sqlite)[[:space:]]' < <(git_r show "$1:$2/backup" 2>/dev/null || true)
}

gated() {  # gated <commit> <path>: its prepare.sh holds image upgrades until acknowledged
  grep -q 'upgrade-gate' < <(git_r show "$1:$2/prepare.sh" 2>/dev/null || true)
}

# Settings setup-secrets.sh would have to ask for, one per line:
#   optional <app> <KEY>   an optional prompt not in the file yet. Without a terminal setup would save it
#                          blank for good, so while one waits, setup doesn't run on this node at all
#   required <app> <KEY>   a required prompt still empty. Without a terminal setup leaves it REPLACE_ME,
#                          which is harmless; it only holds its own app, and only if that app is updated
#   env .env.local <KEY>   a new required key in local.env.example
pending_input() {  # pending_input <commit>
  local app path file key kind rest current line
  while IFS= read -r app; do
    path="$(app_path "$1" "$app")"
    [[ -n "$path" ]] || continue
    file="$ROOT/$path/secrets.env.local"
    while read -r key kind rest; do
      [[ "$kind" == prompt && -n "$key" && "$key" != \#* ]] || continue
      current="$(grep -E "^$key=" "$file" 2>/dev/null | tail -n1 || true)"
      if [[ "$rest" == optional* ]]; then
        [[ -n "$current" && "$current" != *REPLACE_ME* ]] || echo "optional $app $key"
      else
        current="${current#*=}"; current="${current//[\"\']/}"
        [[ -n "$current" && "$current" != *REPLACE_ME* ]] || echo "required $app $key"
      fi
    done < <(git_r show "$1:$path/secrets.conf" 2>/dev/null || true)
  done < <(apps_at "$1")
  while IFS= read -r line; do
    [[ "$line" =~ ^([A-Za-z_][A-Za-z0-9_]*)=.*REPLACE_ME ]] || continue
    grep -qE "^${BASH_REMATCH[1]}=" "$ROOT/nodes/$NODE/.env.local" 2>/dev/null || echo "env .env.local ${BASH_REMATCH[1]}"
  done < <(git_r show "$1:nodes/$NODE/local.env.example" 2>/dev/null || true)
}

prompt_text() {  # prompt_text <commit> <app> <KEY>: the question setup-secrets.sh asks
  local path
  path="$(app_path "$1" "$2")"
  git_r show "$1:$path/secrets.conf" 2>/dev/null \
    | sed -nE "s/^$3[[:space:]]+prompt[[:space:]]+(optional[[:space:]]+)?//p" | head -n1 || true
}

# PLAN: one line per app this node runs at <to>: "<app>|<force|image|env>|<why>"
build_plan() {  # build_plan <from> <to>
  local from="$1" to="$2" app path files images envwide=0 why kind
  PLAN=(); IDLE=(); NEW_SECRETS=(); FIREWALL=0; DUMP=()
  if [[ -n "$(git_r diff --name-only "$from" "$to" -- stacks/fleet.env "nodes/$NODE/node.conf" "nodes/$NODE/local.env.example")" ]]; then
    envwide=1
  fi
  if [[ -n "$(git_r diff --name-only "$from" "$to" -- stacks/_lib/firewall.sh)" ]]; then FIREWALL=1; fi
  while IFS= read -r app; do
    path="$(app_path "$to" "$app")"
    [[ -n "$path" ]] || continue
    if [[ -n "$(git_r diff --name-only "$from" "$to" -- "$path/firewall")" ]]; then FIREWALL=1; fi
    if [[ -z "$(running_images "$path")" ]]; then
      if [[ -n "$(git_r diff --name-only "$from" "$to" -- "$path")" ]]; then IDLE+=("$app"); fi
      continue
    fi
    files="$(changed_files "$from" "$to" "$path" | sed "s#^$path/##" | tr '\n' ' ')"
    images="$(image_change "$to" "$path")"
    why='' kind=''
    [[ -z "$images" ]] || { why="image ${images% }"; kind=image; }
    if [[ -n "$files" ]]; then
      why="${why:+$why; }files ${files% }"
      # compose sees a changed compose file itself (image, labels, environment) and recreates only the
      # containers that changed; any other file (a mounted config) needs the recreate forced.
      if [[ -n "${files// /}" && -n "$(tr ' ' '\n' <<< "$files" | grep -vx -e docker-compose.yml -e '')" ]]; then kind=force
      else kind=compose; fi
    fi
    if [[ -z "$kind" && $envwide -eq 1 ]]; then why='fleet or node settings changed'; kind='env'; fi
    [[ -n "$kind" ]] || continue
    if [[ -n "$images" ]] && has_database "$to" "$path"; then DUMP+=("$app"); why="$why; database dumped first"; fi
    if [[ -n "$images" ]] && gated "$to" "$path"; then why="$why; upgrade gate asked below"; fi
    if [[ " $files " == *" secrets.conf "* ]]; then NEW_SECRETS+=("$app"); fi
    PLAN+=("$app|$kind|$why")
  done < <(apps_at "$to")
}

only_filter() {  # keeps the PLAN lines of the apps named in ONLY (all when ONLY is empty)
  [[ ${#ONLY[@]} -gt 0 ]] || return 0
  local keep=() line a
  for a in "${ONLY[@]}"; do
    for line in "${PLAN[@]}"; do [[ "${line%%|*}" != "$a" ]] || keep+=("$line"); done
    grep -q "^$a|" < <(printf '%s\n' "${PLAN[@]}") || note "$a: nothing to update here"
  done
  PLAN=("${keep[@]}")
}

show_plan() {  # show_plan <from> <to>
  local line app rest
  note "commit: $(git_r rev-parse --short "$1") → $(git_r log -1 --format='%h %s' "$2")" \
       "($(git_r rev-list --count "$1..$2") commits)"
  if [[ ${#PLAN[@]} -eq 0 ]]; then note "no running app here changes"; fi
  for line in "${PLAN[@]}"; do
    app="${line%%|*}"; rest="${line#*|}"
    note "update  $(printf '%-18s' "$app") ${rest#*|}"
    mark "change $app"
  done
  [[ ${#IDLE[@]} -eq 0 ]] || note "left alone, not running here: ${IDLE[*]}"
  [[ $FIREWALL -eq 0 ]] || note "firewall: sudo ./firewall.sh (adds rules only)"
  local stale
  stale="$(stale_rules "$2")"
  if [[ -n "$stale" ]]; then
    note "firewall rules no app asks for any more (--prune-firewall runs the firewall step first, then deletes them):"
    printf '%s\n' "$stale" | sed 's/^[0-9]* */    /'
    note "  removed with --prune-firewall, or by hand: sudo ufw status numbered, then sudo ufw delete <n>"
    mark "stale-firewall $(printf '%s\n' "$stale" | wc -l | tr -d ' ')"
  fi
  [[ ${#DUMP[@]} -eq 0 ]] || note "a database dump first, kept as a copy: ${DUMP[*]}"
  local kind key later=''
  while read -r kind app key; do
    [[ -n "$kind" ]] || continue
    case "$kind" in
      optional) note "waits for input: $app $key ($(prompt_text "$2" "$app" "$key"))"
                note "  (until it's answered, setup-secrets doesn't run here; update-fleet.sh offers a terminal)"
                mark "pending $app $key" ;;
      env)      note "waits for input: .env.local $key (new setting)"; mark "pending .env.local $key" ;;
      required) if in_plan "$app"; then
                  note "waits for input: $app $key ($(prompt_text "$2" "$app" "$key")); $app is held until then"
                  mark "pending $app $key"
                elif [[ " $later " != *" $app "* ]]; then later="$later $app"; fi ;;
    esac
  done < <(pending_input "$2")
  [[ -z "$later" ]] || note "not needed now (not running here; their own first setup asks):${later}"
  if [[ ${#PLAN[@]} -gt 0 ]]; then   # what the apps' own checks and gates say, asked read-only now
    local apps=() line errs held
    for line in "${PLAN[@]}"; do apps+=("${line%%|*}"); done
    errs="$(mktemp)"
    held="$(ask_apps_at "$2" "${apps[@]}" 2> "$errs")"
    [[ ! -s "$errs" ]] || { note "what the apps' own steps and checks say:"; cat "$errs"; }
    if [[ -n "$held" ]]; then
      note "held on --apply, until the steps above are done: $(tr '\n' ' ' <<< "$held")"
      while IFS= read -r app; do mark "hold $app"; done <<< "$held"
    fi
    rm -f "$errs"
  fi
  return 0
}

in_plan() { grep -q "^$1|" < <(printf '%s\n' "${PLAN[@]}"); }

# Firewall rules firewall.sh tagged "purrbrews <node>: <label>" whose label no app's firewall list has now, or
# whose source address the label's setting no longer gives (sieve's voice rules kept their label when Home
# Assistant moved from mochaPot to cellar, so a label alone never found the old ones).
current_labels() {  # current_labels <commit>: "<label><TAB><from>" for every rule this node's apps ask for then
  local app path line rule from
  while IFS= read -r app; do
    path="$(app_path "$1" "$app")"
    [[ -n "$path" ]] || continue
    while IFS= read -r line; do
      [[ "$line" == *#* && ! "$line" =~ ^[[:space:]]*# ]] || continue
      rule="${line%%#*}"; read -r _ _ _ from _ <<< "$rule"
      line="${line#*#}"; line="${line# }"; line="${line%"${line##*[![:space:]]}"}"
      [[ -n "$line" ]] && printf '%s\t%s\n' "$line" "${from:-}"
    done < <(git_r show "$1:$path/firewall" 2>/dev/null || true)
  done < <(apps_at "$1")
}

# source_moved <from> <source>: true only when <from> is a $KEY whose value is IPv4 addresses (as firewall.sh
# resolves it, from this checkout's settings) and the rule's source isn't one of them. Anything it can't
# tell (LAN, NETWORK, any, a literal, an empty or non-address value) counts as not moved, so it is kept.
source_moved() {
  local key want a ip='^[0-9]{1,3}(\.[0-9]{1,3}){3}$'
  [[ "$1" == \$* && "$2" =~ $ip ]] || return 1
  key="${1#\$}"; [[ "$key" =~ ^[A-Z][A-Z0-9_]*$ ]] || return 1
  want="$(node_value "$key" 2>/dev/null < /dev/null)"
  [[ -n "$want" ]] || return 1
  for a in $want; do [[ "$a" =~ $ip ]] || return 1; [[ "$a" != "$2" ]] || return 1; done
  return 0
}

rule_source() {  # rule_source <ufw numbered line>: its From column, the last word before the comment
  local s="${1%%#*}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "${s##*[[:space:]]}"
}

stale_rules() {  # stale_rules <commit>: "<number> <the ufw line>" per stale rule, highest number first
  local labels line num comment label from src keep
  labels="$(current_labels "$1")"
  sudo ufw status numbered 2>/dev/null | while IFS= read -r line; do
    [[ "$line" =~ ^\[\ *([0-9]+)\] ]] || continue
    num="${BASH_REMATCH[1]}"
    [[ "$line" == *"# purrbrews $NODE: "* ]] || continue
    comment="${line##*# purrbrews $NODE: }"
    shopt -s nocasematch
    if [[ "$line" =~ (^|[^0-9])22(/tcp|/udp|[[:space:]]) || "$comment" == *ssh* ]]; then shopt -u nocasematch; continue; fi
    shopt -u nocasematch
    keep=0
    while IFS=$'\t' read -r label from; do
      [[ -n "$label" ]] || continue
      if [[ "$comment" == "$label" ]]; then src="$(rule_source "$line")"
      elif [[ "$comment" == "$label from "* ]]; then src="${comment#"$label from "}"
      else continue; fi
      source_moved "$from" "$src" || { keep=1; break; }
    done <<< "$labels"
    [[ $keep -eq 1 ]] || printf '%s %s\n' "$num" "$line"
  done | sort -rn
}

prune_firewall() {
  local num line
  while read -r num line; do
    [[ -n "$num" ]] || continue
    sudo ufw --force delete "$num" > /dev/null && note "deleted: $line"
  done < <(stale_rules HEAD)
}

# ── the node and its state ──────────────────────────────────────────────────
find_node() {
  local name d
  name="$(sed -n 's/^NODE=//p' "$ROOT/.env" 2>/dev/null | tail -n1 | tr -d "\"'")"
  [[ -n "$name" ]] || name="$(hostname -s)"
  NODE=''
  for d in "$ROOT"/nodes/*/; do
    d="$(basename "$d")"
    [[ "${d,,}" != "${name,,}" ]] || NODE="$d"
  done
  [[ -n "$NODE" ]] || refuse "'$name' isn't a node of this fleet."
}

rendered_hashes() {  # every rendered config of this node's apps, with its checksum
  local app path
  while IFS= read -r app; do
    path="$(app_path HEAD "$app")"
    [[ -n "$path" && -d "$ROOT/$path" ]] || continue
    find "$ROOT/$path" -name '*.template' -type f | sort | while IFS= read -r t; do
      if [[ -f "${t%.template}" ]]; then printf '%s %s\n' "$app" "$(sha256sum < "${t%.template}" | cut -c1-64)"; fi
    done
  done < <(apps_at HEAD)
  return 0
}

begin_state() {  # begin_state <to>: remembers the commit this update started from, once
  install -d -m 700 "$STATE_HOME/current"
  local s="$STATE_HOME/current"
  [[ -f "$s/from" ]] || git_r rev-parse HEAD > "$s/from"
  [[ -f "$s/rendered" ]] || rendered_hashes > "$s/rendered"
  printf '%s\n' "$1" > "$s/to"
}

# clean_tree <commit> [plan]: an edit to a file git tracks stops the update, because the checkout would
# lose it. A file git doesn't know about (a key copied to the wrong folder, say) is left where it is and
# named, unless <commit> has something at that path, which the checkout would trip over. With plan,
# says what --apply would do instead of refusing.
clean_tree() {
  local to="$1" how="${2:-}" path stray=() blocking=''
  [[ -z "$(git_r status --porcelain --untracked-files=no)" ]] \
    || blocking="$ROOT has local changes to files in git: git -C $ROOT status"
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    if git_r cat-file -e "$to:${path%/}" 2>/dev/null; then
      [[ -n "$blocking" ]] || blocking="$path isn't in git here, but $to has something at that path; move it out of $ROOT first"
    else
      stray+=("$path")
    fi
  done < <(git_r ls-files --others --exclude-standard --directory)
  (( ${#stray[@]} == 0 )) || note "not part of the repo, left where they are: ${stray[*]}"
  [[ -n "$blocking" ]] || return 0
  if [[ "$how" == plan ]]; then note "--apply will stop here: $blocking"; mark "dirty"; else refuse "$blocking"; fi
}

guards() {  # guards <to>
  [[ $EUID -ne 0 ]] || refuse "run this as barista, not with sudo."
  [[ -d "$ROOT/.git" ]] || refuse "$ROOT isn't a checkout."
  clean_tree "$1"
  git_r merge-base --is-ancestor "$1" origin/main || refuse "$1 isn't on main, so it wasn't merged."
  local hour
  hour="$(TZ=Asia/Kolkata date +%-H)"
  if (( hour >= 1 && hour < 5 )); then
    [[ $DURING -eq 1 ]] || refuse "the nightly backups run between 01:30 and 05:00 IST. Try later, or pass --during-backups once."
    hold_backups
  fi
}

# --during-backups, a one-off: a nightly backup running now is waited for (up to 30 minutes), then this
# node's backup timers are stopped for the update and started again at the end, success or not. A
# timer is Persistent, so a 01:30 run missed meanwhile starts as soon as it's back. The dumps here and
# the nightly's also share backup.sh's lock, so they never run at the same moment.
hold_backups() {
  local waited=0 t
  while [[ -n "$(systemctl list-units --plain --no-legend --state=active 'purrbrews-backup@*.service' 2>/dev/null)" ]]; do
    (( waited < 1800 )) || refuse "the nightly backup is still running after 30 minutes; try again when it's done."
    (( waited > 0 )) || note "the nightly backup is running; waiting for it to finish"
    sleep 30; waited=$((waited + 30))
  done
  STOPPED_TIMERS="$(systemctl list-units --plain --no-legend --state=active 'purrbrews-backup@*.timer' 2>/dev/null | awk '{print $1}')"
  for t in $STOPPED_TIMERS; do
    sudo systemctl stop "$t" || refuse "couldn't pause $t, so nothing was changed."
    note "paused $t for the update"
  done
}

restart_backups() {
  local t
  for t in ${STOPPED_TIMERS:-}; do
    sudo systemctl start "$t" && note "started $t again" || printf 'WARNING: start %s again: sudo systemctl start %s\n' "$t" "$t" >&2
  done
  STOPPED_TIMERS=''
}

node_value() {  # node_value <KEY> [default]: the effective setting, as compose.sh sees it
  local v
  v="$(cd "$ROOT/nodes/$NODE" && bash -c 'source ../../stacks/_lib/common.sh; load_node .; env_value "$1"' _ "$1")"
  printf '%s' "${v:-${2:-}}"
}

# ask_apps_at <commit> <app...>: prints the apps that must be held, their reasons on stderr. Each app's
# update-check.sh, and the upgrade gate of a gated app whose image changes, are asked as they are at
# <commit>. For a commit not checked out (the dry run), they run from a throwaway copy of that commit's
# files beside copies of this node's settings, so nothing in the checkout changes.
ask_apps_at() {
  local commit="$1" app path out base="$ROOT" tmp='' data
  shift
  if [[ "$(git_r rev-parse "$commit")" != "$(git_r rev-parse HEAD)" ]]; then
    tmp="$(mktemp -d)"; chmod 700 "$tmp"; base="$tmp"
    local paths=() p f
    for p in stacks "nodes/$NODE"; do git_r cat-file -e "$commit:$p" 2>/dev/null && paths+=("$p"); done
    if ! git_r archive "$commit" "${paths[@]}" | tar -x -C "$tmp"; then
      rm -rf "$tmp"
      echo "  couldn't read the checks of $commit, so every app counts as held" >&2
      printf '%s\n' "$@"
      return 0
    fi
    [[ ! -f "$ROOT/.env" ]] || cp -p "$ROOT/.env" "$tmp/.env"
    [[ ! -f "$ROOT/nodes/$NODE/.env.local" ]] || cp -p "$ROOT/nodes/$NODE/.env.local" "$tmp/nodes/$NODE/.env.local"
    while IFS= read -r f; do   # every app's settings, as copies only (a prepare step reads another app's)
      [[ -d "$tmp/$(dirname "$f")" ]] && cp -p "$ROOT/$f" "$tmp/$f"
    done < <(cd "$ROOT" && find stacks -name secrets.env.local -type f)
  fi
  data="$(node_value DATA_DIR /srv/data)"
  local rc
  for app in "$@"; do
    path="$(app_path "$commit" "$app")"
    [[ -n "$path" ]] || continue
    # update-prepare.sh does what a hand would (LLDAP for Authelia, Open WebUI's gate). In the dry run it
    # only says what it would do, and the checks after it are left until --apply, when it has done it.
    if [[ -f "$base/$path/update-prepare.sh" ]]; then
      rc=0
      if [[ -n "$tmp" ]]; then out="$(bash "$base/$path/update-prepare.sh" "$base/nodes/$NODE" --dry-run 2>&1)" || rc=$?
      else out="$(bash "$base/$path/update-prepare.sh" "$base/nodes/$NODE" 2>&1)" || rc=$?; fi
      printf '%s\n' "$out" >&2
      if [[ -n "$tmp" && $rc -eq 10 ]]; then continue; fi
      if [[ $rc -ne 0 ]]; then echo "  $app: its prepare step failed (above), so it waits" >&2; echo "$app"; continue; fi
    fi
    if [[ -f "$base/$path/update-check.sh" ]]; then
      if ! out="$(bash "$base/$path/update-check.sh" "$base/nodes/$NODE" 2>&1)"; then
        printf '%s\n' "$out" >&2; echo "$app"; continue
      fi
      printf '%s\n' "$out" >&2
    fi
    if gated "$commit" "$path" && [[ -n "$(image_change "$commit" "$path")" ]]; then
      if ! out="$(PURRBREWS_GATE_CHECK=1 PURRBREWS_NODE_DIR="$base/nodes/$NODE" bash "$base/$path/prepare.sh" "$data" 2>&1)"; then
        printf '  %s\n' "$out" >&2; echo "$app"
      fi
    fi
  done
  [[ -z "$tmp" ]] || rm -rf "$tmp"
  return 0
}

keep_rendered() {  # keep_rendered <save|restore> <dir> <app...>: a held app's rendered configs stay as they run
  local how="$1" dir="$2" app path t i=0; shift 2
  for app in "$@"; do
    path="$(app_path HEAD "$app")"
    [[ -n "$path" && -d "$ROOT/$path" ]] || continue
    while IFS= read -r t; do
      i=$((i + 1))
      if [[ "$how" == save ]]; then [[ ! -f "${t%.template}" ]] || cp -p "${t%.template}" "$dir/$i"
      elif [[ -f "$dir/$i" ]]; then cp -p "$dir/$i" "${t%.template}"; fi
    done < <(find "$ROOT/$path" -name '*.template' -type f | sort)
  done
}

verify_all() {  # update-verify.sh of every running app that has one
  local app path out
  while IFS= read -r app; do
    path="$(app_path HEAD "$app")"
    [[ -n "$path" && -f "$ROOT/$path/update-verify.sh" && -n "$(running_images "$path")" ]] || continue
    log "$app: checking it still works with the rest"
    if out="$(bash "$ROOT/$path/update-verify.sh" "$ROOT/nodes/$NODE" 2>&1)"; then printf '%s\n' "$out"
    else printf '%s\n' "$out"; mark "verify-failed $app"; fi
  done < <(apps_at HEAD)
}

# optional_db_only <app>: every database its backup file dumps is marked optional (one the app only
# creates once it's set up, like FreshRSS before its first user)
optional_db_only() {
  local path lines
  path="$(app_path HEAD "$1")"
  lines="$(git_r show "HEAD:$path/backup" 2>/dev/null | grep -E '^[[:space:]]*(pg|mongo|sqlite)[[:space:]]' || true)"
  [[ -n "$lines" ]] && ! grep -qvE '[[:space:]]optional[[:space:]]*$' <<< "$lines"
}

# pull_image <image>: the pinned image is on this node afterwards. `docker pull -q` can fail on an image
# a plain pull fetches fine (Docker 29 said "target.MediaType must be set" for Forgejo's, from codeberg.org,
# on 31 Dec 2026), so a failed quiet pull is tried once more without -q. Either way what counts is that
# the image is here by its digest, so one already pulled by hand also passes.
pull_image() {
  local img="$1" ref
  sudo docker pull -q "$img" > /dev/null && return 0
  note "the quiet pull of ${img%@*} failed; trying a plain pull"
  sudo docker pull "$img" > /dev/null || true
  ref="$img"
  if [[ "$img" == *@sha256:* ]]; then   # repo@digest: the form every image store looks up
    ref="${img%@*}"; [[ "${ref##*/}" == *:* ]] && ref="${ref%:*}"; ref="$ref@${img#*@}"
  fi
  if sudo docker image inspect "$ref" > /dev/null 2>&1; then
    note "${img%@*} is on this node by its digest"
    return 0
  fi
  return 1
}

dump_first() {  # dump_first <app...>: a fresh, read-back dump of each, copied out of the dump store
  local stamp marker dumps app fresh
  stamp="$(date +%Y%m%d-%H%M%S)"
  marker="$(mktemp)"
  dumps="$(node_value DUMP_DIR /srv/dumps)"
  log "Database dump first: $*"
  sudo "$ROOT/nodes/$NODE/backup.sh" dump || note "the dump reported a problem (above); checking the apps that change"
  for app in "$@"; do
    fresh="$(sudo find "$dumps/$NODE/$app" -maxdepth 1 -type f -newer "$marker" 2>/dev/null | head -n1 || true)"
    if [[ -z "$fresh" ]] && optional_db_only "$app" \
       && [[ -z "$(sudo find "$dumps/$NODE/$app" -type f 2>/dev/null | head -n1 || true)" ]]; then
      note "$app: no database yet (its backup file marks it optional and it was never dumped), so nothing to lose"
      continue
    fi
    if [[ -z "$fresh" ]]; then rm -f "$marker"; git_r checkout -q --detach "$FROM_HEAD"; stop "no fresh dump of $app, so nothing was updated." "sudo ./backup.sh dump"; fi
    sudo install -d -m 700 "$COPIES/$stamp"
    sudo cp -a "$dumps/$NODE/$app" "$COPIES/$stamp/"
    printf '%s %s\n' "$app" "$COPIES/$stamp/$app" >> "$STATE_HOME/current/copies"
    note "$app: copy kept in $COPIES/$stamp/$app"
  done
  rm -f "$marker"
}

# ── modes ───────────────────────────────────────────────────────────────────
do_plan() {
  local to="$1" from
  from="$(cat "$STATE_HOME/current/from" 2>/dev/null || git_r rev-parse HEAD)"
  git_r merge-base --is-ancestor "$from" "$to" || refuse "this node is on a commit that $to doesn't contain."
  clean_tree "$to" plan
  build_plan "$from" "$to"
  only_filter
  show_plan "$from" "$to"
  mark result planned
}

do_setup() {
  local to="$1"
  [[ -t 0 ]] || refuse "setup asks questions, so it needs a terminal (update-fleet.sh opens one with ssh -t)."
  guards "$to"
  git_r merge-base --is-ancestor HEAD "$to" || refuse "this node is on a commit that $to doesn't contain."
  begin_state "$to"
  git_r checkout -q --detach "$to"
  cd "$ROOT/nodes/$NODE"
  ./setup-secrets.sh || note "Some values are still missing (listed above); the apps that need them stay held."
}

do_apply() {
  local to="$1" from line app path kind why held=() hold='' args failed_render=0 a pending trap_keys dump=()
  guards "$to"
  FROM_HEAD="$(git_r rev-parse HEAD)"
  git_r merge-base --is-ancestor HEAD "$to" || refuse "this node is on a commit that $to doesn't contain."
  begin_state "$to"
  from="$(cat "$STATE_HOME/current/from")"
  build_plan "$from" "$to"
  local full=("${PLAN[@]}")
  only_filter
  show_plan "$from" "$to"
  if [[ ${#ONLY[@]} -gt 0 && ${#PLAN[@]} -eq 0 ]]; then mark result 'done'; exit 0; fi
  if [[ ${#PLAN[@]} -eq 0 && $FIREWALL -eq 0 ]]; then
    git_r checkout -q --detach "$to"
    finish 0
  fi
  printf '%s\n' "${full[@]}" > "$STATE_HOME/current/plan"
  local todo=()   # a rerun skips what an earlier run of this same commit finished
  for line in "${PLAN[@]}"; do
    if grep -qxF "${line%%|*} $to" "$STATE_HOME/current/done" 2>/dev/null; then note "${line%%|*}: done in an earlier run"
    else todo+=("$line"); fi
  done
  PLAN=("${todo[@]}")
  for a in "${DUMP[@]}"; do grep -q "^$a|" < <(printf '%s\n' "${PLAN[@]}") && dump+=("$a"); done

  pending="$(pending_input "$to")"
  ! grep -q '^env ' <<< "$pending" || refuse "new settings in .env.local need a value first: run setup (update-fleet.sh asks)."
  trap_keys="$(grep '^optional ' <<< "$pending" || true)"
  if [[ -n "$trap_keys" ]]; then   # setup can't run, so apps with new secrets can't get them either
    hold="$(cut -d' ' -f2 <<< "$trap_keys" | sort -u | tr '\n' ' ')"
    read -r -a a <<< "$hold"
    held+=("${a[@]}" "${NEW_SECRETS[@]}")
  fi
  while read -r _ app _; do
    [[ -n "$app" ]] && in_plan "$app" && held+=("$app")
  done < <(grep '^required ' <<< "$pending" || true)

  log "Checking out $(git_r log -1 --format='%h %s' "$to")"
  git_r checkout -q --detach "$to"
  cd "$ROOT/nodes/$NODE"

  local asked=() line2
  for line2 in "${PLAN[@]}"; do [[ " ${held[*]} " == *" ${line2%%|*} "* ]] || asked+=("${line2%%|*}"); done
  if [[ ${#asked[@]} -gt 0 ]]; then
    log "Asking the apps whether they can go ahead"
    while IFS= read -r a; do [[ -z "$a" ]] || held+=("$a"); done < <(ask_apps_at HEAD "${asked[@]}")
    [[ ${#held[@]} -eq 0 ]] || note "held: ${held[*]}"
  fi

  # By the pins in git, not through compose: compose would first need every setting in the compose file,
  # and a value this node makes for itself (sieve's Gatus token) only exists after the settings step.
  log "Pulling images, before anything restarts"
  local img pinned
  for line in "${PLAN[@]}"; do
    app="${line%%|*}"
    [[ " ${held[*]} " != *" $app "* ]] || continue
    path="$(app_path "$to" "$app")"
    pinned="$(pinned_images "$to" "$path" | grep -v ':local$' || true)"
    if [[ -z "$pinned" ]]; then
      built_here "$to" "$path" || note "$app: no pinned image to pull"
      continue
    fi
    while IFS= read -r img; do
      pull_image "$img" && continue
      git_r checkout -q --detach "$FROM_HEAD"
      stop "couldn't download $app's image ${img%@*}, so nothing restarted and the checkout is back." \
           "for 'unauthorized': sudo docker login ghcr.io -u purrMonster (a read:packages token)"
    done <<< "$pinned"
  done
  # After every pull, so a failed download leaves no new build behind under the tag the app runs.
  for line in "${PLAN[@]}"; do
    app="${line%%|*}"
    [[ " ${held[*]} " != *" $app "* ]] || continue
    built_here "$to" "$(app_path "$to" "$app")" || continue
    log "$app: building its image here (minutes, if what it's made of changed)"
    if ! ./compose.sh "$app" build; then
      git_r checkout -q --detach "$FROM_HEAD"
      stop "couldn't build $app's image, so nothing restarted and the checkout is back." \
           "the build's own output above; if a download failed, run the update again"
    fi
  done

  local d keep=()
  for d in "${dump[@]}"; do [[ " ${held[*]} " == *" $d "* ]] || keep+=("$d"); done
  [[ ${#keep[@]} -eq 0 ]] || dump_first "${keep[@]}"

  local kept
  kept="$(mktemp -d)"
  [[ ${#held[@]} -eq 0 ]] || keep_rendered save "$kept" "${held[@]}"
  if [[ -z "$trap_keys" ]]; then
    log "Settings: ./setup-secrets.sh (it renders the configs too)"
    ./setup-secrets.sh < /dev/null || note "Some values are still missing (listed above). compose.sh refuses an app that needs one."
  else
    log "Settings wait for input (${hold% }), so only ./render-configs.sh"
    ./render-configs.sh || failed_render=1
    note "held for now: ${held[*]}"
  fi
  [[ ${#held[@]} -eq 0 ]] || keep_rendered restore "$kept" "${held[@]}"
  rm -rf "$kept"

  if [[ $FIREWALL -eq 1 || $PRUNE -eq 1 ]]; then
    # with --prune-firewall it runs even when no list changed: a relabelled rule (sieve's voice
    # satellite) is then added under its new label before the old one is deleted
    log "Firewall (adds rules only)"
    sudo ./firewall.sh || stop "firewall.sh failed; nothing was restarted yet." "sudo ./firewall.sh --dry-run"
    if [[ $PRUNE -eq 1 ]]; then
      log "Firewall: deleting the rules no app asks for any more"
      prune_firewall
    fi
  fi

  local after
  after="$(rendered_hashes)"
  for line in "${PLAN[@]}"; do
    app="${line%%|*}"; kind="${line#*|}"; why="${kind#*|}"; kind="${kind%%|*}"
    if [[ " ${held[*]} " == *" $app "* ]]; then note "$app: held"; mark "held $app"; continue; fi
    args=(up -d --wait --wait-timeout "$WAIT")
    if [[ "$kind" == force ]] || ! diff -q <(grep "^$app " "$STATE_HOME/current/rendered") <(grep "^$app " <<< "$after") >/dev/null; then
      args+=(--force-recreate)
    fi
    log "$app: $why"
    STARTING=1
    ./compose.sh "$app" "${args[@]}" || stop "$app didn't come up healthy." "./compose.sh $app ps; ./compose.sh $app logs --tail 50"
    note "$app is up"
    UPDATED=$((UPDATED + 1))
    printf '%s %s\n' "$app" "$to" >> "$STATE_HOME/current/done"
    mark "done $app"
  done
  [[ $failed_render -eq 0 ]] || note "some configs didn't render (above); their apps were held or kept their old config."
  verify_all
  if [[ ${#held[@]} -gt 0 ]]; then
    note "held: ${held[*]}. Answer what they wait for, then: update-fleet.sh --apply --node $NODE --only <app>"
    finish 2
  fi
  for line in "${full[@]}"; do   # a run with --only finishes the update once nothing is left
    grep -qxF "${line%%|*} $to" "$STATE_HOME/current/done" 2>/dev/null \
      || { note "still to update here: ${line%%|*}"; mark result partial; exit 0; }
  done
  finish 0
}

finish() {  # finish <code>: a complete update becomes "last", kept for back
  if [[ "$1" -eq 0 && -d "$STATE_HOME/current" ]]; then
    rm -rf "$STATE_HOME/last"
    mv "$STATE_HOME/current" "$STATE_HOME/last"
  fi
  if [[ "$1" -eq 0 ]]; then log "$NODE: finished"; mark result 'done'
  else log "$NODE: finished, with apps held"; mark result held; fi
  exit "$1"
}

do_back() {
  local s line app path copy held=()
  if [[ -d "$STATE_HOME/current" ]]; then s="$STATE_HOME/current"; else s="$STATE_HOME/last"; fi
  [[ -f "$s/from" ]] || refuse "no update is recorded here, so there is nothing to go back to."
  [[ $EUID -ne 0 ]] || refuse "run this as barista, not with sudo."
  clean_tree "$(cat "$s/from")"
  log "Back to $(git_r log -1 --format='%h %s' "$(cat "$s/from")")"
  git_r checkout -q --detach "$(cat "$s/from")"
  cd "$ROOT/nodes/$NODE"
  ./render-configs.sh || note "some configs didn't render (above)"
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    app="${line%%|*}"
    copy="$(sed -n "s/^$app //p" "$s/copies" 2>/dev/null | tail -n1 || true)"   # no copies file when nothing was dumped
    if [[ -n "$copy" ]]; then
      # Its database may have been changed for good by the new image; the old image can't be trusted on it.
      held+=("$app")
      note "$app: left on the new image. Its database copy is $copy; restoring it is a by-hand step"
      note "  (recovery/RECOVERY.md). Until then, don't run ./compose.sh $app up: it would start the old image."
      continue
    fi
    path="$(app_path HEAD "$app")"
    [[ -n "$path" && -n "$(running_images "$path")" ]] || { note "$app isn't running; left alone"; continue; }
    log "$app"
    if built_here HEAD "$path" && ! ./compose.sh "$app" build; then
      printf '\nSTOPPED: %s could not be built as it was; it still runs the newer build\n' "$app" >&2
      mark result failed; exit 1
    fi
    ./compose.sh "$app" up -d --force-recreate --wait --wait-timeout "$WAIT" \
      || { printf '\nSTOPPED: %s did not come back\n' "$app" >&2; mark result failed; exit 1; }
  done < "$s/plan"
  note "firewall rules added by the update stay: sudo ufw status numbered, then sudo ufw delete <n>"
  mv "$s" "$STATE_HOME/undone-$(date +%s)"
  log "$NODE is back${held:+, except ${held[*]}}"
  mark result back
}

# ── values made on one node, needed on another (secrets.conf: KEY from <node> <app> <KEY>) ───────
# update-fleet.sh asks each node what it needs (relay-list), reads the value where it's made
# (relay-get, base64 on stdout, which update-fleet.sh keeps in memory only) and hands it over on stdin
# (relay-set, from PURRBREWS_RELAY_VALUE). Values are never printed or logged. None of this dumps or
# pulls anything, so it isn't bound by the backup window.
dir_of() {  # dir_of <app or tool>: stacks/<group>/<name> in the checkout
  local d
  for d in "$ROOT"/stacks/*/"$1"; do [[ -d "$d" ]] && { printf '%s' "${d#"$ROOT"/}"; return 0; }; done
  return 0
}

node_names() {  # this node's APPS and TOOLS, one per line
  (
    APPS=(); TOOLS=()
    # shellcheck source=/dev/null
    source "$ROOT/nodes/$NODE/node.conf"
    printf '%s\n' "${APPS[@]}" "${TOOLS[@]}"
  )
}

# relay_list [commit]: the values this node takes from others. With a commit, as that commit asks
# (the dry run, before the checkout moves there); without, as the checkout asks.
do_relay_list() {
  local at="${1:-}" name dir spec key kind node app src
  while IFS= read -r name; do
    if [[ -n "$at" ]]; then
      dir="$(git_r ls-tree -d --name-only "$at" -- stacks/ | while read -r g; do
        git_r cat-file -e "$at:$g/$name" 2>/dev/null && { printf '%s' "$g/$name"; break; }; done)"
    else
      dir="$(dir_of "$name")"
    fi
    [[ -n "$dir" ]] || continue
    while IFS= read -r spec; do
      while read -r key kind node app src _; do
        [[ "$kind" == from && -n "$src" ]] && mark "relay $name $key $node $app $src"
      done < <(if [[ -n "$at" ]]; then git_r show "$at:$spec"; else cat "$ROOT/$spec"; fi)
    done < <(if [[ -n "$at" ]]; then git_r ls-tree --name-only "$at" -- "$dir/" | grep '/secrets[^/]*\.conf$' || true
             else cd "$ROOT" && for f in "$dir"/secrets*.conf; do [[ -f "$f" ]] && printf '%s\n' "$f"; done; fi)
  done < <(if [[ -n "$at" ]]; then node_names_at "$at"; else node_names; fi)
  mark result listed
}

node_names_at() {  # node_names_at <commit>: this node's APPS and TOOLS at that commit
  (
    APPS=(); TOOLS=()
    # shellcheck source=/dev/null
    source <(git_r show "$1:nodes/$NODE/node.conf")
    printf '%s\n' "${APPS[@]}" "${TOOLS[@]}"
  )
}

do_relay_get() {
  local dir value
  dir="$(dir_of "$RELAY_APP")"
  value="$(cd "$ROOT/nodes/$NODE" && bash -c 'source ../../stacks/_lib/common.sh; env_get "$1" "$2"' _ "$ROOT/$dir/secrets.env.local" "$RELAY_KEY")"
  if is_unset "$value"; then mark "value -"; else mark "value $(printf '%s' "$value" | base64 -w0)"; fi
}
is_unset() { [[ -z "$1" || "$1" == *REPLACE_ME* ]]; }

do_relay_set() {
  [[ $EUID -ne 0 ]] || refuse "run this as barista, not with sudo."
  local dir file value
  dir="$(dir_of "$RELAY_APP")"
  [[ -n "$dir" ]] || refuse "$RELAY_APP isn't in this checkout."
  file="$ROOT/$dir/secrets.env.local"
  value="$(printf '%s' "${PURRBREWS_RELAY_VALUE:-}" | base64 -d 2>/dev/null)" || refuse "the value didn't arrive whole."
  is_unset "$value" && refuse "no value arrived for $RELAY_KEY."
  (umask 077; touch "$file")
  cp -p "$file" "$file.before-relay"
  (cd "$ROOT/nodes/$NODE" && bash -c 'source ../../stacks/_lib/common.sh; env_put "$1" "$2" "$3"' _ "$file" "$RELAY_KEY" "$value")
  unset value
  note "$RELAY_APP: $RELAY_KEY carried over (previous file kept as secrets.env.local.before-relay)"
  cd "$ROOT/nodes/$NODE"
  if [[ -f "$ROOT/$dir/docker-compose.yml" && -n "$(running_images "$dir")" ]]; then
    ./render-configs.sh > /dev/null || stop "render-configs failed after carrying $RELAY_KEY" "./render-configs.sh"
    STARTING=1
    ./compose.sh "$RELAY_APP" up -d --force-recreate --wait --wait-timeout "$WAIT" \
      || stop "$RELAY_APP didn't come back after $RELAY_KEY was carried over." "./compose.sh $RELAY_APP logs --tail 50"
    note "$RELAY_APP restarted with it"
  fi
  mark "relayed $RELAY_APP $RELAY_KEY"
  mark result relayed
}

main() {
  local mode="${1:-}" to=''
  shift || true
  ONLY=(); PRUNE=0; DURING=0
  case "$mode" in
    plan|apply|setup) to="${1:-}"; shift || true
      [[ "$to" =~ ^[0-9a-f]{40}$ ]] || refuse "give the full commit to go to."
      local a
      for a in "$@"; do
        if [[ "$a" == --prune-firewall ]]; then PRUNE=1
        elif [[ "$a" == --during-backups ]]; then DURING=1
        elif [[ "$a" =~ ^[a-z0-9-]+$ ]]; then ONLY+=("$a")
        else refuse "not an app name: $a"; fi
      done ;;
    back) ;;
    relay-list) to="${1:-}"
      [[ -z "$to" || "$to" =~ ^[0-9a-f]{40}$ ]] || refuse "give the full commit to list at." ;;
    relay-get|relay-set) [[ "${1:-}" =~ ^[a-z0-9-]+$ && "${2:-}" =~ ^[A-Z_][A-Z0-9_]*$ ]] || refuse "usage: $mode <app> <KEY>"
      RELAY_APP="$1"; RELAY_KEY="$2" ;;
    -h|--help|'') sed -n '3,47p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) refuse "unknown mode: $mode" ;;
  esac
  find_node
  log "$NODE"
  case "$mode" in
    plan) do_plan "$to" ;; apply) do_apply "$to" ;; setup) do_setup "$to" ;; back) do_back ;;
    relay-list) do_relay_list "$to" ;; relay-get) do_relay_get ;; relay-set) do_relay_set ;;
  esac
}

main "$@"
