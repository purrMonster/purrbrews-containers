# meowGram

The household's cat-lounge chat: a Flutter app (web, Android, iOS, Windows,
macOS) and a Go backend with Postgres, from its own repo, `purrMonster/meowGram`.
Moved from roastery on 2026-10-14 (runbook): the chat now stays up when roastery
sleeps or games, and its database is in percolator's nightly dumps.

| | |
|---|---|
| Images | `ghcr.io/purrmonster/meowgram-server` and `meowgram-web`, built by meowGram's release workflow from a version tag; `postgres:18.6`. meowGram's own compose builds from source, for its testing only |
| URL | `https://meow.${DOMAIN}` (web app; `/api`, `/ws`, `/healthz` go to the backend) |
| Sign-in | Authelia OIDC, public client `meowgram` (PKCE), `household` policy. No ForwardAuth |
| Data | `/srv/data/meowgram/postgres` (dumped nightly, `backup`), `/srv/data/meowgram/secrets` (Firebase, Immich and ntfy keys, all optional, and the Web Push key that `prepare.sh` makes; in the backup) |
| Secrets | `MEOWGRAM_DB_PASSWORD` (generated); the Firebase service account, the Immich key and the ntfy topic key, each only if its feature is wanted |
| Published ports | none: Traefik only |

## Sign-in

No ForwardAuth: the phone and desktop apps can't follow that redirect. The app runs
the OIDC login itself, and the backend checks each request's access token against
Authelia's `/jwks.json`. So Authelia's `meowgram` client differs from the others:

- **public, no secret** (`token_endpoint_auth_method: none`, PKCE required);
- **JWT access tokens** (`RS256`), with `preferred_username`, `name` and `email`
  in them (the `meowgram` claims policy) and `aud` = `https://meow.${DOMAIN}`,
  which is the only audience the backend accepts (`AUTHELIA_AUDIENCE`);
- **CORS** on Authelia's authorization, token, revocation and userinfo endpoints,
  for origins in a client's redirect URIs, since the web app calls them from the
  browser.

