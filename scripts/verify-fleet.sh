#!/usr/bin/env bash
#
# verify-fleet.sh: checks every purrBrews node from the Mac, changing nothing, and opens a status page.
#
#   bash scripts/verify-fleet.sh                  every node that answers, against origin/main
#   bash scripts/verify-fleet.sh --to <commit|v…> against a commit or release tag
#   bash scripts/verify-fleet.sh --node grinder   one node
#   bash scripts/verify-fleet.sh --no-open        write the page but don't open it
#
# Asks for barista's sudo password once (docker and ufw need it), sends it over ssh stdin only, keeps it
# in memory. On each node scripts/verify-node.sh looks at: the checkout (on the commit, no edits to
# files in git, stray files), every app in node.conf (running, healthy, on the image git pins; one
# stopped by hand is skipped, not failed), the backup timers and the last nightly run, fresh database
# dumps, ufw and rules no app asks for, and settings a node sets differently from fleet.env. From the
# Mac it then opens every Traefik route of a running app: an answer, or a redirect to sign-in, passes.
# A node on an older commit passes when the newer commits change nothing it runs (commit_check below).
#
# Writes ~/Library/Logs/purrbrews/verify-<time>.html and .log (no secrets) and opens the page.
# Exit: 0 nothing failed (warnings allowed), 1 something failed, 2 no node answered.
# Addresses as in update-fleet.sh; override with PURRBREWS_NODES. Bash 3.2.

set -uo pipefail

SSH_USER="${PURRBREWS_SSH_USER:-barista}"
NODES="${PURRBREWS_NODES:-cellar=192.168.1.12 percolator=192.168.1.11 grinder=192.168.1.14 mochaPot=192.168.1.13 sieve=192.168.1.10}"
LOG_DIR="${PURRBREWS_LOG_DIR:-$HOME/Library/Logs/purrbrews}"
SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=30"
HERE="$(cd "$(dirname "$0")" && pwd)"
NODE_SCRIPT="$HERE/verify-node.sh"

REF=''; ONLY_NODE=''; OPEN=1
die() { printf '\nSTOPPED: %s\n' "$*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --to) REF="${2:-}"; shift ;;
    --node) ONLY_NODE="${2:-}"; shift ;;
    --no-open) OPEN=0 ;;
    -h|--help) sed -n '3,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
  shift
done
[ -f "$NODE_SCRIPT" ] || die "$NODE_SCRIPT is missing"
if [ -n "$ONLY_NODE" ]; then
  case " $NODES " in *" $ONLY_NODE="*) ;; *) die "no node called '$ONLY_NODE' (nodes: $NODES)" ;; esac
fi

# The commit to compare with: the one given, or GitHub's main as this checkout last fetched it.
if [ -n "$REF" ]; then TO="$(git -C "$HERE/.." rev-parse "$REF^{commit}" 2>/dev/null)" || die "this checkout doesn't know $REF: git fetch --tags"
else
  git -C "$HERE/.." fetch -q origin main 2>/dev/null || true
  TO="$(git -C "$HERE/.." rev-parse origin/main 2>/dev/null)" || die "couldn't read origin/main here"
fi

