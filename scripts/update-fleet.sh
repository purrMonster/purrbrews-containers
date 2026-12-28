#!/usr/bin/env bash
#
# update-fleet.sh: every pending fleet change, on every node, in one go, from the Mac (americano).
# On each node it runs scripts/update-node.sh from the commit being deployed; that script's header says
# what an update does there (only running apps the commit changes, a database dump first, health checks).
#
#   ./update-fleet.sh                        dry run: what each node would change. Changes nothing
#   ./update-fleet.sh --apply                update the nodes, one by one, stopping at the first failure.
#                                            Where a step by hand is due (an app's check prints it), it
#                                            pauses: do the step, type done, and it checks it on the node
#                                            before it carries on (or type skip to leave that app for later)
#   ./update-fleet.sh --node cellar          only that node (with or without --apply)
#   ./update-fleet.sh --only komodo,scrutiny only those apps
#   ./update-fleet.sh --to <commit or tag>   a reviewed commit or a release tag (v1.0.0), instead of
#                                            main as it is now; every node goes to the same commit
#   ./update-fleet.sh --prune-firewall       with --apply: also delete firewall rules no app asks for now
#   ./update-fleet.sh --during-backups       with --apply, one-off: run inside 01:00-05:00 anyway; each node
#                                            waits for a running nightly backup and pauses its timers
# Values one node makes and another needs (Komodo's, Paperless's, Immich's and tabbyTally's sign-in secrets, the Gatus
# backup token, luwak's key) are carried across at the end of the run over SSH: never shown, logged or written to the Mac.
#   ./update-fleet.sh --back --node grinder  that node's updated apps back on the commit before the update
#
# Node order, one at a time:
#   1. cellar      the recovery node (backups, restore test, Komodo, Home Assistant); nothing else signs
#                  in through it, and its firewall goes first for Komodo's lockdown. Komodo's sign-in
#                  needs a secret percolator makes, so Komodo waits: at the end you're offered to paste
#                  it on cellar and finish Komodo there
#   2. percolator  LLDAP and Authelia, which the other nodes' apps sign in through. Authelia waits
#                  until korat (its LLDAP account) and the bot groups exist: the run pauses for that
#   3. grinder     its apps sign in through percolator (OpenCloud's bot group comes from it)
#   4. mochaPot    when it answers (it isn't built yet)
#   5. sieve       the only DNS, last, so a failure anywhere else never leaves the house without it
# americano's own bootstrap server isn't part of this; it is set up on its own.
#
# You type barista's sudo password once. It goes to each node on SSH's stdin, never on a command line,
# into the log or onto a disk; the node hands it to sudo through a helper that lives in a temporary
# folder for that one run. Settings a node has to ask for (a secret pasted from another node) are
# answered in ./setup-secrets.sh over `ssh -t`, when you say so; that session isn't logged.
#
# Log: ~/Library/Logs/purrbrews/update-<time>.log (no secrets in it).
# Addresses default to the LAN plan; override as PURRBREWS_NODES="cellar=100.64.0.12 ...". Bash 3.2.

set -uo pipefail

SSH_USER="${PURRBREWS_SSH_USER:-barista}"
NODES="${PURRBREWS_NODES:-cellar=192.168.1.12 percolator=192.168.1.11 grinder=192.168.1.14 mochaPot=192.168.1.13 sieve=192.168.1.10}"
LOG_DIR="${PURRBREWS_LOG_DIR:-$HOME/Library/Logs/purrbrews}"
SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=30"

APPLY=0; BACK=0; PRUNE=''; DURING=''; ONLY_NODE=''; ONLY_APPS=''; TO=''
usage() { sed -n '3,41p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }
die() { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }
matches() { [[ "$1" =~ $2 ]]; }   # matches <text> <extended regex>

while [ $# -gt 0 ]; do
  case "$1" in
    --apply) APPLY=1 ;;
    --back) BACK=1 ;;
    --prune-firewall) PRUNE=--prune-firewall ;;
    --during-backups) DURING=--during-backups ;;
    --node) ONLY_NODE="${2:-}"; shift ;;
    --only) ONLY_APPS="$(printf '%s' "${2:-}" | tr ',' ' ')"; shift ;;
    --to) TO="${2:-}"; shift ;;
    -h|--help) usage 0 ;;
    *) printf 'unknown option: %s\n\n' "$1" >&2; usage 1 ;;
  esac
  shift
