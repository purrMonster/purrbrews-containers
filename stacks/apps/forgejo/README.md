# Forgejo

A private Git server. It holds the meowmery vault (the owner's Obsidian notes) with its full history.
Obsidian on the Mac and phone syncs with it, and luwak reads the vault from it with a read-only token.

| | |
|---|---|
| URL | `https://git.${DOMAIN}`, on the LAN and the tailnet only |
| Node | grinder, optional: a routine deploy leaves it out unless asked (`--include-optional forgejo`) |
| Data | `/srv/data/forgejo` (`gitea/gitea.db`, `git/repositories`) |
| Sign-in | Forgejo's own accounts. No Authelia: Git clients can't follow a login page |
| Settings | All in the compose file; Forgejo writes them into its `app.ini` at each start |

**Never add this host to the tunnel.** `tests/test_infrastructure.py` keeps it out.

## Restore from the old VM (once)

The data comes from `meowmery-export-2026-12-17`. Only its `srv/meowmery/forgejo` folder is copied. The export
also holds other passwords and keys; those stay on the Mac.

1. **On the Mac**, in the folder that holds the unpacked export:

   ```bash
   COPYFILE_DISABLE=1 tar -C meowmery-export-2026-12-17/srv/meowmery -czf - forgejo \
     | ssh barista@<grinder's address> 'umask 077; cat > ~/forgejo-restore.tgz'
   ```

   Keep `COPYFILE_DISABLE=1`: without it the Mac adds `._` files, which Git reads as broken branches.

2. **On grinder**, as barista. The first line must print "nothing there yet"; if it doesn't, stop.

   ```bash
   sudo test -e /srv/data/forgejo && echo "STOP: data exists" || echo "nothing there yet"
   sudo tar -C /srv/data --no-same-owner -xzf ~/forgejo-restore.tgz
   sudo chown -R 1500:1500 /srv/data/forgejo && sudo chmod 750 /srv/data/forgejo
   cd /opt/purrbrews/nodes/grinder && ./compose.sh forgejo up -d --wait
   ```

3. **New name in DNS:** on sieve, `./render-configs.sh`, then `./compose.sh pihole up -d --force-recreate`; the same
   for `pihole-secondary` on mochaPot. Recreate Gatus on sieve for its new check.
4. **Replace what the old VM knew.** Sign in as the admin with the old password (in the export's `secrets` folder), then:
   - Settings → Account: a new password. Settings → Security: two-factor, if it isn't on.
   - Settings → Applications: delete every old token. Make new ones for the Mac and the phone.
   - Site administration → Users: a new password for the bot account, and delete its tokens.
5. **luwak's token:** make a user for luwak, not an admin. Add it to the vault as a collaborator with **Read**. Signed in
   as that user, make a token with the scope `read:repository` only.
6. When all the checks below pass: `rm ~/forgejo-restore.tgz`.

## Is it working?

- [x] `https://git.${DOMAIN}` asks for a login, and shows nothing without one: 2026-12-24.
- [x] The vault's newest commit is `7bec6e6`: seen in a full clone, 2026-12-24. (Its pull request 4 still open: not looked at.)
- [ ] `sudo docker exec -u git forgejo git -C /data/git/repositories/roastmaster/vault.git fsck --no-dangling` prints no errors.
- [x] Obsidian on the Mac pulls, and an edit pushed from it shows up on the site: a test note and its deletion both arrived, 2026-12-24.
- [ ] luwak's token can clone the vault and is refused when it pushes.
- [ ] From mobile data with Tailscale off, `https://git.${DOMAIN}` doesn't open.
- [ ] The nightly backup lists `forgejo`, and one note comes back from it.

## The way back

`./compose.sh forgejo down`, before going back to a commit without this app. The export on the Mac is untouched, so the
restore can be repeated. Once new notes exist, copy `/srv/data/forgejo` first.

## Not here

The dashboard, drop zone and voice notes are their own app, [meowmery](../meowmery/). The nightly repo sync and the note linker
send vault notes to Claude, so they stay off until the owner asks for them.