# commit_check <node> <commit>: the line for a node on another commit than $TO, judged here because the
# node may not have fetched $TO yet. Every node runs what is under stacks/, its own nodes/<node>/ and
# scripts/update-node.sh, so a change there means it is really behind: FAIL. Markdown, docs/, tests/,
# .github/ and the verify scripts (verify-node.sh is streamed from this Mac, never run from the node's
# checkout) change nothing a node runs: PASS, with a note. Anything else (the Mac's own scripts,
# fleet.json, another node's folder): WARN, since update-fleet.sh would still move the node.
commit_check() {
  local node="$1" at="$2" s t files f uses='' other='' n
  s="$(printf '%s' "$at" | cut -c1-7)"; t="$(printf '%s' "$TO" | cut -c1-7)"
  if ! git -C "$HERE/.." cat-file -e "$at^{commit}" 2>/dev/null; then
    printf '%s|node|commit|FAIL|on %s, which this checkout does not have (git fetch, or it is not on GitHub)\n' "$node" "$s"
    return
  fi
  if ! git -C "$HERE/.." merge-base --is-ancestor "$at" "$TO" 2>/dev/null; then
    printf '%s|node|commit|FAIL|on %s, which %s does not contain: the node is ahead of it or on another branch\n' "$node" "$s" "$t"
    return
  fi
  files="$(git -C "$HERE/.." diff --name-only "$at" "$TO" 2>/dev/null)"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "$f" in
      *.md|docs/*|tests/*|.github/*|scripts/verify-fleet.sh|scripts/verify-node.sh) ;;
      stacks/*|"nodes/$node/"*|scripts/update-node.sh) uses="$uses $f" ;;
      *) other="$other $f" ;;
    esac
  done <<EOF_FILES
$files
EOF_FILES
  n="$(git -C "$HERE/.." rev-list --count "$at..$TO" 2>/dev/null)"
  if [ -n "$uses" ]; then
    printf '%s|node|commit|FAIL|on %s, not %s, which changes what this node runs (%s): update-fleet.sh has not finished here\n' \
      "$node" "$s" "$t" "$(few $uses)"
  elif [ -n "$other" ]; then
    printf '%s|node|commit|WARN|on %s, %s commit(s) behind %s, which change nothing under stacks/ or this node'"'"'s folder (%s): update-fleet.sh brings it up to date\n' \
      "$node" "$s" "$n" "$t" "$(few $other)"
  else
    printf '%s|node|commit|PASS|on %s; %s is %s commit(s) ahead, only in files no node runs (%s)\n' \
      "$node" "$s" "$t" "$n" "$(few $files)"
  fi
}
few() { if [ $# -gt 3 ]; then printf '%s %s %s and %s more' "$1" "$2" "$3" "$(($# - 3))"; else printf '%s' "$*"; fi; }

mkdir -p "$LOG_DIR" || die "can't make $LOG_DIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$LOG_DIR/verify-$STAMP.log"; HTML="$LOG_DIR/verify-$STAMP.html"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/purrbrews-verify.XXXXXX")"
trap 'rm -rf "$TMP"; unset PW' EXIT
exec 3>&1
exec > >(tee -a "$LOG") 2>&1

# What runs on a node: bash -s reads its script from stdin, so each read line comes just before the
# value it reads (as update-fleet.sh does); the rest is in braces, so bash has read it all before
# anything runs.
read -r -d '' BOOT <<'NODE_BOOT'
{
export PURRBREWS_SUDO_PW
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT
printf '#!/bin/sh\nprintf "%%s\\n" "$PURRBREWS_SUDO_PW"\n' > "$d/askpass"
printf '#!/bin/sh\nexec /usr/bin/sudo -A "$@"\n' > "$d/sudo"
chmod 700 "$d/askpass" "$d/sudo"
export SUDO_ASKPASS="$d/askpass" PATH="$d:$PATH"
sudo -k
sudo true 2>/dev/null || { echo '@@check|node|sudo|FAIL|sudo did not take the password'; exit 0; }
printf '%s' "$VERIFY_B64" | base64 -d > "$d/verify-node.sh"
bash "$d/verify-node.sh" "$1" < /dev/null
}
NODE_BOOT

echo "purrBrews verify, $(date '+%Y-%m-%d %H:%M'), against ${TO:0:7}${REF:+ ($REF)}"
printf 'barista sudo password (used on every node; not stored): ' >&3
stty -echo 2>/dev/null; IFS= read -r PW; stty echo 2>/dev/null; echo >&3
B64="$(base64 < "$NODE_SCRIPT" | tr -d '\n')"

# ── the nodes ────────────────────────────────────────────────────────────────
CHECKED=''
for pair in $NODES; do
  node="${pair%%=*}"; host="${pair#*=}"
  [ -z "$ONLY_NODE" ] || [ "$node" = "$ONLY_NODE" ] || continue
  if ! ssh $SSH_OPTS -o ConnectTimeout=5 "$SSH_USER@$host" true < /dev/null > /dev/null 2>&1; then
    echo "skipped: $node ($host) doesn't answer over ssh"
    printf '%s|node|reachable|SKIP|%s does not answer over ssh\n' "$node" "$host" >> "$TMP/results"
    continue
  fi
  { printf '%s\n' 'IFS= read -r PURRBREWS_SUDO_PW' "$PW" 'IFS= read -r VERIFY_B64' "$B64" "$BOOT"; } | ssh $SSH_OPTS "$SSH_USER@$host" "bash -s -- $TO" 2>/dev/null \
    | tr -d '\r' > "$TMP/$node.raw"
  if ! grep -q '^@@check|' "$TMP/$node.raw"; then
    printf '%s|node|report|FAIL|no report came back from %s\n' "$node" "$host" >> "$TMP/results"
    continue
  fi
  behind="$(sed -n 's/^@@behind|//p' "$TMP/$node.raw" | head -n1)"
  [ -z "$behind" ] || commit_check "$node" "$behind" >> "$TMP/results"   # first, where the node's own line would be
  sed -n 's/^@@check|//p' "$TMP/$node.raw" | sed "s/^/$node|/" >> "$TMP/results"
  sed -n 's/^@@host|//p' "$TMP/$node.raw" | sed "s/^/$node|/" >> "$TMP/hosts"
  CHECKED="$CHECKED $node"
done
unset PW
[ -n "$CHECKED" ] || { echo; echo "No node answered."; exit 2; }

# ── the routes, from the Mac ─────────────────────────────────────────────────
if [ -f "$TMP/hosts" ]; then
  sort -u "$TMP/hosts" | while IFS='|' read -r node app h; do
    res="$(curl -sS -o /dev/null -m 10 -w '%{http_code} %{redirect_url}' "https://$h/" 2>/dev/null)"
    code="${res%% *}"; to="${res#* }"; to="${to#https://}"; to="${to%%/*}"
    case "$code" in
      2??) printf '%s|route|%s|PASS|%s answers (%s)\n' "$node" "$app" "$h" "$code" ;;
      30?) case "$to" in
             auth.*|*authelia*) printf '%s|route|%s|PASS|%s sends you to sign in\n' "$node" "$app" "$h" ;;
             *) printf '%s|route|%s|PASS|%s redirects to %s\n' "$node" "$app" "$h" "${to:-?}" ;;
           esac ;;
      401|403) printf '%s|route|%s|PASS|%s asks you to sign in (%s)\n' "$node" "$app" "$h" "$code" ;;
      000|'') printf '%s|route|%s|FAIL|%s does not answer from this Mac\n' "$node" "$app" "$h" ;;
      *) printf '%s|route|%s|FAIL|%s answers %s\n' "$node" "$app" "$h" "$code" ;;
    esac
  done >> "$TMP/results"
fi

# ── the report ───────────────────────────────────────────────────────────────
FAILS="$(awk -F'|' '$4=="FAIL"' "$TMP/results" | wc -l | tr -d ' ')"
WARNS="$(awk -F'|' '$4=="WARN"' "$TMP/results" | wc -l | tr -d ' ')"
PASSES="$(awk -F'|' '$4=="PASS"' "$TMP/results" | wc -l | tr -d ' ')"
SKIPS="$(awk -F'|' '$4=="SKIP"' "$TMP/results" | wc -l | tr -d ' ')"

for pair in $NODES; do
  node="${pair%%=*}"
  grep -q "^$node|" "$TMP/results" || continue
  printf '\n── %s\n' "$node"
  awk -F'|' -v n="$node" '$1==n { printf "  %-4s  %-8s %-22s %s\n", $4, $2, $3, $5 }' "$TMP/results"
done
echo
if [ "$FAILS" -eq 0 ]; then VERDICT="All good"; else VERDICT="$FAILS to fix"; fi
echo "$VERDICT: $PASSES passed, $FAILS failed, $WARNS to look at, $SKIPS skipped."

esc() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }
{
  cat <<'HEAD'
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>purrBrews health</title>
<style>
:root{--bg:#f6efe4;--card:#fffaf2;--ink:#2b211b;--muted:#7a6a5d;--line:#e6d9c6;--pass:#2f7d4f;--fail:#b3372e;--warn:#b07414;--skip:#8a8178}
@media (prefers-color-scheme:dark){:root{--bg:#1d1814;--card:#28211b;--ink:#f3e9dc;--muted:#b3a291;--line:#3b3129;--pass:#5bbf83;--fail:#ef6b5f;--warn:#e0a84a;--skip:#9c9288}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
main{max-width:1100px;margin:0 auto;padding:32px 20px 48px}
header{display:flex;flex-wrap:wrap;align-items:baseline;gap:12px 24px;margin-bottom:8px}
h1{margin:0;font-size:28px;letter-spacing:-.01em}.sub{color:var(--muted)}
.verdict{display:flex;flex-wrap:wrap;gap:10px;margin:18px 0 28px}
.big{font-size:22px;font-weight:650;padding:10px 16px;border-radius:12px;background:var(--card);border:1px solid var(--line)}
.big.ok{color:var(--pass)}.big.bad{color:var(--fail)}
.pill{padding:6px 12px;border-radius:999px;background:var(--card);border:1px solid var(--line);font-weight:600}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(330px,1fr));gap:16px}
.card{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:16px 16px 10px}
.card h2{margin:0 0 4px;font-size:18px;display:flex;justify-content:space-between;align-items:center}
.card .tally{font-size:13px;color:var(--muted);margin-bottom:10px}
.area{font-size:12px;text-transform:uppercase;letter-spacing:.06em;color:var(--muted);margin:12px 0 4px}
.row{display:grid;grid-template-columns:54px 1fr;gap:8px;padding:6px 0;border-top:1px solid var(--line)}
.row:first-of-type{border-top:0}
.tag{font-size:11px;font-weight:700;text-align:center;border-radius:6px;padding:2px 0;color:#fff;height:fit-content}
.PASS{background:var(--pass)}.FAIL{background:var(--fail)}.WARN{background:var(--warn)}.SKIP{background:var(--skip)}
.item{font-weight:600}.why{color:var(--muted);font-size:13px;word-break:break-word}
.dot{width:12px;height:12px;border-radius:50%}
footer{margin-top:28px;color:var(--muted);font-size:13px}
</style></head><body><main>
HEAD
  printf '<header><h1>&#9749; purrBrews health</h1><span class="sub">%s &middot; against %s%s</span></header>\n' \
    "$(date '+%d %b %Y, %H:%M')" "${TO:0:7}" "$(printf '%s' "${REF:+ ($REF)}" | esc)"
  if [ "$FAILS" -eq 0 ]; then cls=ok; else cls=bad; fi
  printf '<div class="verdict"><span class="big %s">%s</span><span class="pill" style="color:var(--pass)">%s passed</span><span class="pill" style="color:var(--fail)">%s failed</span><span class="pill" style="color:var(--warn)">%s to look at</span><span class="pill" style="color:var(--skip)">%s skipped</span></div>\n' \
    "$cls" "$VERDICT" "$PASSES" "$FAILS" "$WARNS" "$SKIPS"
  echo '<div class="grid">'
  for pair in $NODES; do
    node="${pair%%=*}"
    grep -q "^$node|" "$TMP/results" || continue
    nf="$(awk -F'|' -v n="$node" '$1==n && $4=="FAIL"' "$TMP/results" | wc -l | tr -d ' ')"
    nw="$(awk -F'|' -v n="$node" '$1==n && $4=="WARN"' "$TMP/results" | wc -l | tr -d ' ')"
    np="$(awk -F'|' -v n="$node" '$1==n && $4=="PASS"' "$TMP/results" | wc -l | tr -d ' ')"
    if [ "$nf" -gt 0 ]; then dot=var\(--fail\); elif [ "$nw" -gt 0 ]; then dot=var\(--warn\); else dot=var\(--pass\); fi
    printf '<section class="card"><h2>%s<span class="dot" style="background:%s"></span></h2><div class="tally">%s passed, %s failed, %s to look at</div>\n' \
      "$(printf '%s' "$node" | esc)" "$dot" "$np" "$nf" "$nw"
    last=''
    awk -F'|' -v n="$node" '$1==n' "$TMP/results" | while IFS='|' read -r _ area item status why; do
      if [ "$area" != "$last" ]; then printf '<div class="area">%s</div>\n' "$(printf '%s' "$area" | esc)"; last="$area"; fi
      printf '<div class="row"><span class="tag %s">%s</span><div><div class="item">%s</div><div class="why">%s</div></div></div>\n' \
        "$status" "$status" "$(printf '%s' "$item" | esc)" "$(printf '%s' "$why" | esc)"
    done
    echo '</section>'
  done
  echo '</div>'
  printf '<footer>Made by scripts/verify-fleet.sh, which changes nothing on the nodes. Log: %s</footer>\n' "$(printf '%s' "$LOG" | esc)"
  echo '</main></body></html>'
} > "$HTML"
echo "page: $HTML"
if [ "$OPEN" -eq 1 ] && [ "$(uname)" = Darwin ]; then open "$HTML"; fi

[ "$FAILS" -eq 0 ]
