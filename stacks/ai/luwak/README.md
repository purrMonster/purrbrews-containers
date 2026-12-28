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
| Data | `/srv/data/luwak`: copies of the repos, the search index and the failure log. Only `people/` is backed up; it makes the rest again |

**Private notes are off** until you do the steps under Private notes below.

## Before the first up

1. **The image.** If the package is private, `sudo docker login ghcr.io` on grinder with a token that can only read packages.
2. **Claude.** On your own computer run `claude setup-token` and keep the result for the setup questions. It uses your
   plan, so Claude answers one Open WebUI account only.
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
- **Custom headers**, on this connection only. They tell luwak who is asking and which groups they are in:

  ```json
  {"X-OpenWebUI-User-Email": "{{USER_EMAIL}}", "X-OpenWebUI-User-Id": "{{USER_ID}}", "X-OpenWebUI-User-Groups": "{{USER_GROUPS}}"}
  ```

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

## The house: `purrbrews_household` only

From 0.4.0, luwak switches lights and sends Tingu only for members of LLDAP's household group, the owner too. In this order, or
the owner loses house control in the chat until it is done:

1. `./compose.sh openwebui up -d`, then sign out of the chat and in again. Admin Panel → Users → Groups now shows the group with
   its members.
2. Set the three headers above.
3. `./compose.sh luwak up -d`.

- [ ] "Turn on the corridor light" works for a member.
- [ ] After taking someone out of the group in LLDAP and a new sign-in, luwak says they aren't in the group.

Someone taken out keeps house control in the chat until they next sign in there.

## Someone else

Everyone gets a space of their own: notes, tasks, email, money and briefing. Only Venice answers them, on this node's key.
On grinder, as `barista` in `/opt/purrbrews/nodes/grinder`:

1. **They** sign in to the chat once, and make their vault and its `luwak` token in Forgejo ([its README](../../apps/forgejo/README.md),
   "A vault for someone else").
2. **The models:** Admin Panel → Settings → Models → `luwak-public` and `luwak-private` → Access → add the household group.
3. **Their briefing on the phone** (skip it if they don't want one): on sieve, a user and a hard-to-guess topic for them in
   `NTFY_EXTRA_USERS` and `NTFY_EXTRA_ACCESS`, with `luwak:<topic>:wo,<them>:<topic>:ro` ([ntfy](../../monitoring/ntfy/README.md)).
4. **Add them.** It asks for each connection; Enter leaves one off. They can type their own tokens; nothing is shown.

   ```bash
   ./compose.sh luwak exec luwak python -m luwak.people add <name>
   ```

5. `./compose.sh luwak exec luwak python -m luwak.people off <name>` stops it at once and deletes nothing. `list`, `set`, `on` and `delete` are
   there too.

- [ ] They ask `luwak-private` about one of their notes and get it. The owner asks the same and doesn't.
- [ ] "Briefing" shows their own things, or "Not connected yet".

No names in this repo: they stay in `/srv/data/luwak/people`, which the nightly backup takes along.

## Is it working?

```bash
curl -s localhost:8791/healthz                       # {"ok":true,"version":"0.3.1"}
sudo docker logs luwak --tail 20
```

Then pick `luwak-public` in Open WebUI and ask "Which node runs Vaultwarden?". The answer should be percolator, with a
link to the note. An account that wasn't added gets no answer.

## Things worth knowing

- **The first start** copies the repos and indexes them, so the first answers can miss some notes for a few minutes.
- **"Claude Code isn't signed in"** means the token ran out: `claude setup-token` again, then `./setup-secrets.sh`.
- **Your plan's limit** applies here too. luwak says so when it is reached.
