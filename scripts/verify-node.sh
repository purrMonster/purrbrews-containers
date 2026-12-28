#!/usr/bin/env bash
# verify-node.sh <commit>: a read-only health report of this node, for scripts/verify-fleet.sh on the
# Mac, which streams this file over ssh. It only looks: git rev-parse/status/show, docker ps/inspect,
# systemctl is-active/show/list-units, ufw status and find. Nothing is started, stopped or written,
# apart from verify-fleet.sh's own temp folder, which it removes.
#
# One line per finding:
#   @@node|<node>
#   @@check|<area>|<item>|PASS|FAIL|WARN|SKIP|<why>
#   @@host|<app>|<hostname>        a Traefik route of a running app, for the Mac to open
#   @@behind|<commit>              this node is on another commit than the one given; the Mac, which has
#                                  both, says whether that matters (verify-fleet.sh, commit_check)
set -uo pipefail

SHA="${1:-}"
ROOT="${PURRBREWS_ROOT:-/opt/purrbrews}"
out() { printf '@@check|%s|%s|%s|%s\n' "$1" "$2" "$3" "$4"; }
short() { printf '%s' "${1:0:7}"; }
repo_of() { local i="${1%@*}"; i="${i%:*}"; printf '%s' "${i##*/}"; }   # ghcr.io/a/b:1@sha256:.. → b

# image_differs <container> <image as docker ps names it> <pin>: prints why and succeeds only when the
# container really runs something other than the pin. docker ps names an image by repo:tag even when the
# container was made from repo:tag@sha256:…, so a pin with a digest is compared by content: the image
# the container runs against the pin's image ID, then against the digests that image was pulled as.
image_differs() {
  local name="$1" image="$2" pin="$3" want have pin_id digests digest got=''
  if [[ "$pin" != *@sha256:* ]]; then
    printf '%s runs %s:%s but git pins %s' "$name" "$(repo_of "$image")" "${image##*:}" "${pin##*/}"
    return 0
  fi
  want="${pin##*@}"
  have="$(sudo docker inspect -f '{{.Image}}' "$name" 2>/dev/null || true)"
  if [[ -n "$have" ]]; then
    pin_id="$(sudo docker image inspect -f '{{.Id}}' "$pin" 2>/dev/null || true)"
    [[ -n "$pin_id" && "$pin_id" == "$have" ]] && return 1
    digests="$(sudo docker image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$have" 2>/dev/null || true)"
    while IFS= read -r digest; do
      [[ -n "$digest" && "${digest##*@}" == "$want" && "$(repo_of "$digest")" == "$(repo_of "$pin")" ]] && return 1
    done <<< "$digests"
    got="$(sed -n 's/.*@//p' <<< "$digests" | head -n1)"
    got="${got:-$have}"
  fi
  pin="${pin##*/}"; image="${image%@*}"
  printf '%s runs %s:%s at %s but git pins %s at %s' "$name" "$(repo_of "$image")" "${image##*:}" \
    "$(digest_short "$got")" "${pin%@*}" "$(digest_short "$want")"
}
digest_short() { if [[ -n "$1" ]]; then printf '%s' "${1:0:19}"; else printf 'an image docker could not name'; fi; }   # sha256: and 12

