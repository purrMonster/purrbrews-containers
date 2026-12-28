# Authelia

Single sign-on. Browser apps sign people in with Authelia over OpenID Connect, and
pages without a login of their own sit behind its ForwardAuth: Homepage and the
Traefik dashboard here, and the admin UIs on other nodes. Accounts come from LLDAP.

| | |
|---|---|
| Images | `authelia/authelia:4.39.27`, `redis:8.8.2-alpine` (sessions, private) |
| URL | `https://authelia.${DOMAIN}` |
| Ports | `9091`, UFW-limited to `FORWARD_AUTH_CLIENTS` (other nodes' Traefik) |
| Data | `/srv/data/authelia/data` (SQLite: 2FA devices, consents), `/srv/data/authelia/redis` |
| Secrets | all generated: session, storage, reset-JWT, OIDC HMAC and signing key, Redis password, one hashed client secret per app |

## Who can sign in to what

- **Any app:** members of `purrbrews_admins` or `purrbrews_household`. Anyone else
  is refused by Authelia before the app ever sees them (`household` policy).
- **Admin pages:** `purrbrews_admins` only: `traefik`, `traefik-sieve`, `pihole`,
  `netalertx`, `gatus`. The list is the first rule in the config template, followed
  by a `deny` for the same hosts: Authelia skips a rule whose subject doesn't match,
  so without it the household catch-all would let everyone in.
- **Pages behind ForwardAuth** that aren't on that list (Homepage): admins + household.
- **Level:** `AUTH_POLICY` in `.env.local`: `two_factor`, a password and then a passkey or
  one-time password (Two-factor below). Restore Authelia's database with the node, or
  everyone registers a device again at their next sign-in, by mailed code.

## Two-factor

Three steps: enrol, check, switch. Nothing changes for anyone until the third.

**Why enrolling works before the switch:** Authelia hides One-Time Password and
passkeys from everyone until some access rule asks for `two_factor`. The rule for
`enrol-2fa.${DOMAIN}` does, on a host nothing serves, so the methods appear in
*Settings* while every real page still takes the password alone.

### 1. Enrol: each person, on their own phone

Everyone who signs in to anything here, admins and household. Each needs a real email
in LLDAP: Authelia mails a confirmation code through the relay before it adds anything.

1. Open `https://authelia.${DOMAIN}/settings` and sign in with the usual password.
2. *Two-Factor Authentication* → add a **passkey** (WebAuthn). Name it after the device
   ("phone"), type the code from the mail, and confirm with Face ID or a fingerprint.
3. Add a **second way in**: a One-Time Password in an authenticator app (scan the QR
   code, type a code from the app), or a passkey on another device. With only one, a
   lost phone means an SSH reset (below).
4. Keep that one-time password in an authenticator app, not only in a password manager
   that signs in through Authelia itself.

**No mail?** On percolator, with that person's login. It prints a link that holds the
secret, so clear the screen afterwards and put its `secret=` part into the app by hand
(time-based, 6 digits):

```bash
sudo docker exec authelia authelia storage user totp generate <login> --config /config/configuration.yml
```

### 2. Check

On percolator, naming every person's login. It ends with `Ready` or names who would be
locked out. It reads Authelia's database and changes nothing:

```bash
sudo /opt/purrbrews/stacks/identity/authelia/check-2fa.sh <login> [login ...]
```

### 3. Switch: on percolator, as `barista`

Keep an SSH session open until the end: SSH uses your key, not Authelia, and it is the
way back.

```bash
cd /opt/purrbrews/nodes/percolator
sed -i 's/^AUTH_POLICY=.*/AUTH_POLICY=two_factor/' .env.local
./render-configs.sh                                    # must end with "0 failure(s)"
./compose.sh authelia up -d --force-recreate --wait
sudo docker logs authelia 2>&1 | grep "Startup complete"
```

In a private window, `https://homepage.${DOMAIN}` now asks for the code after the
password, and opens after it.

**The way back**, in under a minute; enrolled devices stay enrolled:

```bash
sed -i 's/^AUTH_POLICY=.*/AUTH_POLICY=one_factor/' .env.local
./render-configs.sh && ./compose.sh authelia up -d --force-recreate --wait
```

**Lost phone:** remove what was on it, then enrol again from step 1:

```bash
sudo docker exec authelia authelia storage user totp delete <login> --config /config/configuration.yml
sudo docker exec authelia authelia storage user webauthn delete <login> --all --config /config/configuration.yml
```

### What `two_factor` changes

- **Asks for the code:** people, once per sign-in, on every ForwardAuth page and in every
  app's Authelia sign-in (OIDC).
- **Unchanged, by their own rules:** the LLM and Gatus API service accounts, the
  OpenCloud bots and the wall screen (`one_factor` in the template, on purpose: none of
  them can answer a second factor).
- **Unchanged, because Authelia isn't in the way:** Radicale (LLDAP directly),
  meowmery's `/api/v1/` (its own key), Traccar Client (port 5055), mochaPot's wall
  kiosk (Home Assistant on the LAN), and the Gatus and rollout checks, which only look
  for a `302` or `401`.
- **Stops working:** Basic auth on `llm.${DOMAIN}` with an *admin* account:
  `forward-auth-basic` can only prove a password. Use an `llm_api_group` account; the
  browser still works for admins.
- **Not new:** phone apps behind ForwardAuth (Karakeep, FitTrackee, Music Assistant, Open
  WebUI's app) don't work today either, since ForwardAuth takes a browser cookie only.
- **Apps already signed in through OIDC** (meowGram, OpenCloud, Immich, Home Assistant)
  should keep their refresh tokens and ask for the code at their next fresh sign-in.
  Not tested yet.

## OIDC clients

| Client ID | App | Node | Token auth | PKCE | Where the plaintext is made |
|---|---|---|---|---|---|
| `opencloud` | OpenCloud web | grinder | `none` (public) | S256 | no secret |
| `opencloud-ios` | OpenCloud iPhone | grinder | `none` (public) | S256 | no secret |
| `opencloud-desktop` | OpenCloud Mac/Windows | grinder | `none` (public) | S256 | no secret |
| `opencloud-android` | OpenCloud Android | grinder | `none` (public) | S256 | no secret |
| `immich` | Immich | grinder | `client_secret_basic` | yes | here, carried to grinder; pasted into Immich's admin settings |
| `paperless` | Paperless-ngx | grinder | `client_secret_basic` | yes | here, carried to grinder |
| `tabbytally` | tabbyTally | grinder | `client_secret_basic` | yes | here, carried to grinder |
| `forgejo` | Forgejo | grinder | `client_secret_basic` | yes | here, carried to grinder; its `sign-in.sh` puts it in Forgejo's database |
| `mealie` | Mealie | percolator | `client_secret_basic` | yes | the app |
| `openwebui` | Open WebUI | grinder | `none` (public) | S256 | no secret |
| `vikunja` | Vikunja | percolator | `client_secret_basic` | no (unsupported) | the app |
| `homeassistant` | Home Assistant | cellar | `client_secret_post` | yes | here, copied by hand into its `secrets.yaml` |
| `komodo` | Komodo | cellar | `client_secret_basic` | yes | here, carried to cellar |
| `freshrss` | FreshRSS | percolator | `client_secret_basic` | no | the app |
| `meowgram` | meowGram | percolator | `none` (public) | S256 | no secret |

**An app on percolator:** its own `secrets.conf` generates the plaintext, and
`authelia/secrets.conf` hashes it (PBKDF2, `hash pbkdf2 <app>:<KEY>`) into
`authelia/secrets.env.local` in the same `./setup-secrets.sh` run.

**An app on another node:** `authelia/secrets.conf` makes both halves, plaintext
first, and the app's `secrets.conf` says `<KEY> from percolator authelia <KEY>`.
`scripts/update-fleet.sh` carries the plaintext over at the end of an update and
restarts the app. Never `hash pbkdf2 <app>:<KEY>` for such an app: setup on
percolator then makes the app a random value of its own to hash, while the app's
node makes a different one, and the login fails at the callback (Paperless and
Immich until 2026-12-27; a test now refuses it).

Either way a hash is remade whenever its plaintext is new in that run, so the two
can't drift apart. Adding a client is a line or two in those two files plus its
block in the template.

OpenCloud uses the `opencloud` authorization policy: its bot accounts may use it
with one factor, humans follow `AUTH_POLICY`, and other users are denied. Every
policy denies every bot group (`service_accounts` and each bot's job group) before
any person is allowed, even with overlapping household membership; see LLDAP's
README, "Bots and service accounts". All four public clients use PKCE S256 and refresh tokens;
no client secret or hash is needed. Radicale uses LLDAP Basic authentication
directly and has no ForwardAuth or OIDC client.

The OpenCloud guide tests Authelia 4.39.28; this repository pins 4.39.27. Confirm
all four registrations validate and web/iOS/desktop login works before rollout.

## Bring up

After LLDAP and `../../stacks/identity/lldap/lldap-bootstrap.sh`:

```bash
./compose.sh authelia up -d
sudo docker logs -f authelia
```

## Is it working?

- [ ] Logs end with `Startup complete`; no LDAP errors.
- [ ] `https://authelia.${DOMAIN}/.well-known/openid-configuration` returns JSON
      with `"issuer": "https://authelia.${DOMAIN}"`.
- [ ] Sign in at `https://authelia.${DOMAIN}` as `barista`.
- [ ] `https://traefik.${DOMAIN}` opens the dashboard after signing in.
- [ ] From sieve: `curl -s -o /dev/null -w '%{http_code}\n' http://192.168.1.11:9091/api/health`
      gives `200`, and from a LAN laptop the same command times out.
- [ ] From a LAN laptop, `https://pihole.${DOMAIN}` redirects to Authelia and opens
      after signing in as an admin.
- [ ] Enrol a second factor (*Settings → Two-Factor Authentication*, see Two-factor). The
      confirmation code is mailed to the user's LLDAP email through the mail relay
      (`../mail-relay`), from `Authelia <purrBrews@${DOMAIN}>`.
- [ ] *Reset password* on the login page sends a mail; with the relay stopped,
      Authelia still starts and signs people in (`disable_startup_check`).

Checking one client's secret without a browser (expect `invalid_grant`; `invalid_client`
means the secret or auth method is wrong):

```bash
S=$(grep ^MEALIE_OIDC_CLIENT_SECRET= mealie/secrets.env.local | cut -d= -f2)
curl -s https://authelia.${DOMAIN}/api/oidc/token -u "mealie:$S" \
  -d grant_type=authorization_code -d code=x -d redirect_uri=https://x/ | jq -r .error
```

## Gotchas

- **After any change to its config or secrets:** `./render-configs.sh`, then
  `./compose.sh authelia up -d --force-recreate`. The rendered file is bind-mounted,
  so a plain `up -d` may keep the old container.
- **Generate client secrets with the script, not by hand.** They are hex because
  base64's `+ / =` make `client_secret_basic` fail in apps that don't URL-encode
  the secret, even though both sides hold the identical string.
- **Mail goes through the relay** (`../mail-relay`, since 2026-10-08), not
  `notification.txt`. It trusts the relay's own CA from `certificates_directory`
  (`/srv/data/mail-relay/tls-public`), so the relay must have been `up` once
  before Authelia. Users without a real email in LLDAP can't reset or enrol.
- **Losing `AUTHELIA_STORAGE_ENCRYPTION_KEY` makes the database unreadable** (all
  enrolled 2FA devices are lost). Back it up with the node's secrets.
## Other nodes: the published port

Every node runs its own Traefik. Their ForwardAuth middleware calls
`http://192.168.1.11:9091/api/authz/forward-auth` directly:

- **Why not through percolator's Traefik:** it treats the call as an ordinary request
  and rewrites `X-Forwarded-Method/Host/Uri`, so Authelia answers `400`.
- **Why it's safe:** `firewall.sh` opens 9091 only to the IPs in
  `FORWARD_AUTH_CLIENTS`. The port is plain HTTP and also serves the login portal, so
  it must never be opened to the LAN. People always sign in through
  `https://authelia.${DOMAIN}`.
- **The session is shared:** the cookie is for `${DOMAIN}`, so signing in once
  covers every node.
- **Cookie only:** `forward-auth` ignores the `Authorization` header, so apps that
  send their own (Komodo) aren't mistaken for a login. The one exception is
  `forward-auth-basic`, which also takes Basic auth, for the Ollama service accounts.

**Adding a node's Traefik:** add its IP to `FORWARD_AUTH_CLIENTS` in `.env.local`,
`sudo ./firewall.sh`; add its admin host names to the first access rule in
`config/configuration.yml.template`, render, recreate Authelia.

**If percolator is down,** the other nodes' protected pages answer `500` (fail
closed). Their own break-glass is an SSH tunnel to the app's port.

- **A new app on another node** gets a client block here, both halves of its secret
  in `secrets.conf`, and a `from percolator authelia <KEY>` line in its own
  `secrets.conf` (see "OIDC clients"). Nothing is copied by hand.
