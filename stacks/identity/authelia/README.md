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
- **Level:** `AUTH_POLICY` in `.env.local`, `one_factor` to start. After every
  household member has enrolled a second factor (possible once the chat page asks for one), set it to `two_factor`, render, and
  recreate Authelia. Switching earlier locks out whoever hasn't enrolled.
- **The chat page has a level of its own:** `CHAT_AUTH_POLICY`, for `chat.${DOMAIN}` alone. See Two-factor below.

## Two-factor

Two steps, days or months apart if you like. The first asks for a code on the chat page only, because luwak can answer
from private notes there. Everything else keeps working with a password, so a mistake costs you the chat and nothing more.

### 1. The chat page

Keep an SSH session to percolator open until the end: SSH uses your key, not Authelia, and it is the way back.

1. **Get the new setting** on percolator, at a reviewed commit, as `barista` in `/opt/purrbrews/nodes/percolator`:

   ```bash
   ./setup-secrets.sh                      # adds CHAT_AUTH_POLICY=one_factor and renders: nothing changes yet
   grep _POLICY .env.local                 # AUTH_POLICY=one_factor, CHAT_AUTH_POLICY=one_factor
   ```

2. **Switch it, and check the file before Authelia reads it:**

   ```bash
   sed -i 's/^CHAT_AUTH_POLICY=.*/CHAT_AUTH_POLICY=two_factor/' .env.local
   ./render-configs.sh                     # must end with "0 failure(s)"
   A=/opt/purrbrews/stacks/identity/authelia
   sudo docker run --rm -v $A/config/configuration.yml:/c.yml:ro -v /srv/data/mail-relay/tls-public:/config/certs:ro \
     authelia/authelia:4.39.28 authelia config validate --config /c.yml && echo GOOD
   ```

   Go on only after `GOOD` (its warnings about `audience` aren't new). Otherwise nothing has changed yet: use the way back.

   ```bash
   ./compose.sh authelia up -d --force-recreate --wait     # ends with "Healthy", in about 20 seconds
   sudo docker logs authelia 2>&1 | grep "Startup complete"
   ```

3. **Enrol your phone.** Open `https://chat.${DOMAIN}` in a private window and sign in: Authelia asks for a second factor and offers
   *Register device*. Choose One-Time Password → *Add*, type the code from the mail, scan the QR code, type a code from the app.
   It ends on "Successfully added", not on the chat page. Enrolling can't come before step 2: Authelia hides it until some page asks for it.
   **No mail?** On percolator, with your own login name. It prints a link that holds the secret, so clear the screen after:

   ```bash
   sudo docker exec authelia authelia storage user totp generate <login> --config /config/configuration.yml
   ```

   Put its `secret=` part into the authenticator app by hand (time-based, 6 digits).
4. **Look, in a new private window:** `https://homepage.${DOMAIN}` opens with the password alone. `https://chat.${DOMAIN}` also asks
   for the code, and opens after it. Anyone else in the house who uses the chat enrols the same way.

**The way back**, from the open SSH session. It takes under a minute, and enrolled phones stay enrolled:

```bash
sed -i 's/^CHAT_AUTH_POLICY=.*/CHAT_AUTH_POLICY=one_factor/' .env.local
./render-configs.sh && ./compose.sh authelia up -d --force-recreate --wait
```

**Lost phone:** `sudo docker exec authelia authelia storage user totp delete <login> --config /config/configuration.yml`, then enrol again.

### 2. Everything else

`AUTH_POLICY=two_factor`, the same way. It covers every page and every app's Authelia sign-in, for everyone, so first check
that each person in the house can open the chat page with a code. The bots, the LLM and Gatus API accounts and the wall screen keep their password-only rules.

## OIDC clients

| Client ID | App | Token auth | PKCE |
|---|---|---|---|
| `opencloud` | OpenCloud web | `none` (public) | S256 |
| `opencloud-ios` | OpenCloud iPhone | `none` (public) | S256 |
| `opencloud-desktop` | OpenCloud Mac/Windows | `none` (public) | S256 |
| `opencloud-android` | OpenCloud Android | `none` (public) | S256 |
| `immich` | Immich | `client_secret_basic` | yes |
| `paperless` | Paperless-ngx | `client_secret_basic` | yes |
| `vaultwarden` | Vaultwarden | `client_secret_basic` | yes |
| `mealie` | Mealie | `client_secret_basic` | yes |
| `vikunja` | Vikunja | `client_secret_basic` | no (unsupported) |
| `actual-budget` | Actual Budget | `client_secret_basic` | no |
| `freshrss` | FreshRSS | `client_secret_basic` | no |

Each confidential app's `secrets.conf` generates its plaintext secret, and
`authelia/secrets.conf` hashes it (PBKDF2) into `authelia/secrets.env.local` in the
same `./setup-secrets.sh` run, so the two can't drift apart. Adding a client is a
line in each of those two files plus its block in the template.

OpenCloud uses the `opencloud` authorization policy: bot accounts may use it
with one factor, humans follow `AUTH_POLICY`, and other users are denied. The
`household` policy denies `opencloud_bot_accounts` first, even with overlapping
household membership. All four public clients use PKCE S256 and refresh tokens;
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
- [ ] Enrol a second factor (*Settings → Two-Factor Authentication*; it stays hidden until some
      page asks for one, see Two-factor). The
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

- **A new app on another node** gets a client block here plus
  `oidc_client`-style secret generation; its plaintext secret then has to be copied to
  that node.