# ── which node ───────────────────────────────────────────────────────────────
NODE="$(sed -n 's/^NODE=//p' "$ROOT/.env" 2>/dev/null | tail -n1 | tr -d "\"'")"
[[ -n "$NODE" ]] || NODE="$(hostname -s)"
for d in "$ROOT"/nodes/*/; do d="$(basename "$d")"; [[ "${d,,}" != "${NODE,,}" ]] || NODE="$d"; done
printf '@@node|%s\n' "$NODE"
if [[ ! -f "$ROOT/nodes/$NODE/node.conf" ]]; then out node checkout FAIL "$ROOT/nodes/$NODE/node.conf is missing"; exit 0; fi

# ── the checkout ─────────────────────────────────────────────────────────────
head="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)"
if [[ -z "$SHA" ]]; then out node commit WARN "no commit to compare with; on $(short "$head")"
elif [[ "$head" == "$SHA" ]]; then out node commit PASS "on $(short "$SHA")"
else printf '@@behind|%s\n' "$head"; fi   # verify-fleet.sh judges it: the node may not have fetched $SHA
if [[ -n "$(git -C "$ROOT" status --porcelain --untracked-files=no 2>/dev/null)" ]]; then
  out node "local edits" FAIL "files in git were edited on the node: git -C $ROOT status"
else
  out node "local edits" PASS "none"
fi
stray="$(git -C "$ROOT" ls-files --others --exclude-standard --directory 2>/dev/null | tr '\n' ' ')"
[[ -z "$stray" ]] || out node "stray files" WARN "not in git: ${stray% }"

# ── the apps ─────────────────────────────────────────────────────────────────
APPS=()
# shellcheck source=/dev/null
source <(grep -E '^[[:space:]]*APPS=' "$ROOT/nodes/$NODE/node.conf")
for app in "${APPS[@]}"; do
  path=''
  for d in "$ROOT"/stacks/*/"$app"; do [[ -d "$d" ]] && path="$d"; done
  if [[ -z "$path" || ! -f "$path/docker-compose.yml" ]]; then out app "$app" SKIP "no compose file in this checkout"; continue; fi
  rows="$(sudo docker ps -a --filter "label=com.docker.compose.project.working_dir=$path" \
            --format '{{.Names}}|{{.State}}|{{.Status}}|{{.Image}}' 2>/dev/null || true)"
  if [[ -z "$rows" ]]; then out app "$app" SKIP "not running here"; continue; fi

  running=0; bad=''; starting=''; names=()
  while IFS='|' read -r name state status image; do
    case "$state" in
      running)
        running=$((running + 1)); names+=("$name")
        case "$status" in
          *'(unhealthy)'*) bad="$bad $name is unhealthy;" ;;
          *'(health: starting)'*) starting="$starting $name;" ;;
        esac ;;
      exited|created)
        case "$status" in 'Exited (0)'*|Created*) ;; *) bad="$bad $name ${status%% ago*};" ;; esac ;;
      *) bad="$bad $name is $state;" ;;
    esac
  done <<< "$rows"
  if (( running == 0 )); then
    # every app runs with restart: unless-stopped, so a container that is down and not restarting was stopped by hand
    out app "$app" SKIP "stopped by hand (start it with ./compose.sh $app start)"
    continue
  fi

  # the image each running container uses against the pin in git, for images git pins
  pins="$(sed -nE "s/^[[:space:]]*image:[[:space:]]*[\"']?([^\"' #]+).*/\1/p" "$path/docker-compose.yml" | grep -v '\$' || true)"
  while IFS='|' read -r name state status image; do
    [[ "$state" == running && -n "$pins" ]] || continue
    grep -qxF "$image" <<< "$pins" && continue
    while IFS= read -r pin; do
      [[ "$(repo_of "$pin")" == "$(repo_of "$image")" ]] || continue
      why="$(image_differs "$name" "$image" "$pin")" && bad="$bad $why;"
      break
    done <<< "$pins"
  done <<< "$rows"

  if [[ -n "$bad" ]]; then out app "$app" FAIL "${bad# }"
  elif [[ -n "$starting" ]]; then out app "$app" WARN "still starting:${starting%;}"
  else out app "$app" PASS "$running running, healthy where it has a check, on the pinned image"; fi

  sudo docker inspect --format '{{range $k, $v := .Config.Labels}}{{$k}}={{$v}}{{"\n"}}{{end}}' "${names[@]}" 2>/dev/null \
    | sed -nE 's/^traefik\.http\.routers\.[^.]+\.rule=//p' | grep -oE 'Host\(`[^`]+`\)' \
    | sed -E 's/^Host\(`([^`]+)`\)$/\1/' | sort -u | while IFS= read -r h; do printf '@@host|%s|%s\n' "$app" "$h"; done
done

