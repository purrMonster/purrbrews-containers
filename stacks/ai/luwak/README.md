# luwak

Ask your own notes a question in Open WebUI and get an answer that names the note it came from. Source, tests and what
it needs from other services: [purrMonster/luwak](https://github.com/purrMonster/luwak).

Optional on grinder: `fleet.py deploy grinder` leaves it out unless asked (`--include-optional luwak`).

| | |
|---|---|
| Image | `ghcr.io/purrmonster/luwak`, pinned by tag and digest, published by luwak's release workflow |
| Port | `:8791` → 8000, for Gatus on sieve and the spoken briefing from Home Assistant on cellar (`./firewall`) |
| Reads | The public purrMonster repos in `config/sources.yaml`, again every night at 03:30 |
| Talks to | GitHub, Claude (the owner's own plan, 100 questions a day at most), the embedding worker; when set up, Home Assistant, Vikunja, ntfy and your mailbox |
| Data | `/srv/data/luwak`: copies of the repos and the search index. No backup; it makes them again |

**Private notes are off.** They need a private source, a Venice key and a Venice model, and this stack passes in none of
them. They stay off until Authelia has two-factor.

## Before the first up

1. **The image.** If the package is private, `sudo docker login ghcr.io` on grinder with a token that can only read packages.
2. **Claude.** On your own computer run `claude setup-token` and keep the result for the setup questions. It uses your
   plan, so luwak answers one Open WebUI account only.
3. **Your Open WebUI email**, exactly as that account has it.

4. **Later, for the house and the briefing** (from image 0.2.0). Leave these blank until you have them; a blank one is
   simply off. What to make in each service: [luwak's list](https://github.com/purrMonster/luwak/blob/main/docs/INTEGRATIONS.md).

   | Question | From |
   |---|---|
   | `LUWAK_HASS_TOKEN` | a non-admin Home Assistant user made for luwak (section 1) |
   | `LUWAK_VIKUNJA_TOKEN` | a Vikunja token that can only read tasks (section 2) |
   | `LUWAK_NTFY_TOKEN` | luwak's write-only ntfy user (section 3) |
   | `LUWAK_MAIL_*` | your IMAP server, user name, an app password, and the senders that matter (section 10) |

## Bring-up

As `barista` in `/opt/purrbrews/nodes/grinder`, on a reviewed commit:

```bash
./setup-secrets.sh                 # asks luwak's questions; Enter skips the optional ones
sudo ./firewall.sh                 # the two rules for port 8791
./compose.sh luwak up -d --wait
```

## Connect Open WebUI

At `chat.${DOMAIN}`, as the admin: Admin Panel → Settings → Connections → add an OpenAI API connection.

- **URL:** `http://luwak:8000/v1`
- **Key:** the value of `LUWAK_API_KEY`. Show it on grinder with
  `grep LUWAK_API_KEY /opt/purrbrews/stacks/ai/luwak/secrets.env.local`, and paste it nowhere else.
- **Custom header**, on this connection only: `{"X-OpenWebUI-User-Email": "{{USER_EMAIL}}"}`

In Settings → Interface, turn off the generation of titles, tags and follow-up questions, or give them another model.

## Is it working?

```bash
curl -s localhost:8791/healthz                       # {"ok":true,"version":"0.1.0"}
sudo docker logs luwak --tail 20
```

Then pick `luwak-public` in Open WebUI and ask "Which node runs Vaultwarden?". The answer should be percolator, with a
link to the note. From another account the same question gets "luwak only answers its owner."

## Things worth knowing

- **The first start** copies the repos and indexes them, so the first answers can miss some notes for a few minutes.
- **"Claude Code isn't signed in"** means the token ran out: `claude setup-token` again, then `./setup-secrets.sh`.
- **Your plan's limit** applies here too. luwak says so when it is reached.