done

REF="$TO"; TO=''
[ -z "$REF" ] || matches "$REF" '^([0-9a-f]{40}|v[0-9][A-Za-z0-9._-]*)$' \
  || die "--to takes a full 40-character commit or a release tag like v1.0.0."
for a in $ONLY_APPS; do matches "$a" '^[a-z0-9-]+$' || die "not an app name: $a"; done
if [ -n "$ONLY_NODE" ]; then
  case " $NODES " in *" $ONLY_NODE="*) ;; *) die "no node called '$ONLY_NODE' (nodes: $NODES)" ;; esac
fi
[ $BACK -eq 0 ] || [ -n "$ONLY_NODE" ] || die "--back goes one node at a time: add --node <name>."
[ $BACK -eq 0 ] || [ $APPLY -eq 0 ] || die "--back and --apply don't go together."
[ -n "$PRUNE" ] && [ $APPLY -eq 0 ] && die "--prune-firewall only does something with --apply."
[ -n "$DURING" ] && [ $APPLY -eq 0 ] && die "--during-backups only does something with --apply."

mkdir -p "$LOG_DIR" || die "can't make $LOG_DIR"
LOG="$LOG_DIR/update-$(date +%Y%m%d-%H%M%S).log"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/purrbrews-update.XXXXXX")"
exec 3>&1 4>&2                      # the terminal, for ssh -t sessions, which aren't logged
exec > >(tee -a "$LOG") 2>&1
trap 'rm -rf "$TMP"; unset PW' EXIT

# What runs on a node. Line 1 reads the password line that follows it in the same stream; the rest is in
# braces, so bash has read all of it before anything runs. The node's own git gives the script, and only
# from a commit that is on main.
read -r -d '' BOOT <<'NODE_BOOT'
IFS= read -r PURRBREWS_SUDO_PW
IFS= read -r PURRBREWS_RELAY_VALUE
{
set -uo pipefail
export PURRBREWS_SUDO_PW
export PURRBREWS_RELAY_VALUE
r=/opt/purrbrews
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT
printf '#!/bin/sh\nprintf "%%s\\n" "$PURRBREWS_SUDO_PW"\n' > "$d/askpass"
printf '#!/bin/sh\nexec /usr/bin/sudo -A "$@"\n' > "$d/sudo"
chmod 700 "$d/askpass" "$d/sudo"
export SUDO_ASKPASS="$d/askpass" PATH="$d:$PATH"
sudo -k
sudo true 2>/dev/null || { echo '@@result sudo-failed'; exit 3; }
mode="$1"; sha="$2"; shift 2
git -C "$r" fetch -q --tags origin || { echo "couldn't fetch from GitHub"; echo '@@result refused'; exit 3; }
git -C "$r" merge-base --is-ancestor "$sha" origin/main 2>/dev/null || git -C "$r" tag --points-at "$sha" | grep -q '^v' \
  || { echo "$sha is neither on this node's origin/main nor a release tag"; echo '@@result refused'; exit 3; }
git -C "$r" show "$sha:scripts/update-node.sh" > "$d/update-node.sh" 2>/dev/null \
  || { echo "$sha has no scripts/update-node.sh; merge its pull request first"; echo '@@result refused'; exit 3; }
case "$mode" in
  relay-list) bash "$d/update-node.sh" relay-list "$sha" < /dev/null ;;
  back|relay-*) PURRBREWS_RELAY_VALUE="$PURRBREWS_RELAY_VALUE" bash "$d/update-node.sh" "$mode" "$@" < /dev/null ;;
  *) bash "$d/update-node.sh" "$mode" "$sha" "$@" < /dev/null ;;
esac
}
NODE_BOOT

reachable() { ssh $SSH_OPTS -o ConnectTimeout=5 "$SSH_USER@$1" true < /dev/null > /dev/null 2>&1; }

run_node() {  # run_node <node> <host> <mode> [args...]: output to the screen, the log and $TMP/<node>.out
  local node="$1" host="$2" mode="$3"; shift 3
  boot_stream '' | ssh $SSH_OPTS "$SSH_USER@$host" "bash -s -- $mode $TO $*" 2>&1 | tee "$TMP/$node.out"
  return "${PIPESTATUS[1]}"
}