# ── backups ──────────────────────────────────────────────────────────────────
timers="$(systemctl list-units --all --plain --no-legend 'purrbrews-backup@*.timer' 2>/dev/null | awk '{print $1}')"
[[ -n "$timers" ]] || out backup timer WARN "no purrbrews-backup timer on this node"
for t in $timers; do
  state="$(systemctl is-active "$t" 2>/dev/null)"
  if [[ "$state" == active ]]; then out backup "$t" PASS "on"
  else out backup "$t" FAIL "is ${state:-unknown}: sudo systemctl start $t"; fi
  svc="${t%.timer}.service"
  last="$(systemctl show "$t" -p LastTriggerUSec --value 2>/dev/null)"
  result="$(systemctl show "$svc" -p Result --value 2>/dev/null)"
  if [[ -z "$last" || "$last" == n/a ]]; then out backup "$svc" WARN "hasn't run yet"
  elif [[ "$result" == success ]]; then out backup "$svc" PASS "last run $last: success"
  else out backup "$svc" FAIL "last run $last: ${result:-unknown} (journalctl -u $svc)"; fi
done
dumps="$(sed -n 's/^DUMP_DIR=//p' "$ROOT/nodes/$NODE/.env.local" "$ROOT/stacks/fleet.env" 2>/dev/null | tail -n1 | tr -d "\"'")"
dumps="${dumps:-/srv/dumps}/$NODE"
if sudo test -d "$dumps"; then
  if [[ -n "$(sudo find "$dumps" -type f -mmin -1560 2>/dev/null | head -n1 || true)" ]]; then
    out backup "database dumps" PASS "one made in the last 26 hours"
  else
    out backup "database dumps" WARN "none in the last 26 hours in $dumps"
  fi
else
  out backup "database dumps" SKIP "no dump folder here (no databases)"
fi

# ── settings that differ from the fleet's ───────────────────────────────────
# A node's .env.local may set a fleet.env key for itself. An address set that way (CELLAR_LAN_IP, say)
# quietly points this node's rules and agents elsewhere, so each one is named. Only *_IP values are shown.
while IFS='=' read -r key want; do
  [[ "$key" =~ ^[A-Z][A-Z0-9_]*$ ]] || continue
  have="$(cat "$ROOT/.env" "$ROOT/nodes/$NODE/.env.local" 2>/dev/null | sed -n "s/^$key=//p" | tail -n1 | tr -d "\"'")"
  want="$(tr -d "\"'" <<< "$want")"
  [[ -n "$have" && "$have" != "$want" ]] || continue
  if [[ "$key" == *_IP ]]; then out settings "$key" WARN "this node says $have, fleet.env says $want"
  else out settings "$key" WARN "set differently from fleet.env on this node (.env or nodes/$NODE/.env.local)"; fi
done < <(grep -E '^[A-Z][A-Z0-9_]*=' "$ROOT/stacks/fleet.env" 2>/dev/null)

# ── firewall ─────────────────────────────────────────────────────────────────
fw="$(sudo ufw status 2>/dev/null | head -n1 || true)"
if [[ "$fw" == 'Status: active' ]]; then out firewall ufw PASS "active"
elif [[ -n "$fw" ]]; then out firewall ufw FAIL "$fw"
else out firewall ufw FAIL "ufw gave no status"; fi
# Rules no app asks for any more, by update-node.sh's own rule at the commit (its functions only, no main).
# A node that hasn't fetched the commit yet is judged at its own HEAD, and the line says so.
at="$SHA"; as_of=''
if [[ -n "$SHA" ]] && ! git -C "$ROOT" cat-file -e "$SHA^{commit}" 2>/dev/null; then
  at="$head"; as_of=" (as of $(short "$head"); this node hasn't fetched $(short "$SHA"))"
fi
if [[ -n "$at" ]] && git -C "$ROOT" cat-file -e "$at:scripts/update-node.sh" 2>/dev/null; then
  stale="$( (r="$ROOT"; n="$NODE"; c="$at"
             # shellcheck source=/dev/null
             source <(git -C "$r" show "$c:scripts/update-node.sh" | sed '$d')
             set +e; ROOT="$r"; NODE="$n"; trap - EXIT ERR HUP INT TERM
             stale_rules "$c") 2>/dev/null | grep -E '^[0-9]+ ' || true)"
  if [[ -z "$stale" ]]; then out firewall "old rules" PASS "none left$as_of"
  else out firewall "old rules" WARN "$(wc -l <<< "$stale" | tr -d ' ') no app asks for any more$as_of: update-fleet.sh --apply --prune-firewall removes them"; fi
elif [[ -n "$at" ]]; then
  out firewall "old rules" SKIP "update-node.sh isn't in this checkout at ${at:0:7}, so there is no rule to count them by"
fi
exit 0
