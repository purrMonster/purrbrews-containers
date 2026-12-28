# LLDAP

The household's user directory: accounts, passwords and groups. Authelia checks
sign-ins against it; nothing else talks to it directly.

| | |
|---|---|
| Image | `lldap/lldap:v0.6.4` |
| URL | `https://lldap.${DOMAIN}` (own login) |
| Ports | 17170 on 127.0.0.1 only |
| Data | `/srv/data/lldap` (SQLite) |
| Secrets | `LLDAP_ADMIN_PASSWORD`, `LLDAP_JWT_SECRET`, `LLDAP_KEY_SEED` (generated) |

## Accounts and groups

| Name | Kind | Purpose |
|---|---|---|
| `admin` | built-in LLDAP admin | manages the directory; nothing binds as it |
| `korat` | bot | Authelia's LDAP bind account: `service_accounts` + `lldap_password_manager` only |
| `purrbrews_admins` | group | Traefik dashboard, admin in Mealie |
| `purrbrews_household` | group | may sign in to every app |
| `barista` | person | created by `lldap-bootstrap.sh`, in both groups |

Group names come from `.env.local` (`LLDAP_ADMIN_GROUP`, `LLDAP_HOUSEHOLD_GROUP`).
Someone who is in neither group can't sign in to any app.

## Bring up

From `nodes/percolator`:

```bash
./compose.sh lldap up -d
../../stacks/identity/lldap/lldap-bootstrap.sh --dry-run
../../stacks/identity/lldap/lldap-bootstrap.sh              # prints barista's one-time password — keep it
```

## Is it working?

- [ ] `https://lldap.${DOMAIN}` loads; sign in as `admin` with `LLDAP_ADMIN_PASSWORD`
      from `lldap/secrets.env.local`.
- [ ] Groups `purrbrews_admins` and `purrbrews_household` exist, with `barista` in both.
- [ ] Sign in as `barista` with the one-time password and change it
      (top-right menu → *Change password*).
- [ ] Re-running `../../stacks/identity/lldap/lldap-bootstrap.sh` changes nothing.

## Adding people

```bash
../../stacks/identity/lldap/lldap-bootstrap.sh <username>
```

Creates the account in both groups with a random password printed once. Set their
real email in the UI (Authelia sends password-reset and 2FA links there, through
`../mail-relay`; LLDAP itself sends no mail, see that README), and take them out of `purrbrews_admins` unless they should be an admin.

## Bots and service accounts

A bot is in `service_accounts` **plus the one group of its job, and nothing else**: never
`${LLDAP_ADMIN_GROUP}` or `${LLDAP_HOUSEHOLD_GROUP}`. Authelia opens each job group's one host
and denies every bot group everywhere else, in ForwardAuth and in OIDC, even when a bot is
also in a human group by mistake (`authelia/config/configuration.yml.template`; a test keeps
it that way). A person in a bot group is denied everywhere too, so keep people out of them.

| Bot | Job | Groups (only these) | Can reach | Notes |
|---|---|---|---|---|
| `scottishfold` | Radicale's directory reader | `service_accounts`, `lldap_strict_readonly` | LDAP reads, no Authelia page | Radicale binds as it to check people's passwords |
| `pixiebob` | OpenCloud GPX bot (n8n, WebDAV) | `service_accounts`, `opencloud_bot_accounts` | `opencloud.${DOMAIN}` | gets OpenCloud's user role from its own group |
| `sphynx` | persianPerch reading Gatus | `service_accounts`, `perch_api_group` | `gatus-api.${DOMAIN}` | |
| `manx` | purrCafe's fleet panel reading Gatus | `service_accounts`, `perch_api_group` | `gatus-api.${DOMAIN}` | its own account, not sphynx's |
| `ragdoll` | purrCafe's wall screen | `service_accounts`, `${CAFE_WALL_GROUP}` | `cafe.${DOMAIN}`; purrCafe keeps it to `/wall` | |
| `siamese` | pourOver calling LiteLLM | `service_accounts`, `llm_api_group` | `llm.${DOMAIN}` | one account per caller |
| `korat` | Authelia's own directory login (password resets) | `service_accounts`, `lldap_password_manager` | LDAP only, no Authelia page | arrives with the security-review fix; until then Authelia binds as `admin` |
| `luwak` | luwak, the assistant | `service_accounts` | no Authelia page | luwak's Home Assistant, ntfy, Forgejo and Vikunja access are tokens in those apps |
| `devonrex` | meowGram's directory reader for bot sign-in | `service_accounts`, `lldap_strict_readonly` | LDAPS reads, no Authelia page | meowGram binds as it to look a bot up; its password is a file in meowGram's `secrets/` |
| `bengal` | pourOver in meowGram | `service_accounts`, `meowgram_bots` | meowGram's sync and send only, checked by meowGram itself | no Authelia page; `meowgram_bots` is in Authelia's deny list |
| `toyger` | tabbyTally's messages in meowGram | `service_accounts`, `meowgram_bots` | the same | its own account, not bengal's |
| `abyssinian` | to confirm (owner) | `service_accounts`, plus its job's group | that group's host only | also a Home Assistant user of the same name |