# The boot text with the password, and a relayed value (or an empty line), each read by its own line.
boot_stream() {
  printf '%s\n' "IFS= read -r PURRBREWS_SUDO_PW"; printf '%s\n' "$PW"
  printf '%s\n' "IFS= read -r PURRBREWS_RELAY_VALUE"; printf '%s\n' "$1"
  printf '%s\n' "${BOOT#*$'\n'*$'\n'}"
}

# run_quiet <host> [value] <mode> [args...]: like run_node, but its output stays in memory: what
# relay-get prints is a secret. Prints only the @@ lines.
run_quiet() {
  local host="$1" value="$2" mode="$3"; shift 3
  boot_stream "$value" | ssh $SSH_OPTS "$SSH_USER@$host" "bash -s -- $mode $TO $*" 2>/dev/null | tr -d '\r' | grep '^@@' || true
}

host_of() { printf '%s\n' $NODES | sed -n "s/^$1=//p"; }

# relay_pass <plan|apply>: every value a node needs from another, carried over where it differs.
relay_pass() {
  local how="$1" pair node host line app key snode sapp skey shost want have answer out
  echo; echo "────────── values carried between nodes"
  for pair in $UP; do
    node="${pair%%=*}"; host="${pair#*=}"
    while read -r line; do
      case "$line" in "@@relay "*) ;; *) continue ;; esac
      set -- $line
      app="$2"; key="$3"; snode="$4"; sapp="$5"; skey="$6"
      shost="$(host_of "$snode")"
      case " $UP " in *" $snode=$shost "*) ;; *) echo "  $node $app $key: $snode isn't reachable, left as it is"; continue ;; esac
      want="$(run_quiet "$shost" '' relay-get "$sapp" "$skey" | sed -n 's/^@@value //p')"
      have="$(run_quiet "$host" '' relay-get "$app" "$key" | sed -n 's/^@@value //p')"
      if { [ -z "$want" ] || [ "$want" = "-" ]; } && [ "$how" = plan ]; then
        echo "  $node $app $key: $snode makes it during the update ($sapp $skey), then it's carried over"
      elif [ -z "$want" ] || [ "$want" = "-" ]; then
        echo "  $node $app $key: $snode hasn't made it yet ($sapp $skey); it's carried on the next run"
      elif [ "$want" = "$have" ]; then
        echo "  $node $app $key: already the same as on $snode"
      elif [ "$how" = plan ]; then
        echo "  $node $app $key: would be carried over from $snode $sapp, and $app restarted if it runs"
      else
        out="$(run_quiet "$host" "$want" relay-set "$app" "$key")"
        case "$out" in
          *"@@relayed $app $key"*) echo "  $node $app $key: carried over from $snode, $app restarted if it runs" ;;
          *) echo "  $node $app $key: carrying it over FAILED; run again"; RELAY_FAILED=1 ;;
        esac
      fi
      unset want have
    done <<EOF_RELAY
$(run_quiet "$host" '' relay-list)
EOF_RELAY
  done
}

# timers_back <node> <host>: after a run that ended without a word, is the nightly backup timer on?
# Read-only; prints the command to start it if it isn't.
timers_back() {
  local state
  state="$(ssh $SSH_OPTS "$SSH_USER@$2" "systemctl is-active 'purrbrews-backup@$1.timer'" < /dev/null 2>/dev/null | tail -n1)"
  case "$state" in
    active) echo "  $1's backup timer is on." ;;
    '') echo "  couldn't check $1's backup timer: ssh $SSH_USER@$2 systemctl is-active purrbrews-backup@$1.timer" ;;
    *) echo "  $1's backup timer is $state. Start it: ssh -t $SSH_USER@$2 sudo systemctl start purrbrews-backup@$1.timer" ;;
  esac
}

result_of() { sed -n 's/^@@result //p' "$TMP/$1.out" | tail -n1 | tr -d '\r'; }
held_of() { sed -n 's/^@@held //p' "$TMP/$1.out" | tr -d '\r' | sort -u | tr '\n' ' ' | sed 's/ $//'; }

