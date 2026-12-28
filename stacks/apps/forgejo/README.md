# Forgejo

A private Git server. It holds the meowmery vault (the owner's Obsidian notes) with its full history. Everyone else in the
household can have an account and a vault of their own.
Obsidian on the Mac and phone syncs with it, and luwak reads the vault from it with a read-only token.

| | |
|---|---|
| URL | `https://git.${DOMAIN}`, on the LAN and the tailnet only |
| Node | grinder, optional: a routine deploy leaves it out unless asked (`--include-optional forgejo`) |
| Data | `/srv/data/forgejo` (`gitea/gitea.db`, `git/repositories`) |
| Sign-in | People: "Sign in with Authelia" on Forgejo's login page, for the household and admin groups. Git, Obsidian, luwak and meowmery: tokens made in Forgejo |
| Secrets | `FORGEJO_OIDC_CLIENT_SECRET`, carried from percolator |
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

## Sign in with Authelia (once)

Nothing here changes an account, a note or a token that exists already, and the old password keeps working.

1. **Back up first**, on grinder: `sudo ./backup.sh dump && sudo ./backup.sh files`.
2. **Update** with `scripts/update-fleet.sh`. It makes the client's secret on percolator, reloads Authelia, and carries the secret
   to grinder.
3. **The button**, on grinder as barista:

   ```bash
   /opt/purrbrews/stacks/apps/forgejo/sign-in.sh     # ends with a line "Authelia  OAuth2  true"
   ```

4. **The owner joins the old account to Authelia, before anyone presses the button.** Sign in with the old name and password. Then
   Settings → Security → Linked accounts → Authelia. From now on the button opens the old account with the vault in it. Without this
   step the button makes a second, empty account.

Keep the old password in the password manager: it is the way in when Authelia is down.

## A vault for someone else

They do steps 1 to 3 themselves, so nobody else sees their tokens.

1. Open `https://git.${DOMAIN}` and choose "Sign in with Authelia". That makes their account, named after their Authelia login.
2. New repository: name `vault`, with "Initialize repository" on. The default branch must be `main`.
3. Settings → Applications → New access token, twice. Both with "Specific repositories" and only their vault picked:
   - `meowmery`, with repository "Read and write"
   - `luwak`, with repository "Read"
4. On grinder, meowmery and luwak ask for the vault's address (`http://forgejo:3000/<login>/vault.git`) and one of the tokens, typed
   without showing ([meowmery](../meowmery/README.md), [luwak](../../ai/luwak/README.md)).

**Who can see it.** Other people get "not found". A Forgejo **admin can open everyone's vault**, and so can that admin's tokens, which
is how Forgejo works. Whoever runs grinder can read its disk too.

**Someone leaves.** Taking them out of the group in LLDAP stops the button, not their tokens. In Forgejo: Site administration → Users →
their account → "Suspended account". That stops their tokens too, at once.

**"Forbidden" after the button** means another account already has that name or email. If it is theirs, they sign in with its password and
link it (step 4 above).

## Is it working?

- [ ] `https://git.${DOMAIN}` asks for a login, and shows nothing without one.
- [ ] "Sign in with Authelia" opens the owner's old account, and the vault is there.
- [ ] A second person gets an account of their own, and `https://git.${DOMAIN}/roastmaster/vault` says "not found" to them.
- [ ] The vault's newest commit is `7bec6e6`, from 15 December 2026, and its pull request 4 is still open.
- [ ] `sudo docker exec -u git forgejo git -C /data/git/repositories/roastmaster/vault.git fsck --no-dangling` prints no errors.
- [ ] Obsidian on the Mac pulls, and an edit pushed from it shows up on the site.
- [ ] luwak's token can clone the vault and is refused when it pushes.
- [ ] From mobile data with Tailscale off, `https://git.${DOMAIN}` doesn't open.
- [ ] The nightly backup lists `forgejo`, and one note comes back from it.

## The way back

**From the Authelia button only:** Site administration → Identity & access → Authentication sources → Authelia → switch it off. The old password still works.

`./compose.sh forgejo down`, before going back to a commit without this app. The export on the Mac is untouched, so the
restore can be repeated. Once new notes exist, copy `/srv/data/forgejo` first.

## Not here

The rest of meowmery (the dashboard and drop zone, voice notes, the nightly repo sync, the note linker) needs its own
published image first. The last two send vault notes to Claude, so they stay off until the owner asks for them.
