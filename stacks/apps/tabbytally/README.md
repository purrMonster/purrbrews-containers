# tabbyTally

A ledger that builds itself from bank alert emails: payments, balances for the coming weeks, due dates and limits. luwak
takes the money lines of its morning briefing from here. Source and docs:
[purrMonster/tabbyTally](https://github.com/purrMonster/tabbyTally).

Optional on grinder: `fleet.py deploy grinder` leaves it out unless asked (`--include-optional tabbytally`).

| | |
|---|---|
| URL | `https://tabbytally.${DOMAIN}`, on the LAN and the tailnet only; no direct port |
| Data | `/srv/data/tabbytally`: `db` (PostgreSQL) and `keys` (made on first start) |
| Sign-in | Authelia (OIDC), for accounts connected to it, or its own usernames and passwords |
| Memory | About 180 MB in all, measured empty |
| Talks to | The mailboxes people connect, over IMAP; meowGram, once its bot is set. No AI model |

**Never add this host to the tunnel.** `tests/test_infrastructure.py` keeps it out.

## Bring-up

The image is public on GHCR (checked 2026-12-25), so grinder needs no login to pull it. The owner asked for a
private image on 2026-12-24, but GitHub doesn't let a package that was once public go private again; its code is the
public tabbyTally repository, so nothing extra is exposed. A private image would need a new package name. A token
from an earlier `sudo docker login ghcr.io` on grinder does no harm. Then, as `barista` in `/opt/purrbrews/nodes/grinder`, on a reviewed commit:

```bash
./compose.sh tabbytally up -d --wait
./compose.sh tabbytally run --rm --no-deps setup people add     # asks for a username, a name and a password
```

On sieve: `./render-configs.sh`, then `./compose.sh pihole up -d --force-recreate`; the same for `pihole-secondary` on
mochaPot. Recreate Gatus on sieve for its new check.

Then sign in and connect a mailbox under Settings, Mailboxes, with an app password. Under Ahead, type each account's
balance and add the bills. Without a typed balance the briefing has no balance line.

## Signing in

Authelia and the app's own passwords both work; the password is the way in if Authelia is down. Only people who are already in
the app get in: Authelia never makes an account here (`OIDC_SIGNUP` stays off). To connect somebody, once, as `barista` in
`/opt/purrbrews/nodes/grinder`:

```bash
./compose.sh tabbytally run --rm --no-deps setup people                  # who is there, and how they sign in
./compose.sh tabbytally run --rm --no-deps setup people oidc USERNAME    # USERNAME has to be the one in Authelia too
```

Then they choose "Sign in with Authelia" on the sign-in page. That first time ties their existing account, with everything in
it, to their Authelia account; the password stays. `people oidc USERNAME --off` undoes it, and signs them out.

The secret is made on percolator and carried here by `scripts/update-fleet.sh`. Without it the app starts with passwords only.
meowGram's private chats (tabbyTally 0.9.0, meowGram 3.2.0) need this: both apps then know a person by Authelia's id.

## The key for luwak

```bash
./compose.sh tabbytally run --rm --no-deps setup people briefing-key USERNAME          # shown once
./compose.sh tabbytally run --rm --no-deps setup people briefing-key USERNAME --off    # stops it
```

It opens `/api/briefing` and nothing else. In luwak's settings the address is `http://tabbytally:8790`: both are on this
node, and the `https` address doesn't work from a container here, because the firewall only lets the LAN reach Traefik.

## Messages

tabbyTally can say in meowGram that payments need a bill or a note, or that a limit is passed: a count and a link, never a
shop or an amount. Each person gets it in a private chat with `toyger`, which meowGram opens with the first message. That
needs three things: the person is connected to Authelia here ("Signing in") and has signed in that way once, they have
opened meowGram once, and meowGram's bots are on (`stacks/apps/meowgram/README.md`, "Bots").

`./setup-secrets.sh`, or `scripts/update-fleet.sh` when it offers it, asks for the bot's name, its password and a group. The
group can stay blank. To answer by hand, in `/opt/purrbrews/nodes/grinder`:

```bash
./setup-secrets.sh
./compose.sh tabbytally up -d --wait
```

Then each person switches the messages on under Settings, Reminders. They come between 8:00 and 23:00. A private message is
never sent to a shared room instead: if meowGram has no chat for the person, or they left it, Settings says so.

**Connect a person before they switch the messages on.** For somebody with only a password here, the messages go to the
lounge, where the household reads them, with their name. To send those to a group instead: once `toyger` is known to
meowGram (its "Bots", step 5), add it to the group there, set `TABBYTALLY_MEOWGRAM_CHANNEL` in this folder's
`secrets.env.local` to the group's id, and run the second command.

A question answered blank counts as answered. To be asked again, delete the `TABBYTALLY_MEOWGRAM_` lines from this folder's
`secrets.env.local` and run the same two commands. Answering blank then is also how to switch the messages off for everyone.

## Is it working?

- [ ] `https://tabbytally.${DOMAIN}` shows the sign-in page, and from mobile data with Tailscale off it doesn't open.
- [ ] Settings, Mailboxes shows "Latest" beside each mailbox, with a time in the last few minutes.
- [ ] From luwak's container the key gets 200 on `/api/briefing` and 401 on `/api/entries`:

      sudo docker exec luwak python -c "import os,httpx; k={'Authorization':'Bearer '+os.environ['LUWAK_TALLY_KEY']}; print([httpx.get('http://tabbytally:8790/api/'+p,headers=k).status_code for p in ('briefing','entries?month=2026-12')])"

- [ ] `sudo ./backup.sh plan` lists `tabbytally`.

## Restore

With the node's files back, `keys` included, and `db` empty:

```bash
./compose.sh tabbytally up -d --wait
./compose.sh tabbytally stop web worker reader
sudo cat /srv/dumps/grinder/tabbytally/tabbytally.pgdump | sudo docker exec -i tabbytally-postgres pg_restore -U postgres -d tabbytally --clean --if-exists
./compose.sh tabbytally up -d --wait
```

## Updating

`scripts/update-fleet.sh --apply --node grinder --only tabbytally`, from the Mac. An older image doesn't start on a newer
database, so the script takes a dump first and keeps it on grinder in `/root/purrbrews-update/<time>/tabbytally/`; without a
fresh dump it changes nothing. It prints that folder. (The nightly dump is overwritten every night.)

## The way back

From 0.10.1 to 0.10.0 no copy is needed, because the database is the same: revert the pull request that moved the pin, merge
that, and run the update again. The rest of this section is for a version that changed the database.

`update-fleet.sh --back` leaves this app alone, because its database has changed. By hand, as `barista` on grinder: go to the
commit before the update, then put the copy into a new, empty database. What was recorded since the copy is lost; the emails
are read again. The first command shows the copies; put the right folder in `COPY`.

```bash
sudo ls /root/purrbrews-update
COPY=/root/purrbrews-update/<time>/tabbytally/tabbytally.pgdump
sudo ls -l "$COPY"
```

Only if that shows the file:

```bash
cd /opt/purrbrews/nodes/grinder
./compose.sh tabbytally stop web worker reader
git -C /opt/purrbrews checkout --detach <commit before the update>
sudo docker exec tabbytally-postgres dropdb -U postgres --force tabbytally
sudo docker exec tabbytally-postgres createdb -U postgres tabbytally
sudo cat "$COPY" | sudo docker exec -i tabbytally-postgres pg_restore -U postgres -d tabbytally --exit-on-error
./compose.sh tabbytally up -d --wait
```

Then revert the pull request that moved the pin, or the next update brings the new version again.

To remove the app, `./compose.sh tabbytally down` before going back to a commit without it.

## Things worth knowing

- **Assistants** can read a person's ledger at `https://tabbytally.${DOMAIN}/mcp` with a key from Settings, Assistants. Read
  only, and only from the LAN or the tailnet. What an assistant reads goes to the company that runs its model. Authelia in
  front of this host would turn those keys away.
- **The app's own `backup.sh` and `people.sh`** aren't used here. The node's backup makes the copies, so the app says where
  to look instead of checking them.