offer_setup() {  # offer_setup <node> <host>: answer what the node waits for in ./setup-secrets.sh over ssh -t
  local node="$1" host="$2" pending answer
  pending="$(sed -n 's/^@@pending //p' "$TMP/$node.out" | tr -d '\r')"
  [ -n "$pending" ] && [ -t 0 ] || return 0
  echo "$node waits for input:"; printf '%s\n' "$pending" | sed 's/^/  - /'
  echo "(Each question above says where its value comes from. If that's a node not updated yet, answer n:"
  echo " the app that needs it waits, and you're asked again at the end.)"
  printf 'Open ./setup-secrets.sh on %s now? [y/N] ' "$node" >&3
  read -r answer
  [ "$answer" = y ] || [ "$answer" = Y ] || return 0
  echo "(interactive session on $node, not logged)"
  ssh -t -o ConnectTimeout=10 "$SSH_USER@$host" \
    "cd /opt/purrbrews && git fetch -q --tags origin && { git merge-base --is-ancestor $TO origin/main || git tag --points-at $TO | grep -q '^v'; } && bash <(git show $TO:scripts/update-node.sh) setup $TO" >&3 2>&4
}

# pause_for_held <node> <host>: a step by hand is due (the node printed it). Wait for it, check it on the
# node by updating just those apps again (their checks run again), and carry on once they pass; or skip.
pause_for_held() {
  local node="$1" host="$2" apps answer
  [ -t 0 ] || return 0
  while [ "$(result_of "$node")" = held ]; do
    apps="$(held_of "$node")"
    [ -n "$apps" ] || return 0
    echo
    echo "PAUSED on $node: $apps wait(s) for the step(s) printed above."
    offer_setup "$node" "$host"
    printf 'Type done once the steps are done (it checks them, then carries on), or skip to leave %s for later: ' "$apps" >&3
    read -r answer
    case "$answer" in
      done) run_node "$node" "$host" apply $PRUNE $DURING $apps ;;
      *) echo "left for later: $apps"; return 0 ;;
    esac
  done
}

# rerun_line: this run as an --apply, with every flag it was given, so a rerun after 01:00 still
# carries --during-backups and a pruning run still prunes
rerun_line() {
  printf '%s --apply%s%s%s%s --to %s' "$0" "${PRUNE:+ $PRUNE}" "${DURING:+ $DURING}" \
    "${ONLY_NODE:+ --node $ONLY_NODE}" "${ONLY_APPS:+ --only $(printf '%s' "$ONLY_APPS" | tr ' ' ',')}" "${REF:-$TO}"
}

# ── start ───────────────────────────────────────────────────────────────────
echo "purrBrews update, $(date '+%Y-%m-%d %H:%M'), log: $LOG"
[ $APPLY -eq 1 ] && echo "mode: APPLY${ONLY_NODE:+, node $ONLY_NODE}${ONLY_APPS:+, apps $ONLY_APPS}${PRUNE:+, deleting stale firewall rules}"
[ $BACK -eq 1 ] && echo "mode: BACK, node $ONLY_NODE"
[ $APPLY -eq 0 ] && [ $BACK -eq 0 ] && echo "mode: dry run (nothing changes)"

printf 'barista sudo password (used on every node; not stored): ' >&3
stty -echo 2>/dev/null; IFS= read -r PW; stty echo 2>/dev/null; echo >&3

UP=''
for pair in $NODES; do
  node="${pair%%=*}"; host="${pair#*=}"
  [ -z "$ONLY_NODE" ] || [ "$node" = "$ONLY_NODE" ] || continue
  if reachable "$host"; then UP="$UP $pair"; else echo "skipped: $node ($host) doesn't answer over SSH"; fi
done
[ -n "$UP" ] || die "no node answered."

# One commit for the whole run, as the first node sees it: GitHub's main now, or the commit or tag given.
first="${UP# }"; first="${first%% *}"; first="${first#*=}"
TO="$(ssh $SSH_OPTS "$SSH_USER@$first" "git -C /opt/purrbrews fetch -q --tags origin && git -C /opt/purrbrews rev-parse '${REF:-origin/main}^{commit}'" < /dev/null 2>/dev/null | tail -n1)"
matches "$TO" '^[0-9a-f]{40}$' || die "couldn't find ${REF:-main} on $first."
echo "commit: $TO${REF:+ ($REF)}"

