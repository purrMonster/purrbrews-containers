# Paperless-ngx

Scanned and emailed documents: OCR, tags, full-text search.

| | |
|---|---|
| Images | `ghcr.io/paperless-ngx/paperless-ngx:3.1.3`, `postgres:18`, `valkey/valkey:9.2.2-alpine` (task broker, required) |
| URL | `https://paperless.${DOMAIN}` |
| Data | `/srv/data/paperless/{data,media,export,consume}`, `/srv/data/paperless/{postgres,valkey}` |
| Secrets | `PAPERLESS_ADMIN_PASSWORD`, `PAPERLESS_SECRET_KEY`, `PAPERLESS_DB_PASSWORD`, `PAPERLESS_OIDC_CLIENT_SECRET` |
| Node | grinder (moved from percolator, 2026-11-23) |
| Mail | through percolator's `../../mail/mail-relay` at `192.168.1.11:587`, as `Paperless <purrBrews@${DOMAIN}>`; the relay's `ca.crt` copied to grinder first (`prepare.sh` checks) |

## Bring up

```bash
./compose.sh paperless up -d
./compose.sh paperless logs -f paperless     # first start runs migrations
```

## First run

1. Sign in at `https://paperless.${DOMAIN}` with *Authelia*. The account is created
   on first sign-in.
2. Make that account a superuser: sign out, sign in on the same page with the
   username/password form as `admin` / `PAPERLESS_ADMIN_PASSWORD`, then
   *Settings → Users & Groups* → edit the new user → *Superuser*.
3. Drop a PDF into `/srv/data/paperless/consume/` (writable by `barista`) or upload
   through the web page.

## Is it working?

- [ ] *Sign in with Authelia* completes and lands on the dashboard.
- [ ] A dropped PDF appears within a minute with searchable text.
- [ ] `./compose.sh paperless logs paperless` shows the consumer and scheduler
      running, no Redis or database errors.
- [ ] A test mail arrives from `Paperless <purrBrews@${DOMAIN}>`:
      `sudo docker exec paperless python3 manage.py sendtestemail <your address>`.

## Gotchas

- **`admin` is the break-glass account** if Authelia is down. Keep its password in
  Vaultwarden.
- **OCR languages:** `PAPERLESS_OCR_LANGUAGE` in `.env.local` (e.g. `eng+hin`).
  Languages outside the image's bundled set also need `PAPERLESS_OCR_LANGUAGES`.
- **Office documents** (Word, email attachments) need Tika and Gotenberg, which
  aren't in this stack. PDFs and images work.
- **Postgres 18 stores data under `postgres/18/docker`**; the whole
  `/var/lib/postgresql` is mounted, not `.../data`.
- **`SSL_CERT_FILE` is the relay's bundle** (the host's public roots plus the
  relay's CA), so Paperless can verify the relay. It also replaces the trust
  store for IMAP mail fetching and the OIDC login, which still work because the
  public roots are in it. On grinder, `prepare.sh` (`require-bundle.sh`) builds
  it before each `up` from the host's roots and the copied `ca.crt`
  (`../../mail/mail-relay/README.md`, "Another node's app"); without that copy
  it refuses to start.
- **The OIDC client secret is made on percolator,** next to Authelia's hash, and
  carried here by `scripts/update-fleet.sh`, which restarts Paperless. A value made on
  grinder never matched that hash: Authelia's button then ended at the callback with
  "An error occurred while attempting to login via your social network account"
  (2026-12-27). The `admin` login is the break-glass while it's broken.
- **Sign-in needs LAN DNS on grinder:** Authelia is on percolator, reached
  through Pi-hole's record (`dig authelia.${DOMAIN}` on grinder).
- **Back up with the exporter** as well as the database:
  `sudo docker exec paperless document_exporter ../export` writes to
  `/srv/data/paperless/export`.
