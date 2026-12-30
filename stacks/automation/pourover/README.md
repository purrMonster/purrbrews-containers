# pourOver

Text a task in meowGram; it lands in Vikunja, filed properly. A cloud model (Gemma on
Venice, through LiteLLM) turns the message into a plan, pourOver checks it and files it with the sender's own Vikunja
token, and replies. Vikunja does everything after that: reminders (CalDAV to the phones),
repeats, sharing. Source, design and tests: [purrMonster/pourOver](https://github.com/purrMonster/pourOver).

Optional on grinder: `fleet.py deploy grinder` leaves it out unless asked
(`--include-optional pourover`).

| | |
|---|---|
| Image | `ghcr.io/purrmonster/pourover`, pinned by tag and digest, published by pourOver's release workflow |
| Pages | `pourover.${DOMAIN}`, behind Authelia; LAN and tailnet only, never the tunnel. Who has what today, and adding a task |
| Port | `:8790` → 8000, for Gatus on sieve only (`./firewall`) |
| Talks to | Vikunja (percolator), LiteLLM via `llm.${DOMAIN}` (this node; model name `pourover`), ntfy (sieve), meowGram's bot API once it exists |
| Data | `/srv/data/pourover/pourover.db` (SQLite, WAL): command log, pending confirms, queue, meowGram cursor |

## Before the first up

1. **LLM service account.** LLDAP UI → create a service account (a cat-breed name of the
   owner's choosing; its job is "pourOver's model login") with a long password, member of
   `llm_api_group` only. Authelia already lets that group through to `llm.${DOMAIN}`
   with Basic auth.
2. **Vikunja token per person.** Each person signs in to Vikunja → Settings → API tokens →
   new token with these permissions: projects (read all); labels (read all, create); tasks
   (read all, create, update, delete); tasks labels (create); tasks assignees (create).
   A token can't look up its own user id; list the ids on percolator with
   `sudo docker exec vikunja /app/vikunja/vikunja user list`.
3. **ntfy.** A topic name per person (needed: the config won't render without one) and,
   optionally, a token that may write it (sieve's ntfy). Without the token nothing is
   delivered there; replies still come back in meowGram.
4. **meowGram:** its four questions stay blank until meowGram's bots are on
   ([meowgram/README.md](../../apps/meowgram/README.md), "Bots"). Then the address is
   `https://meow.` and the domain (bot sign-in only works through the proxy, over HTTPS), the user
   and password are `bengal`'s from LLDAP, and the group is blank, so pourOver hears the lounge and
   every group a person adds `bengal` to. If they were answered blank before, delete the four
   `POUROVER_MEOWGRAM_*` lines from `secrets.env.local` first, so `./setup-secrets.sh` asks again.
   Groups need pourOver 0.1.3. Without the bot pourOver runs and answers `/inbound`, but nobody
   can text it yet.

## Bring-up

As `barista` in `/opt/purrbrews/nodes/grinder`, on a reviewed commit:

```bash
./setup-secrets.sh                 # asks the pourOver questions, renders config/users.yaml
sudo ./firewall.sh                 # the Gatus rule
./compose.sh pourover up -d --wait
```

## Is it working?

```bash
curl -s localhost:8790/healthz                       # {"status":"ok","db":true}
sudo docker logs pourover --tail 20                  # no "meowgram" thread while its URL is blank
. ../../stacks/automation/pourover/secrets.env.local
curl -s localhost:8790/inbound -H "X-Pourover-Token: $POUROVER_INBOUND_TOKEN" \
  -H 'Content-Type: application/json' \
  -d "{\"sender\":\"$POUROVER_USER_A_MEOWGRAM\",\"text\":\"what's due today\"}"
```

The last one reads Vikunja as person A and lists their tasks without changing anything.
Then one write, which proves the model path end to end (it calls Venice):

```bash
curl -s localhost:8790/inbound -H "X-Pourover-Token: $POUROVER_INBOUND_TOKEN" \
  -H 'Content-Type: application/json' \
  -d "{\"sender\":\"$POUROVER_USER_A_MEOWGRAM\",\"text\":\"pourover test task tomorrow 9am\"}"
```

The reply names the project, the due time and the reminder; the task is in Vikunja with the
`pourover` label. Remove it with `undo` (same call, text `undo`, then `yes`).

## The pages

`https://pourover.${DOMAIN}` shows both people's tasks for today and later. Authelia asks for the
login; Traefik passes the name on in `Remote-User` and adds `POUROVER_WEB_TOKEN` (made by
`./setup-secrets.sh`), without which pourOver answers 401. The login name has to equal that
person's meowGram username, or pourOver answers "doesn't know you yet" (403).

```bash
curl -s -o /dev/null -w '%{http_code}\n' localhost:8790/                          # 401: no way in by the port
curl -s -o /dev/null -w '%{http_code}\n' -H 'Remote-User: x' localhost:8790/      # 401: a name alone isn't enough
```

Then `https://pourover.${DOMAIN}` from the Mac and a phone, as each person: your own name reads "You".
To turn the pages off, empty the token (`POUROVER_WEB_TOKEN=`) and `./compose.sh pourover up -d`.

## Things worth knowing

- **LiteLLM or Venice down, or the key's spending cap reached:** messages that need the model wait in the queue (6 h), a
  message with a time goes straight to Inbox, and queued results arrive on ntfy.
- **401 from the model** means the service account or its password is wrong, or it isn't in
  `llm_api_group`. pourOver says so in its reply instead of queueing.
- **Deletes** only ever touch the sender's own tasks, and only after a "yes".
