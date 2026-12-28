# shellcheck shell=bash
# shellcheck disable=SC2034,SC2016  # SECRETS_FAILED is read by setup.sh; the $ in the grep patterns is literal
#
# secrets.sh: sourced by setup.sh. Reads each app's <app>/secrets.conf and
# fills in <app>/secrets.env.local (mode 600, gitignored) on the node.
#
# secrets.conf is one line per key:
#
#   KEY  hex <chars> [prefix]      random hex. The default for anything that
#                                  might end up in a URL or an auth header:
#                                  base64's + / = broke Mealie's OIDC login once
#   KEY  base64 <bytes> [prefix]   only where the app insists (Laravel's APP_KEY)
#   KEY  value [literal]           a fixed default (a username, a db name)
#   KEY  prompt [optional] <text>  asked for, input hidden. Blank keeps
#                                  REPLACE_ME (or empty, if optional) and it's
#                                  asked again next run
#   KEY  copy <app> <KEY>          taken from another app on this node, once
#   KEY  mirror <app> <KEY>        same, but re-copied on every run
#   KEY  hash <pbkdf2|argon2|bcrypt> [<app>:]<KEY>
#                                  hash of another value, made with the app's
#                                  own image so the format is what it expects.
#                                  Remade when that value was made or changed
#                                  in the same run, so the two can't drift. The
#                                  value must be made on this node: an <app>
#                                  that runs elsewhere gets a different random
#                                  value there (Paperless's login, 2026-12-27);
#                                  keep both halves here and carry the
#                                  plaintext over with `from` on the other node
#   KEY  rsa <bits>                PEM private key on one line, \n escaped
#   KEY  from <node> <app> <KEY>   made on another node; scripts/update-fleet.sh carries
#                                  it across over SSH at the end of an update. Setup
#                                  only writes it blank until then (it can't reach other nodes)
#   NOTE <text>                    printed in the summary at the end
#
# Nothing that already has a real value is ever regenerated (mirror aside,
# and a hash whose value is new). To rotate one, delete its line and re-run;
# its hash follows on its own.
#
# An app with something too odd for this format can add <app>/secrets.hook,
# which is sourced afterwards with FILE pointing at its secrets file and the
# helpers below in scope (sieve's ntfy builds its user lists that way).

declare -A SECRETS_DONE=()
declare -A SECRETS_CHANGED=()   # <app>:<KEY> written in this run, so a hash of it is remade
SECRETS_NOTES=()
SECRETS_FAILED=0

secret_file() { printf '%s/secrets.env.local' "$(app_dir "$1")"; }
secret_get()  { env_get "$(secret_file "$1")" "$2"; }
secret_set()  { local v; v="$(secret_get "$1" "$2")"; ! is_placeholder "$v"; }

image_of() {  # image_of <image prefix>: the tag this node's compose files pin
  local d
  node_app_dirs | while IFS= read -r d; do
    grep -hoE "image: *${1}:[^ \"#]+" "$d/docker-compose.yml" 2>/dev/null || true
  done | head -n1 | sed -E 's/image: *//'
}

make_hash() {  # make_hash <pbkdf2|argon2|bcrypt> <plaintext>: prints the digest, or nothing
  local scheme="$1" plain="$2" image
  case "$scheme" in
    pbkdf2|argon2)
      image="$(image_of authelia/authelia)"
      [[ -n "$image" ]] || { warn "no authelia image on this node to hash with"; return 0; }
      "${DOCKER[@]}" run --rm "$image" authelia crypto hash generate "$scheme" --password "$plain" 2>/dev/null \
        | grep -oE '\$(pbkdf2-sha512|argon2id)\$[^[:space:]]+' | head -n1 || true
      ;;
    bcrypt)
      image="$(image_of binwiederhier/ntfy)"
      [[ -n "$image" ]] || { warn "no ntfy image on this node to hash with"; return 0; }
      printf '%s\n%s\n' "$plain" "$plain" \
        | "${DOCKER[@]}" run --rm -i "$image" user hash 2>/dev/null \
        | grep -oE '\$2[aby]\$[0-9]{2}\$[./A-Za-z0-9]{53}' | head -n1 || true
      ;;
    *) die "unknown hash scheme: $scheme" ;;
  esac
}

put_secret() {  # put_secret <app> <KEY> <value>: env_put, remembered for the hashes after it
  env_put "$(secret_file "$1")" "$2" "$3"
  SECRETS_CHANGED["$1:$2"]=1
}

ask() {  # ask <text>: hidden input, empty without a terminal
  local value=''
  if [[ -t 0 ]]; then
    read -r -s -p "  $1: " value
    # To the terminal, not stdout: the caller takes stdout as the value, and a
    # newline there made every typed answer "have a newline" and be refused.
    printf '\n' >&2
  fi
  clean_pasted "$value"
}