Redirect URIs: `https://meow.${DOMAIN}` (web, the home-screen PWA),
`http://127.0.0.1:8088/callback` (desktop) and `meowgram://callback` (Android,
iOS: the app's own scheme, safe because of PKCE).

No default account: the first sign-in through Authelia creates the user from the
token's `sub`. Anyone in `${LLDAP_HOUSEHOLD_GROUP}` can sign in.

## Bring up

```bash
./setup-secrets.sh                 # makes MEOWGRAM_DB_PASSWORD
./compose.sh meowgram up -d
```

Then, once:

1. sieve **and** mochaPot: `./render-configs.sh`, `./compose.sh pihole up -d`, so
   `meow.${DOMAIN}` points at percolator instead of roastery.
2. sieve: `./render-configs.sh`, `./compose.sh cloudflared up -d --force-recreate`
   (the tunnel's `meow` route now goes to percolator), and in the Cloudflare
   dashboard move the published `meow.${DOMAIN}` route to percolator HTTPS with
   SNI `meow.${DOMAIN}` (the live tunnel is dashboard-managed).
3. sieve: `./compose.sh gatus up -d --force-recreate` for the new check.

### Push notifications (optional)

Copy the Firebase service account (meowGram's Firebase project) to
`/srv/data/meowgram/secrets/fcm-service-account.json` as the ops user, set
`MEOWGRAM_FCM_CREDENTIALS=/run/secrets/fcm-service-account.json` in `.env.local`,
then `./compose.sh meowgram up -d`. Without it the chat works; phones just
don't get notified while the app is closed.

## Is it working?

- [ ] `meowgram-postgres`, `meowgram-server` and `meowgram-web` are `healthy`.
- [ ] `curl -s https://meow.${DOMAIN}/healthz` returns `"status":"ok"`.
- [ ] `curl -s https://meow.${DOMAIN}/api/client-config` shows `issuer`
      `https://authelia.${DOMAIN}` and `client_id` `meowgram`.
- [ ] `https://meow.${DOMAIN}/api/messages/sync?after=2026-01-01T00:00:00Z`
      without a token: `401`.
- [ ] `https://meow.${DOMAIN}/` loads the web app; signing in goes to Authelia and
      back, and messages show your username, not a long ID.
- [ ] The Android app (published APK) signs in: Authelia opens in the browser and
      hands back to meowGram.
- [ ] A message sent from the web shows on a second device without a refresh (the
      WebSocket through Traefik).
- [ ] `ss -tlnp` on percolator shows nothing new; `5432` and `8080` aren't
      reachable from the LAN.
- [ ] `sudo ./backup.sh plan` lists the `meowgram` dump; after the next nightly,
      `DUMP_DIR/percolator/meowgram/` on cellar has it.

## Upgrades

A meowGram release (`vX.Y.Z` tag in its repo) pushes both images to GHCR;
Dependabot proposes the bump here a week later, as one PR per image. **Merge the
server and web PRs together**: the web app expects the backend of its release.
The server migrates the database at start, and **an older server can't start on
a newer schema** (1.1.0 on 2.0.0's schema 6: `no migration found for version 6`).
So the dump is the rollback, and it's taken with the server stopped:

```bash
sudo docker stop meowgram-server                  # no writes during the dump
sudo ./backup.sh dump                             # → DUMP_DIR/percolator/meowgram/meowgram.pgdump
# copy that file off percolator (cellar via `sudo ./backup.sh push`, or by hand)
./compose.sh meowgram pull && ./compose.sh meowgram up -d --wait
```

Rolling back = restore that dump into a fresh database and run the old images
(meowGram's `docs/releases/release-2/rollout.md`, "Recovery B"): every message
since the dump is lost, so it's the owner's call.

### Bots: pourOver and tabbyTally, off until switched on

Programs sign in to meowGram as bots, not through Authelia. How it works is in
meowGram's own README, "How bots sign in"; in short: an LLDAP account in
`meowgram_bots`, HTTP Basic on every request, only to read (`GET /api/messages/sync`)
and post (`POST /api/messages`), only over HTTPS through Traefik, and checked
against LLDAP over LDAPS each time. A bot reads the lounge and the groups a person
adds it to, nothing else. Off (`MEOWGRAM_BOTS_ENABLED=false`): people sign in
exactly as before and any Basic request gets 401.

| Account | Job | LLDAP groups (only these) |
|---|---|---|
| `devonrex` | meowGram's reader: looks each bot up | `service_accounts`, `lldap_strict_readonly` |
| `bengal` | pourOver in meowGram | `service_accounts`, `meowgram_bots` |
| `toyger` | tabbyTally's messages | `service_accounts`, `meowgram_bots` |

Each needs its avatar (lldap README, "Avatars"). Authelia denies `meowgram_bots`
everywhere, as it does every bot group, and meow.${DOMAIN} has no ForwardAuth, so
Traefik passes `Authorization` through untouched.

**Switching them on**, on percolator in `/opt/purrbrews/nodes/percolator`:

1. LLDAP UI: make the group `meowgram_bots` and the three accounts above, each with
   a long random password (32+ characters: meow.${DOMAIN} is reachable from the
   internet through the tunnel, so the passwords are what keep guessers out).
2. LDAPS: `LLDAP_LDAPS_ENABLED=true` in `.env.local`, then
   `./compose.sh lldap up -d --wait` (its `prepare.sh` makes the certificate; lldap
   README, "LDAPS"). Authelia and Radicale don't notice.
3. The reader's password, as a file meowGram reads:

   ```bash
   read -rs PW && printf %s "$PW" | sudo install -o 10001 -g "$(id -g)" -m 440 /dev/stdin /srv/data/meowgram/secrets/bot-ldap-reader-password; unset PW
   ```

4. `MEOWGRAM_BOTS_ENABLED=true` in `.env.local`, then
   `./compose.sh meowgram up -d --wait`.
5. Check, from your Mac or any LAN machine (a wrong password must be 401, a good one
   200 and a JSON array):

   ```bash
   curl -s -o /dev/null -w '%{http_code}\n' -u bengal:wrong 'https://meow.<domain>/api/messages/sync?after=2026-12-28T00:00:00Z'
   curl -s -u bengal 'https://meow.<domain>/api/messages/sync?after=2026-12-28T00:00:00Z&scope=member' | head -c 300; echo
   ```

   A 503 here means meowGram can't reach LLDAP over LDAPS (step 2). That good
   request also makes `bengal` known to meowGram, so it shows in the
   member picker. Do the same once for `toyger`.
6. pourOver and tabbyTally on grinder: their READMEs, "meowGram" and "Messages
   through meowGram". In meowGram, start a group with yourself (and anyone else who
   wants pourOver there) and `bengal`, and write `@pourover what's due today`: the answer comes
   back in that group.

**Done when:** `@pourover` in a group gets its answer there; the same sync for a
group `bengal` isn't in answers 403 (`&channel_id=<that group's id>` instead of
`&scope=member`); a tabbyTally test message arrives.

**Way back:** `MEOWGRAM_BOTS_ENABLED=false` and `./compose.sh meowgram up -d`; bots
get 401 at once, and their messages stay. LDAPS can stay on or go off the same way;
nothing else uses it. Disabling an account in LLDAP stops that one bot alone.

**Gotchas:** with bots on, the server refuses to start if the reader's password file
or LLDAP's `ca.crt` is missing, and then chat is down for everyone: set
`MEOWGRAM_BOTS_ENABLED=false` and `up -d` brings it straight back. A bot's identity is its LLDAP account (`entryUUID`), so deleting and
re-making `bengal` makes a new bot that has to be added to its groups again. If
LLDAP is down, bots get 503 and retry; people are unaffected. A new LLDAP
certificate (lldap README, "LDAPS") needs `./compose.sh meowgram up -d` after it.

### 3.0.0 (v3): groups, photos, iPhone alerts

Private groups come with the image. Photos and alerts are off until switched on
here. Order and checks: meowGram's `docs/releases/release-3/rollout.md`.

**Take the dump above first.** 3.0.0 moves the database from schema 6 to 10. Until
someone writes in a group, meowGram's `deploy/scripts/return_to_2.0.0.sql` can take
it back with every message kept. After that, only the dump can.

**Alerts** go through the hosted ntfy.sh, which sees only "New message" and a random
topic per person. Make the key once; replacing it means everyone subscribes again:

```bash
openssl rand -hex 32 | sudo install -o 10001 -g "$(id -g)" -m 440 /dev/stdin /srv/data/meowgram/secrets/ntfy-topic-key
# .env.local: MEOWGRAM_NTFY_ENABLED=true
./compose.sh meowgram up -d --wait
```

**Photos and videos.** In Immich, make an ordinary account for meowGram (a cat-breed
name, owner picks) and an API key with only `asset.upload`, `asset.read`,
`asset.view`, `asset.download` and `user.read`. Then, on percolator:

```bash
read -rs KEY && printf %s "$KEY" | sudo install -o 10001 -g "$(id -g)" -m 440 /dev/stdin /srv/data/meowgram/secrets/immich-api-key; unset KEY
# .env.local: MEOWGRAM_MEDIA_ENABLED=true
./compose.sh meowgram up -d --wait
```

The photos are in grinder's Immich and its backup, not in this app's dump.

### 3.0.1: security updates only

3.0.1 is 3.0.0 with newer Go libraries (pgx 5.9.2, go-jose 4.1.6, gRPC 1.83.2,
OpenTelemetry 1.47.0); 3.0.0's image still has the vulnerable pgx and go-jose.
Same schema (10), same settings and secrets, so everything under 3.0.0 above holds,
dump first included. Coming from 3.0.0 it's a plain image swap; coming from 2.0.0
it's the 3.0.0 upgrade.

**Way back** for either: set it to `false` and run `up -d` again. Messages stay;
photos show again when it's back on.

### 3.1: Web Push

3.1 can notify the web app and the iPhone Home Screen app the browser's own way,
through Apple's, Google's or Mozilla's push service, with no ntfy app needed. Those
services see only the push address and an encrypted "New message"; the subject they
can reach is `https://meow.${DOMAIN}`. Schema 10 → 11 (one new table), so take the
dump above first; `return_to_2.0.0.sql` still works from 11.

The signing key is made on percolator by `prepare.sh`, the first time `compose.sh`
starts meowGram: `/srv/data/meowgram/secrets/web-push-key.pem`, owner 10001, mode 440.
It's never made again, because a new key means everyone turns notifications on
again. It's in the backup with the other secrets. Once the image is 3.1:

```bash
# .env.local: MEOWGRAM_WEB_PUSH_ENABLED=true
./compose.sh meowgram up -d --wait
```

**Way back:** `false` and `up -d` again; the app hides the option.

## Gotchas

- **401 on every call right after a good sign-in**: likely the token's `aud` isn't
  `https://meow.${DOMAIN}`. Check Authelia's `meowgram` client still has
  `audience` and `requested_audience_mode: implicit`.
- **The web app and the backend must share one origin.** The published web image
  has no domain in it; it finds the backend on its own origin. Both routers are on
  `meow.${DOMAIN}`; don't split them onto two names.
- **Rate limits count Traefik, not the person.** The backend ignores forwarded
  headers on purpose (they can be forged), so the global bucket is shared by every
  client; the per-user buckets are what limit one person.