Not in LLDAP, and not touched by these rules: Forgejo's `kneader` (meowmery, write on the
vault) and `luwak` (read), ntfy's `gatus`, `netalertx` and luwak's write-only user, the Home
Assistant users made for luwak and purrCafe, and the backup's SSH accounts.

**Adding a bot:** create the user in the LLDAP UI (the name in the table above, or a new
cat-breed name the owner picks; a long random password), add it to `service_accounts` and its job's group, give it an avatar
(below), and add its row here. A job with no group yet needs one, an allow rule for its host
above the bots' deny in Authelia's template, its group in that deny's list, and the test's
`BOT_HOSTS`.

## LDAPS

Plain LDAP on 3890 is what Authelia and Radicale use, inside the proxy network.
meowGram's bot sign-in accepts only `ldaps://`, so LLDAP also serves LDAPS on 6360
once `LLDAP_LDAPS_ENABLED=true` is in `.env.local` (default false). Neither port is
published; only containers on percolator's proxy network reach them.

`prepare.sh` makes the certificate before every `up` if a piece is missing: a
certificate for the name `lldap` in `/srv/data/lldap/tls/` (inside LLDAP's data, so
in its backup), signed by a one-off private CA whose key is thrown away straight
after, and that CA's `ca.crt` in `/srv/data/lldap-ca-public/`, which meowGram
mounts. Ten years. To make a new one: delete both folders,
`./compose.sh lldap up -d --wait`, then `./compose.sh meowgram up -d --wait`.

Check it: `sudo docker logs lldap 2>&1 | grep -i ldaps | tail -2` shows it listening
on 6360, and meowGram's bot check (meowgram README, "Bots", step 5) answers 200, not
503, which proves the whole path: meowGram reached LLDAP on 6360 and trusted its
certificate.

**Way back:** `LLDAP_LDAPS_ENABLED=false` and `./compose.sh lldap up -d`. Bots then
get 503 in meowGram; people are unaffected.

## Avatars

Every new LLDAP user gets an avatar when it's created (owner, 2026-11-24).
They live in [`avatars/`](avatars/): `<username>.svg`, the source, and
`<username>.jpg`, the upload (LLDAP takes JPEG only).

- **Bots and service accounts:** an original drawing of the account's cat
  breed with one prop for its job (`scottishfold`, Radicale's read-only reader:
  reading glasses and an open book).
- **People:** ask whether they want one and what of; a photo of their own is
  fine and isn't kept here.

Same style for all of them: flat shapes, no outlines but the prop's, a 512 × 512
SVG with a slate background (`#2f4858`, a `#3e6274` disc), head and shoulders
facing forward. Render it with
`rsvg-convert -w 512 -h 512 <name>.svg -o /tmp/<name>.png && convert /tmp/<name>.png -resize 256x256 -quality 90 -flatten <name>.jpg`
and upload the JPEG on the user's page in the LLDAP UI.

| User | Breed | Prop | Job |
|---|---|---|---|
| `scottishfold` | Scottish Fold | reading glasses, open book | Radicale's LDAP reader (`lldap_strict_readonly`) |
| `korat` | Korat | a brass key | Authelia's LDAP bind account (`lldap_password_manager`) |

## Gotchas

- **`LLDAP_LDAP_USER_PASS` only applies to a new database.** To change the admin
  password later, change it in the UI, then put the same value in
  `lldap/secrets.env.local` (`LLDAP_ADMIN_PASSWORD`). Authelia no longer uses it.
- **korat, Authelia's bind account.** Create it in the UI with a long random
  password, in `service_accounts` and `lldap_password_manager` only (that group
  can reset other users' passwords, which Authelia's reset flow needs, and
  nothing else; never `lldap_admin`). Paste the password into percolator's
  `authelia/secrets.env.local` as `AUTHELIA_LDAP_PASSWORD`, render, and
  recreate Authelia. To rotate it, change it in the UI and repeat.
- **Losing `LLDAP_KEY_SEED` invalidates every stored password.** It's in the node's
  secrets file; back that up with the data.
- **Break-glass:** if Traefik or Authelia is broken, reach the UI over SSH:
  `ssh -L 17170:127.0.0.1:17170 barista@192.168.1.11`, then `http://localhost:17170`.
- **The web UI is not behind Authelia** on purpose: it would lock you out of fixing
  accounts when Authelia is the thing that's broken. Keep `lldap.` off the tunnel.
