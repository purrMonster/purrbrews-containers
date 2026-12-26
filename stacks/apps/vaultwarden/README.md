# Vaultwarden

Password manager, compatible with every Bitwarden app and browser extension.

| | |
|---|---|
| Image | `vaultwarden/server:1.38.0` |
| URL | `https://vault.${DOMAIN}` — admin page at `/admin` |
| Data | `/srv/data/vaultwarden` (SQLite, attachments, icons) |
| Secrets | `VAULTWARDEN_ADMIN_PASSWORD` (type this at `/admin`) and its Argon2id hash `VAULTWARDEN_ADMIN_TOKEN` |

## Sign-in

- **Its own login, not Authelia (since 2026-12-26).** Email and master password,
  in every client. Vaultwarden was SSO-only through Authelia from 2026-09-17 to
  2026-12-26; that was dropped for two reasons:
  - **Circular:** the Authelia password is kept in this vault, so a lapsed
    Authelia session meant needing the vault to open the vault.
  - **Logouts:** with SSO, Vaultwarden ties each client's session to the
    identity provider's refresh token. Authelia's lasts 90 minutes by default,
    so phones and the browser extension were signed out after any idle longer
    than that, even with the vault timeout on *Never*. The timeout only governs
    locking; this was the server ending the session.
- **What protects it now:**
  - the master password, which is also the vault's client-side encryption key;
  - each person's own two-step login (*Settings → Security → Two-step login*,
    an authenticator app), which Vaultwarden checks itself;
  - `SIGNUPS_ALLOWED=false` once the household's accounts exist, so nobody else
    can make one, and Vaultwarden's built-in login rate limit;
  - `/admin` has its own long random password and answers 403 to anything that
    comes through the Cloudflare tunnel, so it is reachable on the LAN and
    tailnet only.
- **Accounts made through SSO keep working.** They have the same email and
  master password; sign in with those. Vaultwarden's leftover `sso_users` rows
  are unused.

## Bring up

```bash
./compose.sh vaultwarden up -d
```

## First run

1. Create each household member's account at `https://vault.${DOMAIN}` (sign-ups are
   open while `VAULTWARDEN_SIGNUPS_ALLOWED=true`).
2. Close sign-ups: set `VAULTWARDEN_SIGNUPS_ALLOWED=false` in `.env.local`, then
   `./compose.sh vaultwarden up -d`. Later accounts: invite from `/admin` → *Users*.
3. In each client (browser extension, phone app), choose *Self-hosted* and enter
   `https://vault.${DOMAIN}`.

## Is it working?

- [ ] `https://vault.${DOMAIN}` shows the login page with a valid padlock.
- [ ] `/admin` accepts `VAULTWARDEN_ADMIN_PASSWORD` from `vaultwarden/secrets.env.local`.
- [ ] Email + master password signs in, then asks for the two-step code if it's on.
- [ ] `https://vault.${DOMAIN}/admin` from a phone on mobile data (through the
      tunnel) answers 403; from the LAN it shows the admin login.
- [ ] A client left idle for more than 2 hours is still signed in (the logout bug).
- [ ] The browser extension syncs; an item added on the phone appears on the laptop.
- [ ] `/admin` → *SMTP Email Settings* → *Send test email* arrives from
      `Vaultwarden <purrBrews@${DOMAIN}>` (through `../mail-relay`).

## Gotchas

- **Don't put it back behind Authelia** (SSO or ForwardAuth on the main route):
  the vault holds Authelia's password. If SSO is ever wanted again, set
  `SSO_AUTH_ONLY_NOT_SESSION=true` so the session isn't tied to Authelia's
  refresh token, and keep the email+password door open.
- **Settings saved in `/admin` override these environment variables** (they go to
  `/srv/data/vaultwarden/config.json`). If SSO was ever switched on there, it
  stays on until that file loses its `sso_` keys.
- **Bitwarden clients refuse plain HTTP**, so the app is only usable once Traefik's
  certificate is valid and LAN DNS resolves `vault.${DOMAIN}`.
- **The master password is unrecoverable.** Nobody, including the admin page, can
  reset it without losing that person's vault.
- **Export a vault regularly** (*Tools → Export vault*, encrypted JSON) and keep it
  apart from the Google Drive backup chain.
