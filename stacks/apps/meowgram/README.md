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
| Data | `/srv/data/meowgram/postgres` (dumped nightly, `backup`), `/srv/data/meowgram/secrets` (Firebase, Immich and ntfy keys, and the LLDAP reader's password, all optional; and the Web Push key that `prepare.sh` makes; in the backup) |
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

### 2.0.0 (R2): bot accounts

HTTP Basic, checked against LLDAP, for `POST /api/messages`. Off until switched on: [Bots](#bots).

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
again. It's in the backup with the other secrets. After the rollout:

```bash
# .env.local: MEOWGRAM_WEB_PUSH_ENABLED=true
./compose.sh meowgram up -d --wait
```

**Way back:** `false` and `up -d` again; the app hides the option.

### 3.2: bots write to one person

A bot can send a message to one person, and meowGram opens their private chat with it by itself. tabbyTally's reminders
use it. No new settings; it does nothing until the bots are on. The person has to have opened meowGram once. Leaving the
chat stops the bot's messages, until the person starts a chat with it again.

Schema 11 → 12 (one new table), and 3.1.0 can't start on it, so the dump above is the way back.

## Bots

Accounts that post without a browser: tabbyTally's reminders and pourOver. Off by default; while it's off every Basic
request gets 401. The server asks LLDAP about each call over `ldaps://lldap:6360`, which stays on the `proxy` network.
LLDAP's certificate is made and shared by `identity/lldap/prepare.sh`.

**What it touches.** Switching LDAPS on recreates LLDAP. For those seconds nobody can sign in through Authelia, Radicale or
LLDAP itself; who is signed in already mostly doesn't notice, though a page may ask again. Authelia's own settings and its
connection (plain LDAP, port 3890) don't change. A broken certificate would keep LLDAP from starting; `prepare.sh` checks the
pair first and stops while the old container still runs. Do it when nobody needs to sign in, with an SSH session open.

1. In LLDAP (`https://lldap.${DOMAIN}`), a long password each (`openssl rand -hex 24`), their avatars from
   `stacks/identity/lldap/avatars/`:
   - the group `meowgram_bot_accounts`;
   - `chartreux`, meowGram's directory reader: `service_accounts` and `lldap_strict_readonly`. Without
     `lldap_strict_readonly` LLDAP shows chartreux only itself, and every bot gets `401`;
   - `toyger`, tabbyTally's bot: `service_accounts` and `meowgram_bot_accounts`;
   - `bengal`, pourOver's bot: `service_accounts` and `meowgram_bot_accounts`.
2. On percolator, the reader's password (asked for, not shown), before anything is switched on:

   ```bash
   read -rs PW && printf %s "$PW" | sudo install -o 10001 -g "$(id -g)" -m 440 /dev/stdin /srv/data/meowgram/secrets/lldap-reader-password; unset PW
   ```
3. LDAPS. In `.env.local`: `LLDAP_LDAPS_ENABLED=true` and `MEOWGRAM_LDAP_READER=chartreux`. Then:

   ```bash
   ./render-configs.sh
   ./compose.sh lldap up -d --wait --force-recreate
   ```

   `--force-recreate` because a plain `up` has left the old container running with LDAPS off (2026-12-28).
   Check that the running container has it, `=true`, and that LLDAP says it listens on 6360:

   ```bash
   sudo docker inspect lldap --format '{{range .Config.Env}}{{println .}}{{end}}' | grep LDAPS_OPTIONS__ENABLED
   sudo docker logs lldap 2>&1 | grep -i ldaps | tail -3
   ```

   Sign in to any app in a private window before going on.
4. Bots. In `.env.local`: `MEOWGRAM_BOTS_ENABLED=true`. Then `./render-configs.sh` and
   `./compose.sh meowgram up -d --wait --force-recreate`. Check: `sudo docker inspect meowgram-server --format
   '{{range .Config.Env}}{{println .}}{{end}}' | grep BOT_BASIC_AUTH_ENABLED` says `=true`.
5. Check, with the bot's password when curl asks: `200`. With a wrong one: `401`.

   ```bash
   curl -s -o /dev/null -w '%{http_code}\n' -u toyger "https://meow.$(sed -n 's/^DOMAIN=//p' .env.local)/api/messages/sync?after=2026-01-01T00:00:00Z"
   ```

   The same for `bengal`. A good request also makes the bot known to meowGram, so it shows in the member picker.

   **Not 200?** These only read. meowGram's line says why (`cause` from meowGram 3.2.1; its README, "How bots
   sign in", has the table):

   ```bash
   sudo docker logs --since 10m meowgram-server 2>&1 | grep 'bot authentication' | tail -3
   sudo docker logs --since 10m lldap 2>&1 | grep -c 'Unprivileged search'
   ```

   - `401`, `invalid_credentials`, and the second line above 0 (or `cause=user_not_visible`): chartreux isn't in
     `lldap_strict_readonly`, so it can't see the bots. Add it in LLDAP's UI; nothing needs a restart, as each
     request asks LLDAP afresh.
   - `cause=password_rejected`: the bot's password isn't the one you typed. Reset it in LLDAP and try again.
   - `403`, `group_required`: the bot isn't in `meowgram_bot_accounts`, spelled exactly so.
   - `503`, `directory_unavailable` (or `cause=reader_rejected`): LDAPS is off (step 3's check), or chartreux's
     password isn't the one in step 2's file. Write the file again from what LLDAP has.

   To see LLDAP's answer yourself, as chartreux, over the plain port Authelia uses (it prints the bot's entry when
   chartreux may read it, and nothing when it may not):

   ```bash
   sudo docker run --rm --network proxy -v /srv/data/meowgram/secrets/lldap-reader-password:/pw:ro alpine sh -c \
     "apk add -q openldap-clients && ldapsearch -LLL -x -H ldap://lldap:3890 -D uid=chartreux,ou=people,$(sed -n 's/^LDAP_BASE_DN=//p' .env.local) \
      -y /pw -b ou=people,$(sed -n 's/^LDAP_BASE_DN=//p' .env.local) '(uid=toyger)' uid memberOf"
   ```
6. pourOver (on grinder, `automation/pourover/README.md`, step 4, pourOver 0.1.3 or newer): start a group in meowGram with
   whoever wants pourOver there and `bengal`, write `@pourover what's due today`, and the answer comes back in that group.
   Done when that works and the sync above for that group, with `&channel_id=<its id>` added, answers `403` as `toyger`,
   which isn't in it.

**Way back.** Bots: `MEOWGRAM_BOTS_ENABLED=false`, then step 4's commands; people's chat is untouched. LDAPS: bots off first,
then `LLDAP_LDAPS_ENABLED=false` and step 3's commands. That also starts an LLDAP that a bad certificate stopped, since
the files aren't read then.

- Once a bot has written a message, going back to meowGram 1.x with the data kept isn't possible any more.
- With bots on, a missing password file or certificate keeps the whole server from starting, chat included. A stopped LLDAP
  doesn't: people chat on and bots get 503 until it's back.
- Bots read and write in the lounge, where the whole household reads, and in the groups a person has added them to;
  any other group answers `403`. pourOver reads both (`scope=member`); tabbyTally only writes. From 3.2 a bot can also write to
  one person, in a private chat of just those two.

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