# ── back ────────────────────────────────────────────────────────────────────
if [ $BACK -eq 1 ]; then
  pair="${UP# }"; host="${pair#*=}"
  printf 'Put %s'"'"'s updated apps back on the commit before the update? Type yes: ' "$ONLY_NODE" >&3
  read -r answer; [ "$answer" = yes ] || die "you didn't type yes; nothing changed."
  run_node "$ONLY_NODE" "$host" back
  exit $?
fi

# ── plan ────────────────────────────────────────────────────────────────────
for pair in $UP; do
  node="${pair%%=*}"; host="${pair#*=}"
  printf '\n────────── %s (%s): plan\n' "$node" "$host"
  run_node "$node" "$host" plan $ONLY_APPS
  case "$(result_of "$node")" in
    planned) ;;
    sudo-failed) die "sudo didn't take the password on $node. Nothing changed anywhere." ;;
    *) die "$node couldn't make a plan (above). Nothing changed anywhere." ;;
  esac
done

if [ $APPLY -eq 0 ]; then
  relay_pass plan
  echo
  echo "Dry run done; nothing changed. To update, the same command with --apply:"
  echo "  $(rerun_line)"
  exit 0
fi

echo
printf 'Update these nodes in this order:%s? Type yes: ' "$(for p in $UP; do printf ' %s' "${p%%=*}"; done)" >&3
read -r answer; [ "$answer" = yes ] || die "you didn't type yes; nothing changed."

# ── apply ───────────────────────────────────────────────────────────────────
HELD=''
for pair in $UP; do
  node="${pair%%=*}"; host="${pair#*=}"
  printf '\n────────── %s (%s): update\n' "$node" "$host"
  offer_setup "$node" "$host"
  run_node "$node" "$host" apply $PRUNE $DURING $ONLY_APPS
  pause_for_held "$node" "$host"
  case "$(result_of "$node")" in
    done|partial) ;;
    held) HELD="$HELD $node:$(held_of "$node" | tr ' ' ',')" ;;
    *)
      echo
      if [ -z "$(result_of "$node")" ]; then
        echo "$node sent back no result, so the connection probably dropped mid-run."
        timers_back "$node" "$host"
      fi
      echo "STOPPED on $node. The nodes after it weren't touched."
      echo "  carry on after fixing it:  $(rerun_line)"
      echo "  or put $node back:         $0 --back --node $node"
      echo "  log: $LOG"
      exit 1 ;;
  esac
done

RELAY_FAILED=0
relay_pass apply
[ "$RELAY_FAILED" -eq 0 ] || echo "Some values weren't carried over (above); the rest of the run is done."

# Held apps waiting for a pasted value (Komodo's secret from percolator): offered once more, now that
# the nodes before have run.
if [ -n "$HELD" ] && [ -t 0 ]; then
  for h in $HELD; do
    node="${h%%:*}"; apps="$(printf '%s' "${h#*:}" | tr ',' ' ')"
    host="$(printf '%s\n' $NODES | sed -n "s/^$node=//p")"
    run_node "$node" "$host" plan $apps > /dev/null
    grep -q '^@@pending ' "$TMP/$node.out" || continue
    echo; echo "Back to $node for $apps, now that the nodes it needed have run."
    offer_setup "$node" "$host"
    run_node "$node" "$host" apply $DURING $apps
    pause_for_held "$node" "$host"
    [ "$(result_of "$node")" = held ] || HELD="$(printf '%s\n' $HELD | grep -v "^$node:" | tr '\n' ' ')"
  done
fi

echo
echo "All nodes done (commit ${TO:0:7})."
if [ -n "$(printf '%s' "$HELD" | tr -d ' ')" ]; then
  echo "Held for later (they wait for input):"
  for h in $HELD; do echo "  ${h%%:*}: ${h#*:}   finish with: $0 --apply --node ${h%%:*} --only ${h#*:} --to $TO"; done
fi
grep -h '^@@verify-failed' "$TMP"/*.out > /dev/null 2>&1 \
  && echo "A check after the update failed (marked above with what to do); nothing was undone for it."
grep -h '^@@stale-firewall' "$TMP"/*.out > /dev/null 2>&1 && [ -z "$PRUNE" ] \
  && echo "Some firewall rules no app asks for are still in place (listed per node above); --prune-firewall removes them."
echo "log: $LOG"
