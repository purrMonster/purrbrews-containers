# meowmery

Voice memos, PDFs, photos and text from any device become notes in the owner's Obsidian vault. The vault is a Git repo in
[Forgejo](../forgejo/) on this node. How the app works and its API: [purrMonster/meowmery](https://github.com/purrMonster/meowmery).

| | |
|---|---|
| URL | `https://meowmery.${DOMAIN}`, on the LAN and the tailnet only |
| Node | grinder, optional: a routine deploy leaves it out unless asked (`--include-optional meowmery`) |
| Data | `/srv/data/meowmery` |
| Sign-in | The page: Authelia, then `MEOWMERY_OWNER` and the people added below. `/api/v1`: meowmery's own tokens |
| Memory | About 100 MB idle. Up to 3 GB while it turns speech into text |

**Never add this host to the tunnel.** `tests/test_infrastructure.py` keeps it out.

## Before the first up

1. Forgejo is up and the vault is in it ([its README](../forgejo/README.md)).
2. In Forgejo: make a user for meowmery, not an admin. Give it **Write** on the vault and nothing else. Signed in as that
   user, make a token with the scope `write:repository`. If `main` is protected, allow that user to push, or notes wait in
   a pull request.
3. On grinder, as barista:

   ```bash
   cd /opt/purrbrews/nodes/grinder
   ./setup-secrets.sh
   ./compose.sh meowmery run --rm -e HF_HUB_OFFLINE=0 worker python -m sunbeam.models   # speech models, about 2 GB, once
   ./compose.sh meowmery up -d --wait
   ```

4. On sieve: `./render-configs.sh`, then `./compose.sh pihole up -d --force-recreate`; the same for `pihole-secondary` on
   mochaPot. Recreate Gatus on sieve for its new check.

## Tokens for phones and scripts

```bash
./compose.sh meowmery exec meowmery python -m sunbeam.tokens create phone    # shown once
./compose.sh meowmery exec meowmery python -m sunbeam.tokens revoke phone
```

## Someone else (from 0.3.0)

They get a page, a queue, tokens and a vault of their own; nobody sees another's.

1. They make their vault and its `meowmery` token in Forgejo ([its README](../forgejo/README.md), "A vault for someone else").
2. On grinder. `<login>` is their Authelia login; it asks for the vault's address, `http://forgejo:3000/<login>/vault.git`, and the token,
   which isn't shown:

   ```bash
   ./compose.sh meowmery exec meowmery python -m sunbeam.people add <login>
   ./compose.sh meowmery exec meowmery python -m sunbeam.tokens create phone --person <login>   # for their phone
   ```

`off <login>` stops their page, tokens and queue at once and deletes nothing. `list`, `on` and `delete` are there too.

- [ ] They open the page and see an empty queue. A note they drop is in their vault, not the owner's.

## Is it working?

- [ ] `https://meowmery.${DOMAIN}` asks for the Authelia login, then shows the page to the owner.
- [ ] A household login that wasn't added gets "authentication required".
- [ ] `curl -s -o /dev/null -w '%{http_code}\n' -H 'Remote-User: <owner>' https://meowmery.${DOMAIN}/api/v1/projects` prints `401`.
- [ ] A text file dropped on the page is in the vault's `inbox/` within a minute, and Obsidian pulls it.
- [ ] A recorded voice memo comes back as text.
- [ ] From mobile data with Tailscale off, the address doesn't open.
- [ ] The nightly backup lists `meowmery`.

## The way back

`./compose.sh meowmery down`, before going back to a commit without this app. Notes already made stay in the vault. The
originals stay in `/srv/data/meowmery/files`.

## Not here

The linker, which asks Claude where a new note belongs, is off: it would send notes to a cloud model.
