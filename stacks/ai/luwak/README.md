# luwak

Ask your own notes a question in Open WebUI and get an answer that names the note it came from. Source, tests and what
it needs from other services: [purrMonster/luwak](https://github.com/purrMonster/luwak).

Optional on grinder: `fleet.py deploy grinder` leaves it out unless asked (`--include-optional luwak`).

| | |
|---|---|
| Image | `ghcr.io/purrmonster/luwak`, pinned by tag and digest, published by luwak's release workflow |
| Port | `:8791` → 8000, for Gatus on sieve, the spoken briefing from Home Assistant on cellar, and purrCafe on percolator (`./firewall`) |
| Reads | The public purrMonster repos in `config/sources.yaml`, again every night at 03:30 |
| Talks to | GitHub, Claude (the owner's own plan, 100 questions a day at most), the embedding worker; when set up, Home Assistant, Vikunja, ntfy and your mailbox; with private notes on, Forgejo and Venice |
| Data | `/srv/data/luwak`: copies of the repos, the search index and the failure log. No backup; it makes the first two again |

**Private notes are off** until you do the steps under Private notes below.

## Before the first up

1. **The image.** If the package is private, `sudo docker login ghcr.io` on grinder with a token that can only read packages.
2. **Claude.** On your own computer run `claude setup-token` and keep the result for the setup questions. It uses your
   plan, so luwak answers one Open WebUI account only.
3. **Your Open WebUI email.** Open WebUI signs in with Authelia, so it is your email in LLDAP.

4. **For the house and the briefing**. Press Enter for each one you don't have yet; that part is then off.
   What to make in each service: [luwak's list](https://github.com/purrMonster/luwak/blob/main/docs/INTEGRATIONS.md).

   | Question | From |
   |---|---|
   | `LUWAK_HASS_TOKEN` | a non-admin Home Assistant user made for luwak (section 1) |
   | `LUWAK_VIKUNJA_TOKEN` | a Vikunja token that can only read tasks (section 2) |
   | `LUWAK_NTFY_TOKEN` | not asked: made on sieve with luwak's ntfy account and carried here by `scripts/update-fleet.sh` |
   | `LUWAK_TALLY_KEY` | tabbyTally's `people.sh briefing-key`, once tabbyTally runs here (section 9) |
   | `LUWAK_MAIL_*` | your IMAP server, user name, an app password, and the senders that matter (section 10) |

## Bring-up

As `barista` in `/opt/purrbrews/nodes/grinder`, on a reviewed commit:

```bash
./setup-secrets.sh                 # asks luwak's questions; Enter skips the optional ones
sudo ./firewall.sh                 # the rules for port 8791
./compose.sh luwak up -d --wait
```

### Add a login later

Setup doesn't ask again for what you skipped. As `barista` in `/opt/purrbrews/nodes/grinder`, the first line makes it ask for all of luwak's empty ones:

```bash
sed -i -E "/^LUWAK_[A-Z_]+=('')?$/d" /opt/purrbrews/stacks/ai/luwak/secrets.env.local
./setup-secrets.sh
./compose.sh luwak up -d --wait
```

## Connect Open WebUI

At `chat.${DOMAIN}`, as the admin: Admin Panel → Settings → Connections → add an OpenAI API connection.

- **URL:** `http://luwak:8000/v1`
- **Key:** the value of `LUWAK_API_KEY`. Show it on grinder with
  `grep LUWAK_API_KEY /opt/purrbrews/stacks/ai/luwak/secrets.env.local`, and paste it nowhere else.
- **Custom header**, on this connection only: `{"X-OpenWebUI-User-Email": "{{USER_EMAIL}}"}`

In Settings → Interface, turn off everything under Generation (titles, tags, follow-ups, autocomplete, search queries). Never give
those another model: they send it the chat, and LiteLLM's model is in the cloud.

## Private notes

`luwak-private` answers from the vault in Forgejo, through a Venice model that Venice lists as private.
In this order:

1. **Two-factor on the chat page:** [Authelia's README](../../identity/authelia/README.md) → Two-factor, step 1. Then
   `./compose.sh openwebui up -d`, which closes the chat's own port to the LAN.
2. **Forgejo** runs with the vault restored, and luwak has its own user there with a read token
   ([its README](../../apps/forgejo/README.md), restore step 5).
3. **Generation is off in Open WebUI** (above).
4. **Venice:** an API key for inference only, with a spending cap, and a model from this list, or none from luwak 0.3.2 on, which has a default. luwak checks the model itself too.

   ```bash
   curl -s 'https://api.venice.ai/api/v1/models?type=text' | jq -r '.data[] | select(.model_spec.privacy == "private") | .id'
   ```

5. **Fill them in** with the commands under Add a login later. Then `sudo docker logs luwak --tail 20` shows
   "indexed vault: … passages".

- [ ] `luwak-private` is in the model list. A question about a note gets an answer that names it.
- [ ] The same question to `luwak-public` doesn't.

**One chat, one model.** Changing the model inside a chat hands it the whole chat, private answers included. Start a new one.

**Off again:** empty `LUWAK_VENICE_KEY` in `secrets.env.local`, then `./compose.sh luwak up -d`. luwak deletes its copy of the
vault and its index. Answers already given stay in Open WebUI's chats and their backups until you delete them.

## Is it working?

```bash
curl -s localhost:8791/healthz                       # {"ok":true,"version":"0.3.1"}
sudo docker logs luwak --tail 20
```

Then pick `luwak-public` in Open WebUI and ask "Which node runs Vaultwarden?". The answer should be percolator, with a
link to the note. From another account the same question gets "luwak only answers its owner."

## Things worth knowing

- **The first start** copies the repos and indexes them, so the first answers can miss some notes for a few minutes.
- **"Claude Code isn't signed in"** means the token ran out: `claude setup-token` again, then `./setup-secrets.sh`.
- **Your plan's limit** applies here too. luwak says so when it is reached.