apply_secret() {  # apply_secret <app> <KEY> <kind> [args...]
  local app="$1" key="$2" kind="$3"; shift 3
  local file current src_app src_key value
  file="$(secret_file "$app")"
  current="$(env_get "$file" "$key")"

  case "$kind" in
    hex)
      is_placeholder "$current" || return 0
      value="$(openssl rand -hex "$(( ($1 + 1) / 2 ))" | cut -c1-"$1")"
      put_secret "$app" "$key" "${2:-}${value}"
      ;;
    base64)
      is_placeholder "$current" || return 0
      put_secret "$app" "$key" "${2:-}$(openssl rand -base64 "$1")"
      ;;
    value)
      env_has "$file" "$key" || put_secret "$app" "$key" "$*"
      ;;
    prompt)
      local optional=0 placeholder=REPLACE_ME
      if [[ "${1:-}" == optional ]]; then optional=1; placeholder=''; shift; fi
      # An optional key that's been answered (even with nothing) stays answered.
      if [[ $optional -eq 1 ]] && env_has "$file" "$key" && [[ "$current" != *REPLACE_ME* ]]; then return 0; fi
      [[ $optional -eq 0 ]] && ! is_placeholder "$current" && return 0
      value="$(ask "$*")"
      if [[ -z "$value" ]]; then
        [[ -t 0 && $optional -eq 0 ]] && note "(skipped; run ./setup-secrets.sh again once you have it)"
        value="$placeholder"
      fi
      put_secret "$app" "$key" "$value"
      ;;
    copy|mirror)
      src_app="$1"; src_key="$2"
      [[ "$kind" == copy ]] && ! is_placeholder "$current" && return 0
      ensure_app_secrets "$src_app"
      value="$(secret_get "$src_app" "$src_key")"
      is_placeholder "$value" && return 0
      [[ "$value" == "$current" ]] || put_secret "$app" "$key" "$value"
      ;;
    hash)
      src_app="$app"; src_key="$2"
      if [[ "$src_key" == *:* ]]; then src_app="${src_key%%:*}"; src_key="${src_key#*:}"; fi
      [[ "$src_app" == "$app" ]] || ensure_app_secrets "$src_app"
      # A hash of a value made in this run can't be right: it was made from
      # something else (an app's value on another node, or one deleted to rotate).
      local stale=0
      if ! is_placeholder "$current"; then
        [[ -n "${SECRETS_CHANGED["$src_app:$src_key"]:-}" ]] || return 0
        stale=1
      fi
      local plain; plain="$(secret_get "$src_app" "$src_key")"
      is_placeholder "$plain" && return 0
      if [[ $stale -eq 1 ]]; then note "remaking $key: $src_key is new ($1, with docker)…"
      else note "hashing $key ($1, with docker)…"; fi
      value="$(make_hash "$1" "$plain")"
      if [[ -z "$value" ]]; then
        warn "couldn't hash $key; is Docker running and can it pull the image? Run setup again later."
        # A stale hash would look set and never be remade; REPLACE_ME is remade
        # next run, and the renderer keeps the config it had until then.
        [[ $stale -eq 0 ]] || put_secret "$app" "$key" REPLACE_ME
        SECRETS_FAILED=1
        return 0
      fi
      put_secret "$app" "$key" "$value"
      ;;
    rsa)
      is_placeholder "$current" || return 0
      # One line with literal \n: the renderer knows nothing about YAML
      # indentation, so the key lands in a double-quoted YAML string that
      # turns the \n back into newlines.
      value="$(openssl genpkey -algorithm RSA -pkeyopt "rsa_keygen_bits:${1:-2048}" 2>/dev/null | sed ':a;N;$!ba;s/\n/\\n/g')"
      [[ "$value" == -----BEGIN* ]] || die "openssl genpkey failed for $key."
      put_secret "$app" "$key" "$value"
      ;;
    from)   # carried across by scripts/update-fleet.sh; blank here until then
      env_has "$file" "$key" || env_put "$file" "$key" ''
      ;;
    *) die "$app/secrets.conf: unknown kind '$kind' for $key" ;;
  esac
}

apply_spec_file() {  # apply_spec_file <app> <file>: every line of a secrets.conf-format file
  # Also for a secrets.hook that picks between spec files (restic's does).
  local app="$1" spec="$2" key kind rest line
  local -a lines args
  # Read the whole spec first: prompts need stdin to still be the terminal.
  mapfile -t lines < "$spec"
  for line in "${lines[@]}"; do
    read -r key kind rest <<< "$line"
    [[ -z "$key" || "$key" == \#* ]] && continue
    if [[ "$key" == NOTE ]]; then
      SECRETS_NOTES+=("$app: $kind${rest:+ $rest}")
      continue
    fi
    # read -a splits on spaces without glob-expanding a stray * in prompt text.
    read -r -a args <<< "$rest"
    apply_secret "$app" "$key" "$kind" "${args[@]}"
  done
}

ensure_app_secrets() {  # ensure_app_secrets <app>: once per run, dependencies first
  local app="$1" spec dir
  [[ -n "${SECRETS_DONE[$app]:-}" ]] && return 0
  SECRETS_DONE[$app]=1
  dir="$(app_dir "$app")"
  [[ -n "$dir" ]] || return 0
  spec="$dir/secrets.conf"
  [[ -f "$spec" || -f "$dir/secrets.hook" ]] || return 0

  local file; file="$(secret_file "$app")"
  (umask 077 && touch "$file")
  chmod 600 "$file"

  [[ ! -f "$spec" ]] || apply_spec_file "$app" "$spec"

  if [[ -f "$dir/secrets.hook" ]]; then
    # shellcheck disable=SC2034  # FILE is for the hook
    FILE="$file"
    # shellcheck source=/dev/null
    source "$dir/secrets.hook"
  fi
}

generate_secrets() {
  local app
  # The apps, then the host-side tools (node.conf TOOLS: restic, the kiosk).
  for app in "${APPS[@]}" "${TOOLS[@]}"; do ensure_app_secrets "$app"; done
  return 0
}
