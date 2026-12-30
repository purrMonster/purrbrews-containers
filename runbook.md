# purrBrews runbook

Dated decisions for this repo, newest first, and the Backlog. Each entry says
what, why, and how to undo it. Rules for writing here are in
[AGENTS.md](AGENTS.md): one writer at a time; new entries go below the Backlog;
a box is ticked only with the evidence on the same line.

This runbook starts with the rebuild after the house move. Everything before
2026-11-16 is in [`deprecated/runbook.md`](deprecated/runbook.md), unedited:
when a comment in the code says "runbook, 2026-09-…" or "2026-10-…", it means
that file.

## Backlog / open items

Order follows [docs/migration-plan.md](docs/migration-plan.md).

**To decide (owner)**

- [x] Confirm or change the proposals in the 2026-11-16 entry below (P1 to P9): all confirmed (owner, 2026-11-17)
- [x] Restore or start empty, app by app (plan, phase 0): every app starts empty (owner, 2026-11-17)
- [ ] The cloud provider and model behind LiteLLM, and a spending limit on its key (phase 8). Still open; LiteLLM now takes any OpenAI-compatible endpoint until then (owner, 2026-11-17)
- [x] Voice: engines on all three ThinkCentres (phase 9) (owner, 2026-11-17)
- [x] Review branch `claude/stack-rebuild`: approved (owner, 2026-11-17). Push and merge still to be done

**Phase 0: save what exists**

- [x] Back up what is needed from the old nodes: done, by the owner's own means (owner, 2026-11-17). Not seen by Claude; nothing is restored from it in this plan
- [x] An old restic repository: not needed, every app starts empty; phase 5 makes a new one (owner, 2026-11-17)

**Phase 1: foundations**

- [x] Do the ThinkCentres boot from the 128 GB M.2 SATA drives? No (owner, 2026-11-18). Disks re-planned: see the 2026-11-18 entry
- [x] A ThinkCentre boots from a 2.5" SATA SSD: yes (owner, 2026-11-18 23:22 IST)
- [x] The x360s' USB Ethernet adapters come up under Debian: yes (owner, 2026-11-18 23:22 IST). That the derived MAC sticks to them is checked in the rehearsal (payload's network step)
- [x] The x360s have two memory slots each, so grinder's 16 GB fits as two sticks (owner, 2026-11-18 23:23 IST)
- [x] The drives as planned in `docs/hardware.md` (owner, 2026-11-18 23:33 IST: "the count is okay as is for now"); not listed by label. If one turns out different at install, the table changes then
- [x] The router's address, and that its DHCP turns off: `192.168.1.1` (matches `GATEWAY` in stacks/fleet.env), and yes, it can be turned off (owner, 2026-11-18 23:23 IST). It stays on until sieve takes over in phase 2
- [x] The router's DHCP pool is `192.168.1.33`–`.249` (owner, 2026-11-18 23:40 IST): clear of the nodes' `.10`–`.14`, so sieve can take `.10` while the router still hands out leases
- [x] percolator and grinder surveyed (owner's script, 2026-11-23 entry): disks as installed, one stick in percolator so far
- [ ] purrbrews-bootstrap running on americano with americano's key in it (owner)
- [x] W1: the payload is written (`payload/`, 2026-11-18). Tests run four of its steps as root; none of it has run on a machine yet
- [x] Serve the payload from americano: purrbrews-bootstrap 1.1.0 in `~/Desktop/Tools/purrbrews-bootstrap`, the payload from a deployment checkout of main in `~/Desktop/Tools/purrbrews-containers`. `/files/SHA256SUMS` lists README.md, lib/fleet.sh and lib/net-apply.sh with main's hashes (owner's output, compared 2026-11-19 00:02 IST)
- [x] americano's address: set by hand on the Mac to `192.168.1.15`, outside the router's old pool (`.33`+) and Pi-hole's (`.50`+), so no DHCP server can hand it out; no reservation needed (owner, 2026-11-19 10:52 IST)
- [ ] Rehearse one fresh machine through the one-liner, twice. sieve holds nothing yet, so sieve is the rehearsal (owner, 2026-11-18). First run passed (owner's output, 2026-11-19 00:33 IST):
  - hostname `sieve`; `/opt/purrbrews/.env` has `NODE=sieve`, `NODE_IP=192.168.1.10`, `TZ=Asia/Kolkata`, `PUID`/`PGID` 1000;
  - `enp0s31f6` at `192.168.1.10/24` with the derived MAC `02:33:68:72:0b:17` (matches `scripts/fleet-macs.sh`), default route via `192.168.1.1`;
  - sshd: `passwordauthentication no`, `permitrootlogin no`, `allowusers barista`;
  - UFW active, 22/tcp from `192.168.1.0/24` only;
  - Docker 29.10.0 and Compose v5.8.0; barista not in the `docker` group, as designed (`sudo docker`);
  - `purrbrews-bootstrap-sync.timer` and `purrbrews-pull.timer` scheduled;
  - checkout at main, f9f144c.

  Still to see: the second run of the same command, changing nothing
- [ ] Close the open Dependabot PRs once this branch is merged; they target the old paths (owner)
- [x] First CI run on this layout: `tests` passed on PR #92's head c024bd3, including the root-only run (checked 2026-11-17 16:25 UTC)
- [x] OpenCloud to 9.1.1, the production line (owner asked, 2026-11-17; notes read, `docs/image-updates-2026-11.md`)
- [x] n8n 3.x, no longer needed: n8n left the fleet (PR #225, merged 2026-12-28). Was: only betas so far (2.48.4 is the newest stable); move once a stable 3.x is out, planned for early December. Check its SSRF list against tailnet addresses (`docs/image-updates-2026-11.md`)
- [ ] OpenCloud 9.1: check the custom CSP lets Excalidraw, Apollon and previews load (phase 8, on grinder)

**Phases 2 and 3: sieve, cellar** (phases renumbered 2026-11-22: backups are now 4, before percolator)

- [x] sieve: secrets set (`./setup-secrets.sh`: only `RESTIC_PASSWORD` left, for phase 5) and firewall applied: DNS 53 from the LAN, DHCP 67 from anywhere, the UIs from `proxy` only, voice from `192.168.1.13` only (owner's `ufw status`, 2026-11-19 00:51 IST)
- [x] sieve: Unbound and Pi-hole answer DNS with DNSSEC validation. From sieve: `debian.org` NOERROR; `dnssec-failed.org` SERVFAIL, and with `+cd` it resolves (96.99.227.255), so validation is what refuses it (owner's output, 2026-11-19 00:52 IST). From americano across the LAN, `debian.org` resolves the same (2026-11-19 00:53 IST)
- [x] sieve: DHCP handed over. The router's DHCP is off; Pi-hole's `dhcp.active` is `true`, it listens on `0.0.0.0:67`, range `192.168.1.50`–`.250`, router `192.168.1.1` (owner's output, 2026-11-19 10:51 IST); devices get their leases from it (owner, 10:58 IST). `enable-dhcp.sh` itself failed on `KeyError: 'LAN_CIDR'` before changing anything; fixed (it now reads fleet.env), with a test. Pi-hole had in fact served DHCP since its first start the night before, beside the router's: its compose always enables it, and the plan wrongly said "DNS only" (corrected)
- [x] sieve: a test alert reached the phone (Android, the ntfy app on `https://ntfy.<domain>` as barista, topic `purrbrews-alerts`; owner, 2026-11-19 12:07 IST). Getting there:
  - Pi-hole answered app names with Cloudflare's addresses until it was recreated (`./compose.sh pihole up -d`); after that `dig @127.0.0.1 ntfy.<domain>` gave `192.168.1.10` (11:19 IST). Why the first start lacked them isn't known; Gatus's "pihole local override" check will catch a repeat once Gatus runs;
  - the phone's Android **Private DNS** sent lookups past Pi-hole; turned off (owner). The router's IPv6 DHCP and DNS are off too (owner). The Mac had `1.1.1.1` as its second DNS server; to be replaced with `192.168.1.13`. Notes in `stacks/network/pihole/README.md`, "Handing over DHCP"
- [x] IPv6 on Tata fiber (new since ACT's IPv4-only CGNAT): sieve has no global IPv6 address (`ip -6 addr show scope global` empty, owner's output 2026-11-19 12:11 IST), as the payload intends (`ipv6.method disabled`), so its `[::]` listeners (22, 53, 80, 443) are unreachable over IPv6. The router's IPv6 DHCP and DNS are off (owner). Still worth a look: the Humax's IPv6 firewall blocks inbound, for the household's own devices (owner)
- [ ] sieve: Gatus running with the `GATUS_WATCH_*` switches off (after `git pull` and `./setup-secrets.sh`), its log clean, and its "pihole local override" check green
- [x] cellar set up (owner's output, 2026-11-23 19:48–20:27 IST): ThinkCentre M710q, i3-7100T with AVX, 16 GB (2 × 8 GB Hynix, 2400 MT/s), UEFI. Debian 13 went onto a 256 GB SATA SSD in the 2.5" bay (the planned spare) rather than the NVMe; kept, with the whole 1 TB NVMe as `/srv` (ext4, label `srv`, in fstab; 938 GB). NVMe SMART passed, 0% used. Intel Bluetooth present (for Home Assistant). The onboard NIC reports the placeholder MAC `88:88:88:88:87:88`; the payload's own MAC covers it. After the one-liner: hostname `cellar`, `192.168.1.12`, checkout in place (20:27 IST)
- [x] cellar: `sudo` said "unable to resolve host cellar": 127.0.1.1 still named the install-time `debian`. Fixed by hand; the payload now rewrites that line (commit, 2026-11-23)
- [x] cellar: Komodo up (Core v2.3.4, admin `barista` created, serving on 9120; 20:39 IST); Scrutiny watching both disks (`DISK_DEVICE=/dev/nvme0`, `DISK_DEVICE_2=/dev/sda`; owner, 20:46 IST); Traefik up, no errors in its log, `acme.json` written (28 KB; 20:50 IST)
- [x] sieve's agents registered with cellar: `komodo-periphery` (with cellar's `core.pub`) connected in Komodo; `scrutiny-collector` showing sieve's SSD after a run by hand (owner, 2026-11-23 21:00 IST). Phase 3 done
- [ ] sieve: `sudo ./firewall.sh` again for the voice rules from cellar (`192.168.1.12`), then delete the three from `192.168.1.13` (`sudo ufw status numbered`, `sudo ufw delete <n>`): Home Assistant moved (2026-11-22 entry). Still there on 2026-12-27 (whisper, piper, voice satellite, mDNS; owner's verify run). `--prune-firewall` kept them because it matched by label only, and the label didn't change with the source; since PR "update: prune rules whose source moved" (2026-12-27, Claude; tests only, not run on sieve) `update-fleet.sh --apply --prune-firewall` lists and removes them

**Phase 4: backups**

- [x] W2: the repository's SFTP account on cellar (`restic/repo-setup.sh`); hub scripts and README without roastery; tests extended. Written and run against a real sshd in the sandbox (2026-11-18 entry); not yet on cellar
- [x] The repository account's name: `burmilla` (owner, 2026-11-18); in `BACKUP_REPOSITORY`, `stacks/fleet.env`
- [x] On cellar before phase 4: `/srv` on the NVMe (`findmnt /srv`: `/dev/nvme0n1p1`, 938 GB; owner's output, 2026-11-23 21:18 IST), then `repo-setup.sh --check` (the 21:28 line below)
- [x] A new repository: repository `076d6cf0` opens (restic version 2), snapshots in it from 2026-11-23 21:41 IST
- [x] Restic password and the two crypt values copied off the fleet (owner, 2026-11-24 22:10 IST: "done"; where not recorded here). Not in Vaultwarden, by design (its data is inside the repository)
- [ ] The same three into the recovery kit's vault (`fill-vault.sh` on americano), when the sticks are ready
- [x] cellar: `backup.sh install`, secrets generated, `repo-setup.sh --check` showed `burmilla` chrooted to `/srv/backup` with cellar's key (2026-11-23 21:28 IST); repository opened, and cellar's first files snapshot saved (`89716cdf`, 21:41 IST)
- [x] cellar's first `enable` stopped on "dump failed" (persianPerch's optional SQLite not there), and sieve's doctor failed on NetAlertX (never started). Fixed in #112 (apps never started are left out with a note). After the pull both `enable`s passed (owner's output, 2026-11-23 22:00 IST): cellar doctor "All good", Komodo dump, snapshot `7a6a674b`, all six hub timers on; sieve doctor "All good", Pi-hole and ntfy dumps, snapshot `60363a10`, timer on. Left out as not started: homeassistant, smb, persian-perch (cellar); cloudflared, netalertx (sieve)
- [x] sieve's dumps did **not** reach cellar at first: rsync said "Unable to create partial-dir … discarding completed file" for both, exited 0, and the night said OK. Confirmed on cellar (owner's output, 22:18 IST): rsync 3.5.0; `/srv/dumps/sieve` holds empty `ntfy/` and `pihole/` and a stray `.rsync-partial/`, no files. The cause in rsync itself isn't pinned down; the two options are what the push no longer uses, and `--delete` clears the stray folder on the next push. The push now drops both options and fails on anything rsync says on stderr (branch `backup-push-fix`, test with rrsync); then `sudo ./backup.sh push` on sieve and check the files on cellar Fixed in #113 (merged 2026-11-23 22:19 IST); after it, cellar's `/srv/dumps/sieve` holds `pihole/gravity.sql.gz` (575 KB) and `ntfy/users.sql.gz`, and the stray `.rsync-partial/` is gone (owner's listing, 22:20 IST)
- [x] First night clean (`check-freshness.sh` on cellar, owner's output, 2026-11-24 19:09 IST): cellar and sieve files and dumps ok (16–17 h), every timer fired; STALE only for the three nodes not built and for Drive (not set up then). The STALE alerts for nodes not yet built stay (owner: not worth changing)
- [x] A second clean night (`check-freshness.sh` on cellar, owner's output, 2026-11-25 08:03 IST): cellar, sieve **and percolator** (its first night) files and dumps ok (5–6 h), Drive ok (4 h); STALE only grinder and mochaPot, not built. Phase 4 done but for the recovery kit's vault and the HDDs' SMART tests
- [x] sieve and cellar: install, keys, doctor, one nightly by hand, enable (the 2026-11-23 22:00 line above); every later node the same in its own phase
- [x] Google Drive copy: own OAuth client, `drive-setup.sh`, first `drive-sync` by hand (owner, 2026-11-24 21:57 IST: "done"; no output seen by Claude)
- [x] Restore test passed from the repository and from Drive, `--host sieve` (owner, 2026-11-24 22:06 IST: "Restore test passed (repo)", "Restore test passed (drive)")
- [ ] Long SMART self-test on both old HDDs before they hold the offline copies
- [x] W3: the recovery kit rebuilt from americano (`recovery/`, docs/recovery-kit.md). Written; a full download-and-verify and a build onto two stand-in sticks passed in the sandbox (2026-11-18 entry). Not yet on a real stick or a Mac
- [ ] flask, the owner's part, once the new repository's keys exist: Ventoy on stick B (from Linux), `./make-flask.sh` on americano with both sticks, the vault (`fill-vault.sh`), the paper, then one boot of each stick on a ThinkCentre with the cable out (owner)
- [ ] First run of `make-flask.sh` and `fill-vault.sh` on americano itself: they were written for macOS's bash 3.2 and tested only on Linux's bash 5 (sandbox, 2026-11-18). A `--prepare` on the Mac settles it

**Phase 5: percolator, ingress and identity**

- [x] percolator set up by the payload: hostname `percolator`, `192.168.1.11`, 7.7 GiB (one stick), `127.0.1.1 percolator` written by the payload's new hosts step (owner's output, 2026-11-24 22:29 IST). `setup-secrets.sh` done; only `RADICALE_LDAP_READER_PASSWORD` left (needs `scottishfold`)
- [ ] percolator's second RAM stick (ChannelB empty)
- [ ] The Seagate HDD out of percolator's bay (owner, later: "leave it for now"); it's one of the two offline copies. Long SMART test when it's out
- [x] CrowdSec with the Traefik bouncer registered (`cscli bouncers list`: `traefik`, valid, pulling; owner's output, 2026-11-24 23:04 IST); traefik-ingress with no errors in its log and `/srv/data/traefik/letsencrypt/acme.json` written (16 KB, 23:02 IST)
- [x] Purelymail app password in place (owner); mail relay up (Postfix 3.11.7, opendkim, rspamd running, 23:05 IST) and a test message from `purrBrews@` received (owner, 23:14 IST)
- [x] LLDAP up (v0.6.3; admin and `lldap_strict_readonly` created on first start); `lldap-bootstrap.sh` created `purrbrews_admins`, `purrbrews_household` and `barista` in both (owner's output, 23:14 IST). It had to be run with `bash`: committed without the executable bit (fixed on branch `runbook-dumps-landed`, with a test). `https://lldap.${DOMAIN}` signs in (owner, 23:31 IST)
- [ ] `barista`'s email in LLDAP: set to `barista@${DOMAIN}` by the bootstrap; change it if that mailbox doesn't exist (Authelia's resets go there) (owner)
- [ ] **Open bug:** signing in to `https://komodo.${DOMAIN}` (cellar) through Authelia doesn't work (owner, 2026-11-24 23:31 IST): the browser gets Komodo's own login page, so cellar's Traefik isn't applying the Authelia middleware to that route at all (no redirect). Parked until every container is up (owner, 23:40 IST: failures go here and are tackled then). Not looked into: Authelia's log, whether the redirect to `authelia.${DOMAIN}` happens, cellar's `FORWARD_AUTH_CLIENTS` and Traefik middleware, and whether sieve's Pi-hole was re-rendered for the new names are the first things to check
  2026-12-28: likely superseded. Komodo signs in with Authelia over OIDC since PR #161 (merged 2026-12-26), and its route carries the ForwardAuth middleware. The 2026-11-24 symptom fits a browser already signed in to Authelia (ForwardAuth passes silently). Done when `curl -s -o /dev/null -w '%{http_code}' https://komodo.${DOMAIN}/` answers 302 (a 200 is the real bug), and Komodo's *Login with Authelia* works (owner)
- [ ] Service accounts: `scottishfold` (Radicale's reader, `lldap_strict_readonly` only) before Radicale; `pixiebob`, `sphynx` and the `llm_api_group` accounts with their apps
  2026-12-28: partly. `korat` (Authelia's bind) and one LLDAP group per bot job are in (PRs #182, #183); the planned bots are named in `stacks/identity/lldap/README.md`. Which exist in LLDAP isn't recorded here: `scripts/check-users.sh` output would settle it
- [x] percolator's backups on: `install`, its key line in cellar's `backup.keys`, `repo-setup.sh` and `dump-store-setup.sh` on cellar, `enable` (owner, 2026-11-24 23:39 IST); its first night's files and dumps ok in `check-freshness.sh` (2026-11-25 08:03 IST)
- [x] percolator's `komodo-periphery` and `scrutiny-collector` up, added in Komodo (owner, 23:39 IST: "done")
- [ ] percolator: `homepage`

**Phases 6 to 8: the apps**

- [x] percolator's household apps up together, empty (owner chose all at once over one a night: they hold nothing yet): radicale, vaultwarden, mealie, vikunja, meowgram, actualbudget, freshrss, purrcafe all `up`, no container restarting or unhealthy; 2.0 GiB used of 7.7, no swap in use, 9.3 GB of 225 GB on `/` (owner's output, 2026-11-25 08:09 IST)
- [x] Each household app's first visit (owner, 2026-11-25 10:11 IST): all eight up and loading
- [ ] **Open:** Radicale doesn't go through Authelia and asks for a username and password (owner, 2026-11-25). Likely by design: its README says ForwardAuth would break DAV clients (phones), so it checks LLDAP itself with basic auth, through `scottishfold`. But `barista` with its LLDAP password **also fails** (owner, 2026-11-25 10:19 IST), so this is a real bug. First checks: `./compose.sh radicale logs` for LDAP bind or search errors; that `scottishfold`'s password in `apps/radicale/secrets.env.local` matches LLDAP and `render-configs.sh` was re-run after it; that `barista` is in `${LLDAP_HOUSEHOLD_GROUP}`
  2026-12-28: no fix in the repo yet. The 2026-12-26 bot-groups change moved `scottishfold` (Radicale's reader) out of the household group, so check again after that rollout: `barista` signs in to `radicale.${DOMAIN}`. Still needs an issue if it fails
- [ ] **Open:** purrCafe shows nothing connected (owner, 2026-11-25). Its panels need their sources: a Home Assistant token (cellar, phase 7), Actual's Sync ID and token, a Gatus token, and each person's mailbox in its Settings (stacks/apps/purrcafe/README.md); then `./setup-secrets.sh` on percolator for the tokens
  2026-12-28: purrCafe 1.2.0 (2026-12-25) and its update hook (checks the Home Assistant token) are in. Not confirmed on percolator: done when its panels show Home Assistant, the fleet and backups (owner)
- [x] cellar: Home Assistant 2026.11.2 and its Postgres 16.16 up (postgres healthy; owner's output, 2026-11-25 10:18 IST)
- [ ] **Open:** Home Assistant's Bluetooth: `habluetooth` "Failed to force stop scanner" on `hci0`, and `bluetoothctl` isn't on cellar: the host has no BlueZ, which HA reaches over `/run/dbus`. Fix: `sudo apt install bluez`, `sudo systemctl enable --now bluetooth`, restart HA. If it fixes it, the payload should install `bluez` on Home Assistant's node (proposal)
  2026-12-28: still open. The payload doesn't install `bluez` yet; that and the HA restart are one small change for an issue
- [x] cellar: Home Assistant onboarded (local owner account), `trusted_proxies` = cellar's `proxy` subnet `172.30.12.0/24` and sieve `192.168.1.10/32`; `https://homeassistant.${DOMAIN}` resolves and loads, and signing in through Authelia works (HACS, hass-oidc-auth set up through HA's UI, not `configuration.yaml`, so its settings live in `/srv/data/homeassistant/.storage`, backed up with the rest) (owner, 2026-11-25 10:35 IST)
- [ ] Home Assistant's recorder on Postgres (`configuration.yaml`, its README); not confirmed, SQLite until then
- [ ] cellar: ESPHome beside it, its first sensor found by Home Assistant
- [ ] mochaPot: secondary Pi-hole, Music Assistant, the merged Traefik checked with host-networked apps, the kiosk showing Home Assistant on cellar
- [x] grinder set up by the payload; `setup-secrets.sh` with the LLM provider, pourOver's account and Vikunja ids left blank (undecided). traefik, postgres-vector, embedding-worker, n8n, litellm, openwebui, immich-ml, immich, opencloud up on the first pass; paperless refused (no relay bundle): the relay's `ca.crt` had never arrived, because grinder can't SSH to percolator (only americano's key is on the nodes) and `install` needed the folder first. Copied through americano; then paperless, its Postgres and Valkey healthy, and Immich recreated, all healthy; `bundle.crt` built. 6.0 GiB used of 15, 23 GB of 922 GB (owner's output, 2026-11-25 22:59–23:08 IST). The relay and Immich READMEs now copy through americano
- [x] grinder's backups on (`enable`: doctor passed, first nightly OK, snapshot `46c0aa8b`, 133 files; timer on at 01:34) and its `komodo-periphery` and `scrutiny-collector` up (owner's output, 2026-11-25 23:17 IST)
- [x] Immich: admin account, OAuth set up in its UI (issuer `https://authelia.${DOMAIN}`, client `immich`, `client_secret_basic`); *Login with Authelia* first failed with "Error in OAuth discovery: TypeError: fetch failed", then works (owner, 2026-11-25 23:48 IST: "fixed"; cause and fix not recorded yet)
- [ ] **Open (design bug):** the OIDC client secrets of apps on grinder (Immich, Paperless; OpenCloud to check) are generated twice: percolator's `setup-secrets.sh` makes one to hash for Authelia, grinder's makes its own for the app, so they differ. For now the app takes percolator's value by hand (Immich in its UI; Paperless by editing grinder's `paperless/secrets.env.local` and recreating). Fix: keep cross-node clients' plaintext beside Authelia, as Home Assistant's already is (`authelia/secrets.conf`), and have the apps' READMEs copy it from there; correct Immich's README, which points at grinder's copy
  2026-12-28: fixed in the repo by PR #198 (merged 2026-12-27): percolator makes both secrets next to Authelia's hashes and `update-fleet.sh` carries them. Paperless signs in (owner, 2026-12-27). Left: the carry on the next full run and Immich's one paste (`stacks/apps/immich/README.md`)
- [ ] Pi-hole's admin page at `pihole.${DOMAIN}/admin/` answered with Pi-hole's own 403 "Access denied" (owner, 2026-11-26 13:50 IST): through Authelia and Traefik fine, but Pi-hole v6 only serves its UI for its own name. Fix: `FTLCONF_webserver_domain: pihole.${DOMAIN}` (this commit); on sieve after the pull, `./compose.sh pihole up -d --force-recreate` and reload. Not yet confirmed
  2026-12-28: the fix is on main (`FTLCONF_webserver_domain`, 59b7f0b) and Pi-hole 2026.12.0 went out in the 2026-12-27 rollout. Done when `pihole.${DOMAIN}/admin/` loads after Authelia (owner)
- [ ] grinder: LiteLLM healthy and `llm.${DOMAIN}` refusing a request without credentials; Open WebUI answering; Immich up with its ML, port 3003 unreachable from other nodes; OpenCloud and Paperless signing in through Authelia; Paperless's test mail arrives (the bundle built from the copied `ca.crt`)
  2026-12-28: partly. Paperless signs in through Authelia (owner, 2026-12-27); `scripts/verify-fleet.sh` reports each app's health from the Mac. The other checks in this line aren't recorded
- [x] pourOver's planning tried against the cloud model before it is switched on: Gemma 4 31B on Venice, 50 messages, 90% exact, 0 wrong deletes (owner's output, 2026-12-25; entry below)
- [ ] CrowdSec or not in front of Immich, OpenCloud and Paperless on grinder, before their tunnel routes go live (owner)
  2026-12-28: overdue. The tunnel has routed immich, opencloud, paperless and chat (all grinder) since at least 2026-12-27 (cloudflared README), without CrowdSec in front. A decision for the owner
- [ ] A second disk in mochaPot for the growing data (Karakeep, Traccar, FitTrackee) (owner, 2026-11-24): one of the two Seagate 1 TB HDDs, if it passes the long SMART test. Check first that the x360 laptop has a 2.5" bay (the board does). That leaves one HDD for the offline copies, so no turn-taking: decide how the offline copy works with one disk. Then mount it (for example `/srv/bulk`) and point the three apps' data folders at it
- [ ] Traccar: the phone's server changed to mochaPot, `http://192.168.1.13:5055` (owner, when Traccar comes up; it moved there 2026-11-24)

**Phases 9 to 11**

- [x] W4: voice written (`stacks/voice/`, docs/voice.md; 2026-11-18 entry). Compose files render and the firewall lets in mochaPot alone (tests); not run on a machine
- [ ] sieve: its 8 unclean restarts from 12 to 19 December explained, before anything new runs on it (seen in a read-only check, 2026-12-23)
  2026-12-28: not looked into. A read-only `journalctl --list-boots` and the kernel log around each boot on sieve start it; needs an issue
- [ ] Voice, phase 9: cellar's room end to end (proposed 2026-12-24, was sieve's) (`host-setup.sh`, the three apps, the HA integrations and the room's assistant), the speech-to-text times written here, then percolator and sieve (owner)
- [x] W5: the payload's `tailnet` step, and the Remote Desktop grant out of `tailscale/policy.hujson` (2026-11-18 entry). Tested against stand-in commands; not run on a machine
- [ ] Tailnet, phase 10: the policy pasted and split DNS set in the admin console, then each node `--only tailnet`, americano and the phone; the checks in tailscale/README.md, "Is it working?" (owner)
- [ ] Cloudflare tunnel routes in one pass; then the visitor-address check
  2026-12-28: routes done in the dashboard on 2026-12-27 (16 routes, listed in `stacks/network/cloudflared/README.md`). 14 loaded from outside that day; homepage and actualbudget weren't tried. Left: the visitor-address check
- [ ] Two-factor in Authelia once every account has enrolled
  2026-12-28: PR #165 is ready and held until every account has enrolled (owner). More urgent now that the tunnel is live
- [ ] W6: node READMEs rewritten; roastery wording swept from app READMEs and comments
- [ ] Carried from the old Backlog, still open: `barista` in the `docker` group; Samba, shares or gone; a bot identity for agents' commits; the merged branches on GitHub (owner)

## 2026-12-30 — tabbyTally 0.10.1: emailed ICICI statements and the new look

**What.** tabbyTally from 0.10.0 to 0.10.1, by the digest on GHCR for that tag. Nothing else in the stack changes, and there are no new settings.
**Why.** Owner, 2026-12-29: 0.10.0 refused an ICICI Bank card statement that came by email; and "include it in the same release", about the new look.
**What it does when rolled out.** The update script dumps the database first, as always. No migration comes with this version. A statement that was
refused has to be opened again under Settings, Statements.
**Evidence.** On the Mac, this stack's compose file with throwaway data and the published images: 0.10.0 with made-up emails, then 0.10.1, then 0.10.0
again on the same database. Every service was healthy inside its memory limit each time, and payments, categories and database layout stayed the same.
The first release build stopped at a failed test and published nothing; the same commit passed when the owner ran it again. Which test, and why, is
not known. Fleet tests: 199 passed, 9 skipped; as root 163 passed, 45 skipped.
**Not checked.** grinder, and the real database.
**How to undo.** Revert this pull request, merge that, and run the update again: 0.10.0 starts on the same database.
**Where we stopped / next step.** Owner merges, then `update-fleet.sh --apply --node grinder --only tabbytally`, outside 01:00 to 05:00.

## 2026-12-30 — purrCafe 0.1.3: the cat-shaped house, and version numbers that restart

**What.** purrCafe from 1.2.0 to 0.1.3, by the digest on GHCR for that tag. Nothing else in the stack changes, and there are no new settings.
**The number.** 0.1.3 is newer than 1.2.0. purrCafe's versions restarted at 0.1.x (owner, 2026-12-30): 1.2.0 is now 0.1.2 and 1.1.0 is 0.1.1.
Entries below use the first numbers. Dependabot reads 1.2.0 as newer: don't merge a PR of its that moves purrCafe back to 1.x.
**Why.** Owner, 2026-12-29 and 30: the redesign, then its release. Lights and plugs are windows of a cat-shaped house; money, machines and apps
have their own pages (`/money`, `/machines`, `/apps`); the look follows the device.
**What it does when rolled out.** The dashboard is away for some seconds. Saved mailboxes, keys and `home.json` stay as they are.
**Evidence.** The digest is what ghcr.io returned for tag `0.1.3` after the release workflow passed, with purrCafe's 37 server tests run inside
the image. The pages were checked with made-up data in Chromium.
**Not checked.** The image was not started with this compose file. percolator, real connections, a real phone, Safari.
**How to undo.** Pin 1.2.0 again by its digest (`sha256:bedf51e06dbba2632b472fcdb18ffcc76f76a8693c0a8dc9536656cc43f49259`) and update.
**Where we stopped / next step.** Owner merges and updates percolator.
## 2026-12-30 — pourOver's pages at `pourover.${DOMAIN}`, behind Authelia

**What.** pourOver goes from 0.1.3 to 0.1.4, which has web pages: who has what today, and adding or ticking a task. grinder's Traefik gets a
route for them (`authelia-forwardauth@file`, then a header with the new `POUROVER_WEB_TOKEN`, made by `setup-secrets.sh`). Gatus also checks
that the page asks for a login. The tunnel's notes and test keep the name off the internet. purrCafe gets a "Today's tasks" shortcut
(optional, its own commit). No Authelia or firewall rule changes.
**Why.** Owner, 2026-12-30, through the pourOver project, which wrote the change. Port 8790 still answers 401 without a login: pourOver
believes `Remote-User` only next to the token, so no other container on `proxy` can pretend to be someone. LAN and tailnet only, because the
pages show both people's tasks.
**Evidence.** The digest read from GHCR for `0.1.4` is the pinned one. The DNS generator gives `pourover.` grinder's address. Fleet tests, as
root in a cloud container: 158 passed, 49 skipped, 1 failed (`test_repo_node_folders_hosts_as_root`, which fails there without this change too). The pourOver project tried the route in a sandbox with
the fleet's versions of Traefik, Authelia and Vikunja.
**Not checked.** Any node, the published image itself, real certificates, LLDAP, a real phone.

**Rollout (owner, from the Mac).**

1. **Is pourOver up on grinder?** `ssh -t barista@192.168.1.14 "sudo docker ps -a --filter name=pourover"`. The notes say it was never
   started (`PROJECT.md`, 24 December; the dry run of 26 December, e26b9a1), and nothing later records a start. PR 232's text says
   "grinder runs pourOver 0.1.2", without evidence. `update-fleet.sh` never starts an app that isn't running. If it isn't up, merge, then:
   `update-fleet.sh --apply --node grinder` (brings grinder to the commit), and the first start in pourOver's README (accounts, Vikunja
   tokens, `./setup-secrets.sh`, `./firewall.sh`, `./compose.sh pourover up -d --wait`).
2. `update-fleet.sh --apply`. It updates pourOver if it runs, purrCafe on percolator, and Gatus and cloudflared on sieve. cloudflared is
   recreated for a comment in its template, so the tunnel is away for some seconds.
3. **Pi-hole, by hand.** `update-fleet.sh` doesn't recreate it for a new name: it only touches an app whose own files, image or settings
   changed. On sieve its settings step does write the new record into `.env.local`, but Pi-hole reads that only when recreated. On sieve, in
   `/opt/purrbrews/nodes/sieve`: `./render-configs.sh && ./compose.sh pihole up -d`. DNS is away for a moment. Do it soon after step 2:
   Gatus alerts after three failed checks, 5 minutes apart.
   mochaPot, if it is on: the same in `nodes/mochaPot`, with `./compose.sh pihole-secondary up -d`. There the update only moves the checkout.
4. Checks: `dig @192.168.1.10 pourover.${DOMAIN} +short` gives `192.168.1.14`; the two `curl`s in pourOver's README, "The pages", give 401;
   signed out, the page leads to Authelia; each person sees their own name as "You". Then an alert test, since Gatus changed.

**How to undo.** Only the pages: `POUROVER_WEB_TOKEN=` in pourOver's `secrets.env.local`, then `./compose.sh pourover up -d`. Everything: revert,
update again, recreate Pi-hole again.
**Where we stopped / next step.** Owner merges, then step 1.

## 2026-12-29 — meowGram 0.3.3: the new look, and version numbers that restart

**What.** `meowgram-server` and `meowgram-web` move from 3.2.0 to 0.3.3, by the digests on GHCR for that tag. Nothing else in the stack changes,
and there are no new settings.
**The number.** 0.3.3 is newer than 3.2.0. meowGram's versions restarted at 0.x (owner, 2026-12-29): 3.2.0 is now 0.3.2, 3.1.0 is 0.3.1, and
so on (meowGram runbook §20). Entries below use the first numbers. Dependabot reads 3.2.0 as newer: until the old image names are gone from
GHCR, don't merge a PR of its that moves meowGram back to 3.x.
**Why.** Owner, 2026-12-29: "prepare the release". It holds the redesign, a fix for iPhone taps that landed too low, and the reason in the log
when a bot is refused.
**What it does when rolled out.** Chat is away for some seconds. The update script dumps the database first; the schema stays at 12. An iPhone
that already has the app on its Home Screen keeps a white clock until the app is removed and added again, which likely means signing in and
turning on alerts once more.
**Evidence.** Both digests read from the registry for tag 0.3.3, for amd64 and arm64. meowGram's tests passed in release run 52512360356.
Fleet tests, as root in a cloud container: 158 passed, 45 skipped, 1 failed (`test_repo_node_folders_hosts_as_root`, which fails there without this change too).
**Not checked.** The images were not started with this compose file. percolator, and a real iPhone.
**How to undo.** Pin 3.2.0 again by its digest and update; the schema is the same.
**Where we stopped / next step.** Owner merges and updates percolator.

## 2026-12-29 — tabbyTally 0.10.0: corrections, a saved list, statements and more emails

**What.** tabbyTally from 0.9.0 to 0.10.0, by the digest on GHCR for that tag. Nothing else in the stack changes, and there are no new settings.
**Why.** Owner, 2026-12-29: "a single release 0.10.0". What it holds is in tabbyTally's changelog.
**What it does when rolled out.** The update script dumps the database first and keeps the copy. Migration 012 runs, and 0.9.0 can't start on
that database afterwards. In the first minutes the app reads emails again that older versions left out or couldn't read, so payments appear.
**Evidence.** On the Mac, this stack's compose file with throwaway data and the published images: 0.9.0 with made-up emails, then 0.10.0 on the same
database, with every service healthy inside its memory limit. 0.9.0 refused the new database. The commands in the README's "The way back" then brought
0.9.0 back with the same payments. Fleet tests: 195 passed, 9 skipped; as root 163 passed, 41 skipped.
**Not checked.** grinder, and the real database.
**How to undo.** tabbyTally README, "The way back". `--back` doesn't do it.
**Where we stopped / next step.** Owner merges, then `update-fleet.sh --apply --node grinder --only tabbytally`, outside 01:00 to 05:00.

## 2026-12-28 — meowGram 3.2.0 and tabbyTally 0.9.0: reminders in a private chat

**What.** `meowgram-server` and `meowgram-web` move from 3.1.0 to 3.2.0, and tabbyTally from 0.8.0 to 0.9.0, by the digests on GHCR for
those tags. tabbyTally gets one more optional question, `TABBYTALLY_MEOWGRAM_CHANNEL`, taken over from PR 234 (closed): a group for
people who aren't connected to Authelia there. Blank keeps the lounge.
**Why.** Owner, 2026-12-28: "have the bot create a chat with the corresponding user." 3.2.0 lets a bot write to one person; 0.9.0 uses it for
everybody who signs in to tabbyTally through Authelia.
**What it does when rolled out.** Chat is away for some seconds; the update script dumps meowGram's database first (schema 11 to 12) and
tabbyTally's too. grinder asks tabbyTally's bot questions; until they are answered, tabbyTally and the apps with new secrets are held.
No message goes out until the bots are on in meowGram and a person switches Reminders on.
**Evidence.** On the Mac, this branch's LLDAP and meowGram files with throwaway data and the published images: 3.1.0, then 3.2.0 on the same
database. tabbyTally 0.9.0's sending code reached two people, each in a chat of only them and the bot; a repeat made no second message;
somebody who never opened meowGram, and somebody who left the chat, got nothing, and nothing went to the lounge instead. A wrong password and
an account outside the bot group were refused. 3.1.0 did not start again on schema 12. 0.8.0 to 0.9.0 and back left tabbyTally's data
identical (built from the same source before the release). Fleet tests: 195 passed, 9 skipped; as root 163 passed, 41 skipped.
**Not checked.** The nodes, and a real reminder from grinder to `meow.${DOMAIN}`.
**How to undo.** tabbyTally: pin 0.8.0 again and update; no migration came with 0.9.0. meowGram: 3.1.0 can't start on schema 12, so it needs
the dump the update script kept in `/root/purrbrews-update/` on percolator, and messages since then are lost. To only stop the messages, set
`MEOWGRAM_BOTS_ENABLED=false` (meowGram README, "Bots").
**Where we stopped / next step.** Owner merges and runs the update, then in this order: connects each person (tabbyTally README, "Signing in"),
LDAPS and the bots (meowGram README, "Bots", steps 2 to 5), Reminders.

## 2026-12-28 — tabbyTally: sign in with Authelia, passwords stay

**What.** Authelia gets a client `tabbytally` (policy `household`, PKCE). Its secret is made on percolator and carried to grinder by
`update-fleet.sh`, as for Paperless. tabbyTally offers "Sign in with Authelia" next to its own passwords. The image doesn't change.
**Why.** Owner, 2026-12-28: "have tabbytally use authelia." meowGram's private chats name a person by Authelia's id, which tabbyTally only
has for somebody who signed in through Authelia.
**What it does when rolled out.** Authelia is recreated once, so nobody can sign in for some seconds. tabbyTally starts with passwords only
until the secret has arrived, then is restarted with it. Nobody gets a new account: each person is connected by a command (tabbyTally README,
"Signing in"), and the username has to be the same in both.
**Evidence.** On the Mac, these files with throwaway data, Authelia 4.39.28, LLDAP and tabbyTally 0.8.0: without the secret the app starts and
the password works; with it, somebody not yet connected is turned away; once connected, the first sign-in opened the same account with its
entries, and the password still worked; `--off` undid it. tabbyTally and meowGram's client got the same id for the person. One factor there.
Fleet tests: 195 passed, 9 skipped; as root 163 passed, 41 skipped.
**Not checked.** The nodes, the carrying of this secret between them, and two-factor.
**How to undo.** Revert the merge commit and run the same update again. Everybody's password works throughout. Quicker, for tabbyTally only and until
the next update carries the secret again: empty `TABBYTALLY_OIDC_CLIENT_SECRET` in its `secrets.env.local` on grinder, then
`./compose.sh tabbytally up -d --wait`. Not `--back --node grinder` followed by an `up`: after earlier `--only` runs, `--back` goes to the commit
before the first of them, and the `up` would then start an older tabbyTally on the newer database.
**Where we stopped / next step.** Owner merges, updates authelia and tabbytally in one run (the secret needs both nodes), connects each person.
Then meowGram 3.2.0 and tabbyTally 0.9.0, as a change of their own.

## 2026-12-28 — pourOver's bot in meowGram (issue 76 in meowGram), on top of the bots entry below

**What.** pourOver gets its own bot, `bengal` (`service_accounts`, `meowgram_bot_accounts`), with an avatar, a row in the LLDAP README and a step in meowGram's "Bots". pourOver's four meowGram questions now say what to answer (`https://meow.` and the domain, `bengal`, the group blank), and its README step 4 says how to be asked again when they were answered blank before.
**Why.** Requirement #11: pourOver reads and answers messages in meowGram. The owner chose to keep the bots branch below and add pourOver on top (2026-12-28). pourOver 0.1.3 (pourOver PR 22) reads the lounge and every group `bengal` is added to, and answers in the same chat.
**Evidence.** Docs and prompts only; `python -m pytest tests` as below. Bengal avatar rendered from its SVG to a 256 px JPEG.
**Not checked.** Any node; pourOver 0.1.3 isn't tagged yet.
**How to undo.** Revert. On the node, blank pourOver's four answers; disable `bengal` in LLDAP.
**Where we stopped / next step.** Owner merges the bots PR, this one and pourOver PR 22, tags pourOver `v0.1.3` (the pin follows), then meowgram/README.md, "Bots", steps 1 to 6.

## 2026-12-28 — meowGram bots and LDAPS for them, prepared and off

**What.** tabbyTally can message its people through meowGram once three switches are set. LLDAP can listen on LDAPS
(`lldap:6360`, `proxy` network only) with a certificate its new `prepare.sh` makes; meowGram's server has its `BOT_LDAP_*`
settings; tabbyTally has a `secrets.conf` with two optional questions for its bot, and its worker now knows its own address
(`WEB_URL`), so links in messages don't say localhost.
**Why.** Owner, 2026-12-28: tabbyTally should message through meowGram when a payment needs an invoice or a note. meowGram's
bots only accept a directory over verified `ldaps://`, and LLDAP had none.
**What it does when merged and rolled out.** LLDAP and meowGram are recreated once, because their compose files changed: a few
seconds without sign-in or chat. LDAPS and bots stay off. tabbyTally is held on grinder until its two questions are
answered, so roll out a tabbyTally version change first if one is waiting.
**What could affect sign-in.** Recreating LLDAP, now and when LDAPS is switched on. A bad certificate would keep LLDAP down,
and with it every sign-in; `prepare.sh` refuses a pair that doesn't fit before the old container is touched. Authelia's
template is unchanged: `service_accounts` already denies the new bots there.
**Evidence.** On the Mac, these compose files with throwaway data, LLDAP v0.6.4 and meowGram 3.0.1: with everything off both
start and plain LDAP works; with LDAPS on both ports answer; the bot's password gets 201, the same message again makes no
second one, a wrong password 401, an account outside the group, the reader and a person 403. With LLDAP stopped the chat
server still starts and bots get 503. With a wrong key `prepare.sh` stops, LLDAP itself doesn't start, and
`LLDAP_LDAPS_ENABLED=false` brings it back. tabbyTally 0.6.0's own sending code got a message through this fleet's Traefik version over
HTTPS, and `refused` with a wrong password. Tests: 195 passed, 9 skipped;
as root 163 passed, 41 skipped.
**Not checked.** Any node, and the way from grinder to `meow.${DOMAIN}`.
**How to undo.** Both switches to `false` and `up -d` (meowGram README, "Bots"), or revert the merge commit.
**Where we stopped / next step.** Owner merges, makes the group and the accounts `toyger` (tabbyTally's bot) and `chartreux`
(meowGram's directory reader) in LLDAP, then follows the meowGram README, "Bots", and the tabbyTally README, "Messages".
Names: the owner left the choice to Claude, 2026-12-28.
## 2026-12-28 — meowGram pinned to 3.1.0 (Web Push, year-long web sign-in)

**What:** `meowgram-server` and `meowgram-web` move from 3.0.1 to 3.1.0, pinned by digest (server `sha256:4ff47110…`, web `sha256:7a8c066d…`, read from GHCR for tag 3.1.0 after release run 52269414057 pushed them). Tag `v3.1.0` is at meowGram `447c4cb`.

**Why:** 3.1.0 is meowGram PRs 77 and 78: web windows take turns refreshing the sign-in, so the year-long refresh token from PR 222 holds; and Web Push, whose settings came in PR 227 and stay off.

**Evidence:** both digests read from the registry for tag 3.1.0; `python3 -m pytest tests`: 158 passed, 45 skipped (as root). meowGram's own CI, including the 2.0.0 return drill from schema 11, passed on PR 77 and the release run's verify job.

**Before the rollout:** the update script dumps meowGram first, as for any image change. 3.1.0 moves the schema from 10 to 11 (one new table); `return_to_2.0.0.sql` still works from 11.

**Undo:** 3.0.1 won't start on schema 11 (it knows no migration 11), so going back means restoring the dump the update script took, then `--back` (docs/image-upgrades.md has the shape, as for Immich).

**Not checked:** a run on percolator; Web Push on a real iPhone; the shared refresh in Safari.

**Where we stopped / next step:** merge, roll out with the Mac script, then `MEOWGRAM_WEB_PUSH_ENABLED=true` and `./compose.sh meowgram up -d --wait` on percolator.
## 2026-12-28 — pourOver 0.1.3 pinned: groups in meowGram, off until the bots are on

**What.** The pin moves from 0.1.2 to 0.1.3 (`sha256:85d58678…`, the digest its v0.1.3 release run pushed, read again from GHCR).
**Why.** 0.1.3 (pourOver PR 22, meowGram issue 76) reads meowGram's lounge and every group its bot is added to, and answers in the same chat. With pourOver's meowGram questions still blank, as now, nothing changes in what it does: the bot stays off. At start it adds one column to its outbox table; 0.1.2 ignores it. Separate from PR 230 (the bots), which waits for tabbyTally 0.8.0.
**Evidence.** pourOver's CI and release run for v0.1.3 passed; the digest in the release log matches GHCR's for `0.1.3`, read the same way as 0.1.2's, which matches the old pin. Fleet tests: 194 passed, 9 skipped; as root 158 passed, 45 skipped.
**Not checked.** grinder.
**How to undo.** From the Mac `./scripts/update-fleet.sh --back --node grinder`, or pin 0.1.2 again; its database still works with 0.1.2.
**Where we stopped / next step.** Owner merges and updates grinder (pourOver only, or with the next rollout). The bot comes with PR 230.

## 2026-12-28 — tabbyTally 0.8.0: categories from your own payments, and notes that sort a payee

**What.** The pin moves from 0.6.1 to 0.8.0 (0.7.0 was never released alone), the digest the release run published and tested.
**Why.** Owner, 2026-12-28: most payments left in "To sort" are personal UPI, whose names say nothing. 0.7.0 proposes
categories from a person's own payments, once, and changes nothing until they apply it. 0.8.0 sorts a payee's payments,
later ones too, from a note written once.
**Before this.** 0.6.1 runs on grinder and sorted some of what waited there (owner's output, 2026-12-28).
**Evidence.** The release run for v0.8.0 passed. With the published images on the Mac and made-up data, 0.6.1 straight to 0.8.0 worked:
a noted payee's payments were sorted and one without a note stayed. Going back to 0.6.1 left the data identical.
Fleet tests: 194 passed, 9 skipped; as root 162 passed, 41 skipped.
**Not checked.** grinder's own data.
**How to undo.** As in the 0.6.1 entry below: `--back` from the Mac, then `./compose.sh tabbytally up -d --wait` on grinder.
No migration, so 0.6.1 starts on the same database; what was sorted stays.
**Where we stopped / next step.** Owner merges, updates only tabbyTally on grinder, then opens Today or Settings, Categories.

## 2026-12-28 — tabbyTally 0.6.1: payments get sorted again

**What.** The pin moves from 0.6.0 to 0.6.1, the digest the release run published and tested.
**Why.** On grinder every payment stayed in "To sort" (owner, 2026-12-28): a person who was added had no categories, so
nothing had anywhere to go (owner's output: 0 categories of their own, 109 payments to sort). 0.6.1 gives categories to
everybody who has none and goes over the payments already there. What a person chose stays.
**Evidence.** The release run for v0.6.1 passed: every test, then the published image started and a copy restored. On a
made-up installation on the Mac, 0.6.0 to 0.6.1 and back worked.
Fleet tests: 194 passed, 9 skipped; as root 162 passed, 41 skipped.
**Not checked.** grinder's own data.
**How to undo.** From the Mac `./scripts/update-fleet.sh --back --node grinder`, which leaves an app with a database on the
new image; then on grinder, in `/opt/purrbrews/nodes/grinder`, `./compose.sh tabbytally up -d --wait`. That starts 0.6.0 on
the same database, which is fine here because 0.6.1 has no migration. The new categories and sorted payments stay.
**Where we stopped / next step.** Owner merges and updates grinder, only tabbyTally, then looks at "To sort".

## 2026-12-28 — meowGram: Web Push settings ready for 3.1, off until then

**What:** meowGram's stack gets the three Web Push settings (`WEB_PUSH_ENABLED`, `WEB_PUSH_KEY_FILE`, `WEB_PUSH_SUBJECT`) and a `prepare.sh` that makes the signing key on percolator the first time `compose.sh` starts the app (`/srv/data/meowgram/secrets/web-push-key.pem`, P-256, owner 10001, mode 440, in the backup). New `.env.local` switch `MEOWGRAM_WEB_PUSH_ENABLED`, default `false`. The README's "3.1" section has the steps.

**Why:** meowGram PR 77 (3.1, not tagged yet) adds Web Push for the web app and the iPhone Home Screen app. The owner's rule: secrets are made on the node by script, never pasted. The subject is `https://meow.${DOMAIN}`, so no e-mail address goes in this public repo.

**Evidence:** `python3 -m pytest tests`: 157 passed, 45 skipped (as root). The new test runs `prepare.sh` against a scratch data directory: refused without the secrets directory, then a valid prime256v1 key with the right owner, group and mode, nothing of it printed, and the same key after a second run. meowGram's side: PR 77's checks green, its 2.0.0 return drill passes from schema 11.

**Undo:** revert this PR. A key already made stays in `secrets/` and does nothing; delete it only if Web Push is dropped for good (everyone would turn notifications on again).

**Not checked:** a real run on percolator; a push on a real iPhone (meowGram issue 75's done check).

**Where we stopped / next step:** merge meowGram PR 77, tag 3.1.0, then the image bump PR (Dependabot or by hand, with digests). After that rollout, set `MEOWGRAM_WEB_PUSH_ENABLED=true` and `./compose.sh meowgram up -d --wait`.

## 2026-12-28 — meowGram stays signed in: its own Authelia token lifespan (issue 203)

**What.** Authelia's OIDC config gets one custom lifespan, `meowgram`: 1 h access token, 1 year refresh token.
Only the `meowgram` client uses it; every other client keeps Authelia's defaults (1 h access, 90 min refresh).
A test pins that. Vaultwarden, the other app in the issue, left Authelia on 2026-12-26 (its own login), so it
needs nothing here.
**Why.** meowGram signed people out when left closed for more than 90 minutes. The owner chose (2026-12-27) a
long rotating refresh token over tokens that never expire, since meowGram is reachable through the tunnel.
**Evidence.** The real `authelia:4.39.28` image (the pinned digest): `validate-config` on the rendered
template passes with the same warnings as `main`. A scratch Authelia with this client: the code exchange and
a refresh both answer `expires_in` 3599; each refresh returns a new refresh token, the old one then gets
`invalid_grant`, and reusing it also kills the newer one (reuse detection). With the test lifespan set to 5 s,
meowGram's refresh token failed after 8 s while another client's (default) still worked, so the custom
lifespan applies. Fleet tests (as root): 156 passed, 45 skipped.
**Not checked.** A year-long token on the real percolator; that meowGram's app refreshes one request at a time
(two refreshes racing with the same token would trip reuse detection and sign that device out).
**How to undo.** Revert the commit and run `--only authelia`: meowGram goes back to the 90-minute refresh token.
Tokens already issued keep the lifespan they were issued with.
**Where we stopped / next step.** Owner merges, runs `--only authelia` from the Mac, then leaves meowGram
closed for a day (issue 203's done check).
## 2026-12-28 — n8n and Actual Budget retired from the fleet

**What.** `stacks/automation/n8n` and `stacks/apps/actualbudget` are gone, with everything that pointed at them:
grinder's and percolator's `APPS`, Actual's tunnel route in `config.yml.template`, Authelia's `actual-budget`
OIDC client and its hash, both Gatus checks, the Homepage tile, purrCafe's Actual wiring (its three
`CAFE_ACTUAL_*` prompts and the `ACTUAL_*` settings), `recovery/vault.tiers` and the recovery kit's two key
rows, and the node, MAP and repo READMEs. Three tests changed with them: the DNS test no longer expects
`n8n`, the bad-backup-line test uses Paperless's spec, and the glob-dump test writes Actual's old spec as a
fixture (it's still the best example of a glob over live SQLite files). The OIDC count guard is 7, not 8.
**Why.** Owner, 2026-12-27: n8n and Actual Budget are deprecated (tabbyTally supersedes Actual); 2026-12-28:
retire both, they store no data. Supersedes Dependabot PRs #181 (n8n) and #212 (Actual).
**Evidence.** The runbook's 2026-11-25 line says percolator's household apps, Actual among them, were brought
up empty; nothing later records a budget, a Sync ID for purrCafe or an n8n workflow. purrCafe's own code
(`server/config.mjs`) treats an unset `ACTUAL_SERVER_URL` as "Actual not configured" and shows tabbyTally's
Money card in its place. Tests (as root, with restic and sqlite3): 158 passed, 42 skipped.
**Not checked.** The nodes: that `/srv/data/actualbudget/user-files` is empty and n8n lists no workflows is
the first step of the teardown (PR description), on the node. Left in place on purpose: `postgres-vector`
(n8n was its only user) and the embedding worker (luwak uses it), whose comments still name n8n; and the
FitTrackee GPX pipeline (`fittrackee` compose comment, `opencloud` README, the `pixiebob` bot), which
assumed an n8n workflow. Each is a proposal for its own change.
**How to undo.** Revert the merge commit, run the rollout, and put the data folders back from the copies the
teardown makes (or from restic).
**Where we stopped / next step.** Owner runs the teardown's checks and stops both apps **before** the rollout
of this commit (the stack folders disappear with the pull), removes the actualbudget route and DNS record in
the Cloudflare dashboard, then deletes the data in a later, separate step.
## 2026-12-28 — Backlog: where each November item stands (issue 208)

**What.** Each open item that issue 208 lists got a dated line under it in the Backlog: fixed on `main` and
waiting on a check (Komodo, Pi-hole, purrCafe, the grinder OIDC secrets), still open (Radicale, Bluetooth,
sieve's restarts), overdue for a decision (CrowdSec before grinder's tunnel routes, which are live), or
partly done (tunnel routes, service accounts, grinder checks, two-factor). Nothing is ticked: none was
checked on a node. Docs only.
**Why.** Issue 208 (owner's list, 2026-12-27): no open item older than a week without an issue.
**Evidence.** Commits and merged PRs on `main` as of 8310b9e, named on each line; the 2026-12-27 tunnel
read in the cloudflared README.
**Not checked.** Any node. The items still open need their own issues; proposed to the owner, not opened.
**How to undo.** Revert the commit.
**Where we stopped / next step.** Owner says which open items become issues; then each line gets its number.
## 2026-12-28 — cloudflared README matches the live tunnel (issue 204)

**What.** `stacks/network/cloudflared/README.md` now names the tunnel purrNet (it said sieve), lists all 16
live routes with their service, Origin Server Name and node (it listed only ntfy), says each needs a proxied
DNS record, and has the current image (2026.12.2; it said 2026.9.1). Docs only.
**Why.** Requirements list #13 (owner, 2026-12-27): a rebuilt tunnel is recreated from this table.
**Evidence.** The routes are the dashboard as read in a browser on 2026-12-27 (that task's notes): 16 routes,
all with an Origin Server Name except ntfy; cafe, vikunja and chat got DNS records then and ntfy's record was
moved to purrNet. Every row is also in `config/config.yml.template`; the template's four mochaPot routes aren't
live. Fleet tests (as root): 155 passed, 45 skipped.
**Not checked.** The dashboard today. Done when the owner sees no route there that the table lacks, and none
in the table that the dashboard lacks.
Also open from 2026-12-27: homepage and actualbudget were seen in the dashboard but not loaded from outside,
and the zone's DNS record count went from 26 to 27 that afternoon without anyone saying which record was added.
**How to undo.** Revert the commit.
**Where we stopped / next step.** Owner compares the table with the dashboard and merges.
— Claude

## 2026-12-28 — Immich 3.4.1 → 4.0.1 checked against upstream's v4 notes (PR 180)

**What.** PR 180 (server and ML to v4.0.1, new `/cache` mount and `immich/cache` data dir) brought up to
today's `main` with a merge, and checked against [upstream's v4 migration notes](https://immich.app/blog/v4-migration)
and the 4.0.1 release notes. No compose change was needed beyond the PR's: Postgres stays on
`14-vectorchord0.4.3` (4.x needs VectorChord 0.4+; Postgres 18/19 optional until Immich 5), no env or OIDC
changes apply here, Valkey is untouched. `docs/image-upgrades.md` now has the checks and the written way back;
the README's image and data rows were stale (Valkey 9.1.2, no cache dir) and are fixed.
**Why.** Requirements list #3, first app change after the First Crack freeze (owner, 2026-12-28).
**Evidence.** Both v4.0.1 digests match GHCR's manifests (read 2026-12-28); v4.0.2 and v4.1.0 don't exist yet.
Fleet tests (as root, so more skips): 155 passed, 45 skipped.
**Not checked.** Nothing ran on a node or on a real Immich. That the household's phone apps are v3 or newer
(owner). Immich's own security headers (helmet, on by default in 4.0) behind grinder's Traefik.
**How to undo.** `docs/image-upgrades.md`, Immich 3 → 4: `--back` for the files, then restore the copy
`update-node.sh` kept, since 3.4.1 can't read the migrated database.
**Where we stopped / next step.** Owner merges PR 180, runs `--only immich,immich-ml` from the Mac, then the
checks in `docs/image-upgrades.md`.
— Claude

## 2026-12-28 — luwak's ntfy login made on sieve and carried to grinder

**What.** ntfy on sieve now makes luwak's account itself (`ntfy/secrets.conf`: a password nobody types, its
bcrypt hash and a `tk_` token), and `secrets.hook` declares it next to Gatus: user `luwak`, write-only on
`luwak-briefing`, by token. Grinder's luwak takes the token with `from sieve ntfy LUWAK_NTFY_TOKEN`, so
`scripts/update-fleet.sh` carries it at the end of the run and restarts luwak. If someone already typed luwak into
the `NTFY_EXTRA_*` lines (luwak's `docs/INTEGRATIONS.md` said to), the built-in one is left out so ntfy doesn't get it twice.
**Why.** The 08:00 briefing on the phone was waiting on an ntfy login made by hand on sieve and pasted on grinder
(owner asked 2026-12-28 to get it done; his rule is no pasting secrets between nodes).
**Existing installs.** The first run with `--only ntfy,luwak` makes the three values on sieve and recreates ntfy
with the new lists; grinder's answered-blank `LUWAK_NTFY_TOKEN` differs from sieve's, so it's carried and luwak
restarted. Nothing to type. The Vikunja token is still made by hand in Vikunja (UI only) and entered once on grinder.
**Evidence.** Fleet tests as a normal user: 192 passed, 8 skipped. `shellcheck --severity=warning` clean on the hook.
The changed ntfy test fails on `main` (no luwak in the lists).
**Not checked.** Nothing ran on a node. The real ntfy image's hashing, that ntfy 2.39 takes the three-user lists,
and the carry over SSH are covered by tests with stand-ins only. Done on the node when luwak's token publishes to
`luwak-briefing`, gets 403 on `purrbrews-alerts` and can't read `luwak-briefing`.
**How to undo.** Revert the commit and run `--only ntfy,luwak` again: ntfy drops the luwak account on its next
start (declarative), and luwak keeps a token that no longer works, so the push just fails quietly.
**Where we stopped / next step.** Owner reviews and merges, runs the update from the Mac, then the test publish
from grinder. luwak's own `docs/INTEGRATIONS.md` section 3 still describes the hand-made way; it needs a line
pointing here (luwak repo, separate change).
— Claude

## 2026-12-27 — verify-fleet: no more false failures for pinned images and harmless commits

**What.** `scripts/verify-node.sh` compares a running container with a pin that has a digest by content: the
container's image ID against the pin's, then the digests the image was pulled as. It fails only when the image
really differs, and then shows both digests (12 characters). A node on another commit than the target no longer
judges itself; it reports its commit and `scripts/verify-fleet.sh` decides on the Mac, which has both commits:
PASS when the newer commits only touch Markdown, `docs/`, `tests/`, `.github/` or the verify scripts; FAIL when
they touch `stacks/`, the node's own `nodes/<node>/` or `scripts/update-node.sh`; WARN for anything else.
The old-firewall-rules check is judged at the node's own commit when it hasn't fetched the target, and says so.
**Why.** The owner's first real run (2026-12-27 12:23 IST, against d3a6d25) had 50 failures, all false: every
app read "runs repo:tag but git pins repo:tag@sha256:…" because `docker ps` names an image by its tag even when
the container was made from the digest; every node was on e152941, which differs from d3a6d25 only by PR 195
(`scripts/verify-fleet.sh`). The nodes hadn't fetched d3a6d25, so the old-rules check never ran either (no
"old rules" line in that log).
**Evidence.** New tests in `tests/test_verify.py` (pinned digest shown as a tag passes; another image under
the same tag fails with both digests; harmless, node-used and other commits; an unknown or diverged commit
fails; old rules judged at the node's own commit). They fail on `main`. `bash -n` and shellcheck on both
scripts; the fleet suite passes.
**Not checked.** A real node: the next run on the Mac is the check.
**How to undo.** Revert the commit; both scripts are read-only and run from the Mac's checkout.
**Found, not changed here.** sieve's voice rules from 192.168.1.13 are leftovers from before Home Assistant
moved to cellar (2026-11-22; Backlog: "delete the three from 192.168.1.13"). `--prune-firewall` keeps them
because it matches rules by label, and the label didn't change when the source did. Separate PR.
**Where we stopped / next step.** Owner reviews and merges, pulls on the Mac, runs `bash scripts/verify-fleet.sh`.
## 2026-12-27 — Paperless and Immich: their OIDC secret made next to Authelia's hash, carried to grinder

**What.** Paperless's and Immich's OIDC client secrets are now made on percolator in
`authelia/secrets.conf`, next to their hashes, and grinder takes them with
`from percolator authelia <KEY>`, carried by `scripts/update-fleet.sh` like Komodo's. `_lib/secrets.sh`
now remakes a hash whenever the value it hashes was made or changed in the same setup run. A test refuses
`hash ... <app>:<KEY>` for an app that doesn't run on the hashing app's node.
**Why.** Paperless's Authelia login ended at the callback with "An error occurred while attempting to login
via your social network account" (owner, 2026-12-27). `hash pbkdf2 paperless:PAPERLESS_OIDC_CLIENT_SECRET`
made setup on percolator run Paperless's `secrets.conf` there, so percolator hashed a random value of its own
while grinder made a different one. Immich had the same shape. The apps on percolator (Mealie, Vikunja, Actual
Budget, FreshRSS) and Komodo were right.
**Existing installs, no copying.** On the first update, percolator's setup makes the two new plaintexts in
authelia's file; their hashes already exist, but the value is new in that run, so they're remade, and Authelia is
recreated (its `secrets.conf` changed). At the end of the run, update-fleet.sh carries both values to grinder
(they differ from grinder's old ones) and restarts Paperless and Immich. If the hash can't be made (Docker down),
it becomes `REPLACE_ME`, the renderer keeps Authelia's current config, and the next run makes it.
**OIDC clients** (the table in `stacks/identity/authelia/README.md` has them all): Mealie, Vikunja, Actual
Budget, FreshRSS (percolator, app's own value): fine. Komodo (cellar, carried): fine. Home Assistant (cellar):
both halves on percolator, the plaintext copied by hand into its `secrets.yaml`: consistent. Paperless, Immich
(grinder): fixed here. OpenCloud's four, Open WebUI, meowGram: public clients, no secret.
**By hand, once.** Immich keeps the secret in *Administration → Settings → Authentication Settings → OAuth*, not
its environment: after the carry, paste grinder's new `IMMICH_OIDC_CLIENT_SECRET` there (README, "First run").
**Evidence.** Fleet tests as a normal user: 180 passed, 8 skipped (root-only); as root: 146 passed, 42 skipped.
`shellcheck --severity=warning` clean. The new tests (a fake `docker` whose digest names the value it hashed)
fail on `main`: every OIDC hash on percolator is of the value its app gets, a stale hash from before is remade
once and nothing else changes, a hash that can't be made is left for the next run.
**Not checked.** Nothing ran on a node. The real Authelia image's hash, the carry over SSH and Paperless's
restart are covered by tests with stand-ins only.
**How to undo.** Revert the commit. Grinder keeps the carried values (`secrets.env.local.before-relay` holds the
old ones); percolator's authelia file keeps the new plaintexts, unused. Both logins stay broken as before.
**Leftovers (owner's call).** percolator has `stacks/apps/paperless/secrets.env.local` and
`stacks/apps/immich/secrets.env.local` from the old pattern. Nothing reads them now; they can be deleted.
**Where we stopped / next step.** Owner reviews and merges, then `./update-fleet.sh` (dry run), `--apply`, and
the Immich paste. Until then, Paperless's break-glass `admin` login works.
— Claude

## 2026-12-26 — Bots: one group per job, denied everywhere else

**What.** Authelia's template now lets each bot group open its one host and then denies every bot group
(`service_accounts`, `opencloud_bot_accounts`, `llm_api_group`, `perch_api_group`, the wall group) on every
other host and in every OIDC policy, above every human rule. OpenCloud gives `opencloud_bot_accounts` its user
role, so pixiebob no longer needs household. LLDAP's README lists every bot, its groups and what it can reach.
**Why.** The owner's user check (2026-12-26) found `luwak`, `abyssinian` and `scottishfold` in
`purrbrews_household`, so each password opened every household app, Vaultwarden included. The owner asked for a
bot group per job with everything else blocked.
**Evidence.** Authelia 4.39.28's `validate-config` accepts the rendered template with the same four warnings as
`main`. Both templates ran side by side with a file backend and made-up users, through `forward-auth-basic`:
people and correctly grouped bots got the same answers on both; a bot also in household got every household host
on `main` and none on this branch; an LLM account also in household got only `llm.` here. Fleet tests:
122 passed, 13 skipped; the new bot test fails on `main`.
**Not checked.** OIDC sign-ins as a bot (covered by the config test only), the real LLDAP and nodes.
**Rollout (owner, LLDAP UI first, then percolator and grinder).**
1. LLDAP: create any missing groups (`llm_api_group`, `perch_api_group`, `opencloud_bot_accounts`, the wall
   group); `service_accounts` and `lldap_strict_readonly` exist. Remove `luwak`, `abyssinian` and `scottishfold`
   from `purrbrews_household`; add `scottishfold` to `lldap_strict_readonly`; keep all three in `service_accounts`.
2. percolator: `git checkout <reviewed commit> && ./render-configs.sh && ./compose.sh authelia up -d --force-recreate`.
3. grinder: `./render-configs.sh && ./compose.sh opencloud up -d --force-recreate`.
4. Check: Radicale accepts a household login; the user check script shows no bot in a human group; people sign in as before.
**How to undo.** Revert, render and recreate Authelia (and OpenCloud). Group changes in LLDAP are kept either way.
Names for bots not made yet (owner asked Claude to pick, 2026-12-26): `manx` (purrCafe's fleet panel), `ragdoll`
(the wall screen), `siamese` (pourOver's model account), `korat` (Authelia's directory login, its own PR).
**Where we stopped / next step.** Owner reviews and merges; then the rollout above. `abyssinian`'s job is to confirm.
— Claude

## 2026-12-26 — Vaultwarden off Authelia: its own login, and no more logouts

**What.** Vaultwarden signs in with email and master password again (`SSO_ENABLED`, `SSO_ONLY` and the other
`SSO_*` settings removed). `/admin` loses Authelia's ForwardAuth and gets a Traefik router that answers 403 to
anything carrying `Cf-Connecting-Ip`, i.e. anything that came through the Cloudflare tunnel; on the LAN and
tailnet it is Vaultwarden's own admin password, as before Authelia. Authelia loses the `vaultwarden` OIDC client
and the two `vault.` access rules; `VAULTWARDEN_OIDC_CLIENT_SECRET` and its hash leave both `secrets.conf`
files. Gatus's `vaultwarden admin` check moves from `behind-sso` to `own-login`. Nothing on a node changed.

**Why.**
- The owner's ask (2026-12-26): the vault holds the Authelia password, so the vault behind Authelia was circular.
- The logouts on the phone and the Chrome extension, with the vault timeout on *Never*. The main route never had
  ForwardAuth, so it wasn't Authelia's cookie. Vaultwarden's SSO docs say that, with SSO on, a session lives only
  as long as the provider's refresh token, unless `SSO_AUTH_ONLY_NOT_SESSION` is set. Authelia's
  `identity_providers.oidc` has no `lifespans` here, so its refresh token lasts its default 1h30m: any client
  idle longer than that fails its next refresh and is signed out. The vault timeout only decides locking.
  **Confirmed in percolator's logs (owner's output, 2026-12-26 12:45 IST):** a refresh at 17:57:26 IST on
  2026-12-24 succeeded; the next, at 19:50:49, got `invalid_grant` from Authelia ("Refresh Token expired at
  13:57:26 UTC", 90 minutes after the last one) and Vaultwarden answered 400, signing the client out. The node
  runs 1.37.5, so PR 154's 1.38.0 isn't deployed and isn't the cause. No `sso_` overrides in `config.json`.

**Evidence.** `python -m pytest tests` as a non-root user: 126 passed, 7 skipped (they need root, restic or
rsync). Read the rendered labels and template by eye. Not run in a real Traefik.

**Checks for the owner on percolator (read-only):**

```bash
sudo docker inspect -f '{{.Config.Image}}' vaultwarden
sudo docker logs --since 48h vaultwarden 2>&1 | grep -iE 'sso|refresh|token|expired|invalid' | tail -30
sudo docker logs --since 48h authelia 2>&1 | grep -iE 'refresh|vaultwarden' | tail -20
sudo sh -c 'test -f /srv/data/vaultwarden/config.json && grep -oE "\"sso[a-z_]*\": *[^,}]*" /srv/data/vaultwarden/config.json || echo "no admin overrides"'
```

Refresh errors in either log around the times of the logouts confirm the cause. Any `sso_` key in `config.json`
would override this change and has to go. (Run on 2026-12-26: both confirmed it, and there were no overrides.)

**Deploying.** Everyone must know their vault email and master password first (they type the master password
today, after Authelia). This pins 1.38.0 from PR 154, which upgrades the database one way: a working percolator
backup comes first, as for PR 154. Then on percolator: pull, `./compose.sh vaultwarden up -d`, then
`./render-configs.sh` and `./compose.sh authelia up -d --force-recreate`. Each client is signed out once and signs in with email and master password.
Then turn on each account's own two-step login (*Settings → Security → Two-step login*), since Authelia's
password no longer stands in front.

**Not checked.** The 403 for tunnel requests depends on Cloudflare sending `Cf-Connecting-Ip` through the tunnel
(it does by Cloudflare's docs; the README's checklist has the phone-on-mobile-data test). CrowdSec has no
Vaultwarden scenario, so failed vault logins aren't banned beyond Vaultwarden's own rate limit.

**How to undo.** Revert this commit, `./compose.sh vaultwarden up -d`, then render and recreate Authelia as above. The
secrets regenerate on the next `setup-secrets.sh` (a new OIDC secret, which is fine).

**Where we stopped / next step.** The owner runs the read-only checks, merges, and deploys after the percolator
backup works.

— Claude

## 2026-12-25 — meowGram to 3.0.0

**What.** The server and web images go from 2.0.0 to 3.0.0, together. Photos and alerts stay switched off
(the 2026-12-24 settings entry). Nothing on a node changed.

**Before `up` on percolator:** stop the server, take the dump and copy it off (the stack's README, "Upgrades"). 3.0.0 moves
the database from schema 6 to 10 when it starts, and 2.0.0 can't start on that.

**Evidence.** Both digests read from GHCR on 2026-12-25. meowGram's release run built
them from the tag `v3.0.0` after its full verification passed. Tests here: 115 passed, 12 skipped, 1 failed
(`test_repo_node_folders_hosts_as_root`), which fails the same way on `main` in this sandbox.

**Not checked.** The published images were not run: this sandbox can't download them. Nor percolator, a real iPhone or a real Immich.

**How to undo.** Before `up`: revert. After it: meowGram's `deploy/scripts/return_to_2.0.0.sql`, only until the first message in
a group, then revert. After that message, only the dump. Reverting this commit alone isn't enough.

**Where we stopped / next step.** The owner merges, takes the dump and updates percolator, then follows meowGram's
`docs/releases/release-3/rollout.md`.

— Claude

## 2026-12-25 — purrCafe 1.2.0

**What.** The image goes from 1.1.0 to 1.2.0, pinned by tag and digest: panels for tabbyTally and luwak, more kinds of home
controls, patched mail libraries and a new look. The settings came with the 2026-12-24 entry below.

**Why.** The owner released it on 2026-12-25 to get the two panels.

**Evidence.** The digest is what ghcr.io returned for tag `1.2.0` after the release workflow passed. purrCafe's own 37 server
tests pass on the released code. Fleet tests: 115 passed, 12
skipped, 1 failed (`test_repo_node_folders_hosts_as_root`), which fails the same way on `main` in this sandbox.

**Not checked.** percolator, grinder, and the panels against the real tabbyTally, luwak and Home Assistant.

**How to undo.** Revert, then `./compose.sh purrcafe pull && ./compose.sh purrcafe up -d` on percolator.

**Where we stopped / next step.** The owner deploys it, then follows `stacks/apps/purrcafe/README.md`, Bring up, 4 and 5.
## 2026-12-25 — pourOver gets its own model in LiteLLM

**What.** LiteLLM answers to a second model name, `pourover`: Gemma 4 31B on Venice (`google-gemma-4-31b-it`), on the same
endpoint and key as `default`. pourOver's stack now asks for that name, and `POUROVER_LLM_MODEL` is gone. `default`, which
Open WebUI uses, doesn't change.

**Why.** Gemma passed pourOver's eval; the chat model (`venice-uncensored`) hasn't been through it. Keeping them apart means
either can change without the other. The two share one key and its spending cap, and so does luwak (owner, 2026-12-24).

**Evidence.** The owner's run on grinder, through a temporary LiteLLM: 50 messages, 100% valid, 90% exact, 0 wrong deletes,
0 writes from questions, median 1.73 s. The pass mark is 90%. This file, rendered and run in a sandbox with the pinned LiteLLM
version and a stand-in for Venice, sent each name to its own model.

pourOver's image goes from 0.1.0 to 0.1.1 in the same change: the meowGram 2.0.0 fixes, and a reached spending cap no longer
answers with an error. Digest read from GHCR after the owner published the release (2026-12-25).

**Not checked.** The new name and image on grinder itself. pourOver isn't up yet.

**How to undo.** Revert this commit, `./setup-secrets.sh`, then recreate litellm (and pourover, if it is up).

**Where we stopped / next step.** On grinder: `./render-configs.sh`, then `./compose.sh litellm up -d --force-recreate --wait`
(chat is away for up to a minute). Then pourOver's bring-up (its README).

— Claude

## 2026-12-24 — purrCafe: settings for tabbyTally and luwak

**What.** purrCafe's stack gained `TALLY_URL`, `LUWAK_URL` and luwak's speak key, two shortcuts, and a firewall rule on grinder
that lets percolator reach luwak's port. Nothing on a node changed.

**Why.** The owner asked for both apps in the dashboard. The image pinned here, 1.1.0, ignores the new settings; the panels come
with purrCafe 1.2.0.

**Evidence.** The tests that ran before still pass. `test_repo_node_folders_hosts_as_root` fails in this sandbox with and without the change.

**Not checked.** Any node. That a container on percolator reaches grinder's Traefik and port 8791.

**How to undo.** Revert, then delete the percolator rule on grinder (`sudo ufw status numbered`, `sudo ufw delete <n>`).

**Where we stopped / next step.** The owner releases purrCafe 1.2.0; then its digest is pinned here, and the steps are in
`stacks/apps/purrcafe/README.md`, Bring up, 4 and 5.

— Claude

## 2026-12-24 — meowGram: settings for 3.0.0, all off

**What.** `stacks/apps/meowgram` can turn on photos through Immich and iPhone alerts through ntfy.sh, with two switches in
percolator's `.env.local`, both `false`. Its README has the steps. The images stay at 2.0.0, which ignores the new settings.

**Why.** meowGram 3.0.0 (its PR 63) has private groups, photos and alerts (owner, 2026-12-24). Its images don't exist until the
owner tags it, so there is no digest to pin yet; Dependabot proposes the bump, or it's done by hand.

**Evidence.** The compose file renders with both switches off. Tests: 115 passed, 12 skipped, 1 failed
(`test_repo_node_folders_hosts_as_root`), which fails the same way on `main` in this sandbox. meowGram's server tests and its
script back to 2.0.0 pass on Postgres 18.7, this stack's version.

**Not checked.** percolator, a real Immich, and ntfy.sh's delivery.

**How to undo.** Revert; nothing on a node changed.

**Where we stopped / next step.** The owner merges and tags meowGram, then this stack's images go to 3.0.0 (server and web together).

— Claude

## 2026-12-24 — tabbyTally 0.1.1

**What.** The image goes from 0.1.0 to 0.1.1: a connection check before a mailbox is saved, counts and a sync state for each
mailbox, "Delete and purge", and accounts that add themselves from bank emails. The stack's README gained the steps for an
update and for undoing one. No setting, folder or port changed.

**Why.** The owner asked for these after connecting the first mailbox on grinder.

**Evidence.** With this stack's file on a Mac, Docker volumes instead of the node's folders, made-up data and builds of both
releases' source: 0.1.0 started, was copied, was updated to 0.1.1 (database migration 7), and went back to 0.1.0 from the copy
with its person, history and sign-in intact. The web container reached a mail server on port 993, which the new check needs.

**Not checked.** grinder itself, a real mailbox, and pulling the private image. The release workflow started the published one.

**How to undo.** The stack's README, "The way back". Reverting this commit alone isn't enough.

**Where we stopped / next step.** The owner makes the copy and updates grinder.

— Claude

## 2026-12-24 — tabbyTally on grinder

**What.** A stack for tabbyTally (`stacks/apps/tabbytally`), optional on grinder, so luwak's briefing can have money lines.
Nothing on a node changed.

**Why grinder** (Claude's choice, open to change). luwak is there, and the two then talk inside the node. grinder had about
10.5 GB free on 23 Dec; tabbyTally used 180 MB when empty. cellar has more room, but it holds Home Assistant and the
backups, and luwak would need a firewall opening to reach it. To move it, move its name between the two `node.conf` files,
the optional lists in `fleet.json`, and its checks.

**Decided.** LAN and tailnet only, with the app's own passwords. Authelia can be added later without losing anything. The
keys it makes go into the encrypted backup, so a restore keeps the saved mailbox passwords.

**Verified** in a sandbox with a build of tabbyTally PR 5 and made-up data: it starts from this file, luwak's code reads the
briefing over the proxy network by container name, a dump restores on an empty database, and the tests pass but for the pin.

**Not checked.** grinder itself, Traefik's route and certificate, a real mailbox, the nightly backup.

**How to undo.** `./compose.sh tabbytally down` on grinder, then revert.

**Also on 24 December.** 0.1.0 gained a read-only MCP server and API for assistants (tabbyTally branch
`claude/assistant-access`, which contains PR 5). This stack ran an image of that code on a Mac, with Docker volumes
instead of the node's folders and other container names: `/mcp`, `/api/v1` and the briefing answered. `main` was merged in the same day.

**Later that day.** The stack was merged before the digest was in, so the pin tests failed on `main`; the digest is in now, read from the
registry and the same as in the release's notes. A build of the `v0.1.0` source ran from this file with made-up data: luwak's code read
the briefing, its key got 401 elsewhere, and a dump restored. The published image itself couldn't be pulled in the sandbox, but
the release workflow started it and restored a copy from it. The package stays private (owner); grinder has a token for it.

**Where we stopped / next step.** Follow the stack's README on grinder.

— Claude

## 2026-12-24 — Open WebUI signs in with Authelia

**What.** Open WebUI's accounts come from Authelia (client `openwebui`), and its own passwords and sign-up are off. LLDAP admins are
admins there, household members are ordinary users.

**Why.** The owner didn't remember making the account it had, and asked to delete its data and use Authelia instead.

**Choices.**
- OpenID Connect, not the login header Authelia sends: any container on the `proxy` network, or anyone on port 8081, could forge the header.
- A public client with PKCE, like OpenCloud's, so no secret is copied from percolator to grinder.
- Authelia still guards the page itself, so a second factor on `chat.${DOMAIN}` (PR 130) would cover this too.

**Evidence.** Authelia 4.39.28 with this template, Open WebUI 0.13.4 from PyPI with this compose file's settings, and a real browser, in a
sandbox with made-up users: the first admin became admin, a household member became a user, someone in neither group was refused, and
password sign-in and sign-up were refused. Fleet tests: 115 passed, 12 skipped, 1 failed (`test_repo_node_folders_hosts_as_root`, which
fails on `main` there too).

**Not checked.** The nodes themselves, LLDAP, Traefik in front, and the published Open WebUI image.

**Undo.** Revert, recreate Authelia and Open WebUI. Accounts made through Authelia have no password they know, so put the old data folder back too.

**Where we stopped / next step.** The owner: percolator first (render, recreate Authelia), then grinder: Open WebUI down, its data folder moved
aside, up again, sign in first.

## 2026-12-24 — Voice: luwak's sentences, and a first run without the hardware

**What.** `stacks/home/homeassistant/luwak-voice/`: two Home Assistant files and an install script, for "brief me" (luwak's
spoken briefing) and "clean the kitchen" (through `script.tingu_clean_room`). The satellite's compose file now sets
`PULSE_COOKIE`; without it the image only starts when the ops user is uid 1000. `docs/voice.md` says what the first room needs.

**Why.** Voice is part of luwak v0 (hard stop 2026-12-31), and nothing in `stacks/voice/` had ever run.

**Choices.**
- Home Assistant's own local agent does the house commands. luwak is asked for the briefing only, with a key that opens nothing else.
- Tingu's rooms get their own sentences, because Tingu rejects Home Assistant's room-clean command.
- The first room moves from sieve's to cellar's, as a proposal. sieve logged 8 unclean restarts from 12 to 19 December (read-only
  check, 2026-12-23), it is the home's DNS, and mochaPot's resolver wasn't answering.
- Whisper, Piper and the satellite have CPU and memory limits now, so speech can't crowd out the machine's other work.
- No hint words for Whisper: with them it heard "Turn off the bedroom light" in silence.

**Evidence.** In a sandbox, with a virtual mic and speaker: wake word, Whisper, Home Assistant 2026.11.2, Piper and the reply all
worked (`docs/voice.md`, "What was tried"). The typed sentences also worked on 2026.12.2. The install script was run against
this repo's Home Assistant stack: install, a second run, `--remove`, a wrong key and a broken file, which it undid. `host-setup.sh`
ran on Ubuntu 26.04 with systemd.
With the limits on: Whisper took 1.0 to 1.3 s per command and peaked near 700 MB, Piper near 360 MB, nothing was killed, and
lights, room cleaning, a timer and "brief me" still worked from the wake word.

**Not checked.** The real speaker, mic, room and i3; Debian 13; the published satellite image (its registry was blocked, so it
was built from source); the models' own download site (the same models came from GitHub); the real Tingu script and bulbs.

**Undo.** `luwak-voice/install.sh --remove` on cellar, then revert.

**Where we stopped / next step.** "What the first room needs" in `docs/voice.md`, then "Bringing up a room" on cellar (owner).
Separately: why sieve restarts, and mochaPot's resolver (owner).

## 2026-12-23 — luwak on grinder, public half

**What.** A new optional app, `stacks/ai/luwak`: a personal assistant inside Open WebUI that answers from the public
purrMonster repos and links each answer to its note. Pinned image 0.2.0; 0.2.2 since 2026-12-24 (follow-ups after a house command, a failure log). Also its Gatus check.

**Why.** The owner's luwak v0 (hard stop 2026-12-31) runs on grinder, next to Open WebUI and the embedding worker (owner, 2026-12-23).

**Choices.**
- Private notes are off: their Venice and vault settings are here but blank. The owner wants Authelia's two-factor first.
- No route of its own. Port 8791 is open to sieve for Gatus, and to cellar so that Home Assistant can speak the briefing. Chat needs luwak's key and the owner's Open WebUI account.
- No backup: the repo copies and the search index are made again from GitHub.
- Claude is reached with the owner's own plan token, so nobody else may use it.
- The settings for the house, the briefing and email are here already, all optional.

**Evidence.** The stack ran in a sandbox with made-up settings and a local build of luwak: healthy, all seven repos indexed
(2,156 passages), about 104 MB, the right notes found for "Which node runs Vaultwarden?", another account refused.
Fleet tests: 114 passed, 12 skipped, 1 failed (`test_repo_node_folders_hosts_as_root`, which fails on `main` there too).

**Not checked.** The published image itself, a real answer from Claude, the embedding worker, and the Open WebUI connection.

**Undo.** `./compose.sh luwak down`, remove the connection in Open WebUI, then revert. `/srv/data/luwak` can be deleted.

**Where we stopped / next step.** "Before the first up" in the stack's README.

## 2026-12-23 — meowmery on grinder

**What.** A new optional app, `stacks/apps/meowmery`, at `meowmery.${DOMAIN}`: voice memos, files and text become notes in
the vault on Forgejo. LAN and tailnet only. Its code is now its own repo, `purrMonster/meowmery`, and this pins its first
image, 0.1.0. Also its Gatus check, Homepage tile and backup.

**Why.** The owner wants meowmery running again (2026-12-23), on grinder next to the vault.

**Choices.**
- The page is behind Authelia and then lets in one login only, because it shows note titles. `/api/v1` has no Authelia, since
  phones and scripts can't follow a login page; it takes meowmery's own tokens.
- Traefik sends a key with the login header. Without it, any container on the `proxy` network could pretend to be the owner.
- Up to 3 GB while it turns speech into text, 1.5 of 2 cores. A look at grinder on 2026-12-23 found about 10.5 GB free.
- The linker, which sends notes to Claude, is off.

**Evidence.** The stack ran in a sandbox behind the same Traefik image, with a made-up vault and a stand-in for Authelia: the
page opened through the login, a token opened the API, and forged login headers got 401 through the API route and from another
container. Fleet tests: 114 passed, 12 skipped, 1 failed (the same one that fails on `main` there).

**Not checked.** The published image itself (that run used a local build of the same code), real speech, the real Authelia,
and a push to the real Forgejo.

**Undo.** `./compose.sh meowmery down`, then revert. Notes already made stay in the vault.

**Where we stopped / next step.** Forgejo first, with the vault restored. Then "Before the first up" in the stack's README.

## 2026-12-23 — Forgejo for the meowmery vault, on grinder

**What.** A new optional app, `stacks/apps/forgejo`, at `git.${DOMAIN}`: the private Git server from the old
meowmery VM, with the owner's notes. LAN and tailnet only. Also its Gatus check, its Homepage tile and its backup.

**Why.** The owner wants meowmery running again, and luwak needs the vault. The old VM is gone; its export of
2026-12-17 has Forgejo's data.

**Choices.**
- grinder, next to Open WebUI and (soon) luwak. Capped at 512 MB, because grinder's plan is already 11 to 14 GB of 16.
- The same version the old VM ran (16.0.6), so the restore isn't also an upgrade.
- No Authelia: Git clients can't follow a login page. So `git` is in the tunnel's not-public list, and a test keeps it there.
- Optional in `fleet.json`: starting it before the restore would create an empty server in its place.

**Evidence.** The export's database passes SQLite's integrity check, and `git fsck` is clean on the vault and
meowmery-stack repos. Fleet tests: 114 passed, 12 skipped, 1 failed (`test_repo_node_folders_hosts_as_root`, which
fails the same way without this change in the sandbox they ran in).

**Not checked.** The image hasn't been started with this compose file: its registry wasn't reachable from the sandbox. The
restore steps haven't been run. Memory use is a guess.

**Undo.** `./compose.sh forgejo down`, then revert. The export on the Mac stays as it is.

**Where we stopped / next step.** The owner merges, then follows "Restore from the old VM" in the stack's README. Next:
meowmery's dashboard and capture, which need a published image. Its jobs that send notes to Claude stay off until the
owner asks for them.

## 2026-11-29 — Ecovacs: a stopgap login fix in the repo, instead of waiting

The owner changed the 2026-11-27 call ("wait") and asked for a fix. Upstream
had nothing new: home-assistant/core#194725 open with no maintainer reply or
linked PR, deebot-client still 18.8.0, HA stable 2026.11.3 (the daily check,
2026-11-28). An open, unmerged deebot-client PR,
DeebotUniverse/client.py#1920, targets exactly this: it logs in with the app's
`user/login2` and finishes a flagged login with an emailed code
(`EMAIL_LOGIN_RISK_CHECK`, `user/loginByRiskVerify`), never calling the
`sendEmailVerifyCode`/`EMAIL_VERIFY_DEVICE` request that returns `0003`.

Added `stacks/home/homeassistant/ecovacs-login2/`: HA 2026.11.2's Ecovacs
integration as a custom integration, using a vendored copy of 18.8.0's
`authentication.py` with that PR applied (`_deebot_auth.py`) and passing it the
plain password, plus `install.sh` (install, or `--remove`, which recreates the
container) and a README with the why, the checks and the way back. Requires
deebot-client 18.8.0 from PyPI; no patched build of the library.

Checked in Claude's sandbox on 2026-11-29 (README, "Checking it"): the PR's 47
authentication tests pass against the vendored module on 18.8.0 (9 fail on
plain 18.8.0); HA's Ecovacs tests at tag 2026.11.2 with 18.8.0: 114 passed, 2
failed, the same 2 as the stock integration (T80 Omni snapshots, not this
robot); a new end-to-end config-flow test (`tests/test_login2_flow.py`, fake
Ecovacs, country IN) passes, and fails on the stock integration. `bash -n` and
shellcheck clean. Not run on cellar, and not tried against the real Ecovacs
servers: that needs the owner's account.

- [ ] Run `install.sh` on cellar, then add Ecovacs (Cloud, India) with the emailed code; the N50 Pro Omni appears (owner)
- [ ] If it fails: the `deebot_client` debug log (masked) to PR #1920 / core#194725
- [ ] `install.sh --remove` before or with the HA upgrade that fixes core#194725 (README, "Remove it")
- [ ] The daily Ecovacs check (scheduled task) can't read GitHub's API for home-assistant/core and DeebotUniverse/client.py; recreate it from a chat with those repos added, or delete it once this works (owner)

**Branch**: `claude/ecovacs-login2`, off `main` at c44490f.

## 2026-11-27 — WiZ bulbs need signed commands; a stopgap integration in the repo. Ecovacs login blocked upstream

**WiZ.** Every on/off from Home Assistant failed with `Error while communicating
with the WiZ device`. Checked from cellar (the homeassistant node) on 2026-11-27: the bulb at
`192.168.1.101` (WiZ RGBW Tunable E8F48C) answers ping and an
unsigned `getPilot` on UDP 38899 at RSSI -41, and its reply carries `"env":"pro"`
and an `hmac`: newer firmware that rejects unsigned `setPilot` with `-32602`.
Not the network, not DHCP. Home Assistant 2026.11.x can't sign (pywizlight 0.6.3);
home-assistant/core#194638 adds a signing-key field (open, unreviewed).

Added `stacks/home/homeassistant/wiz-signing/`: that PR's WiZ integration
(commit `34c32b7`, pywizlight 0.6.7) as a custom integration, and `install.sh`
to install it on the node that runs homeassistant (copies to
`$DATA_DIR/homeassistant/custom_components/wiz`, restarts HA) or `--remove` it.
Its README has the why, the key and the way back. Checked here: the PR's imports
exist in 2026.11.2, pywizlight 0.6.7 is on PyPI and takes `signing_key`,
`bash -n` clean, `pytest tests` 84 passed (test_groom_record.py skipped: needs
Python 3.11, the Mac VM has 3.10). Not run on a node.

- [ ] Run `install.sh` on the homeassistant node, reconfigure each WiZ entry with the `udp_signing_key` (owner: the key is in the WiZ app), toggle a light
- [ ] `install.sh --remove` before or with the HA upgrade that includes #194638

**Ecovacs** (DEEBOT N50 Pro Omni): setup fails. Login returns 1013 (device
verification) and the follow-up `user/sendEmailVerifyCode` returns `0003
Parameter error`; reproduced from Claude's sandbox with a throwaway address, so
Ecovacs changed the request, not the account. Upstream:
home-assistant/core#194725. Owner's call: wait. A daily scheduled check (Claude,
18:43 IST) reports when it's fixed.

- [ ] Re-add Ecovacs once a release fixes #194725 (owner)

**Branch**: `claude/wiz-signing`, off `main` (not pushed). Independent of
`claude/immich-to-grinder`.

## 2026-11-24 — Karakeep, FitTrackee and Traccar to mochaPot, set aside for now

**What.** The owner was worried about percolator's memory (one 8 GB stick so
far) and its 256 GB disk, and asked for apps to move. Claude advised against
moving most of the household apps to grinder (already the fuller box in
memory, and on USB Ethernet), against Home Assistant on percolator (one
failure would take sign-in and the house together), and for moving only what
is heavy and grows. The owner decided: **Karakeep, FitTrackee and Traccar go
to mochaPot, optional, and are set aside for now** (2026-11-24 23:52 IST).
Everything else stays: the household apps on percolator, Home Assistant and
ESPHome on cellar.

**Changed** (branch `self-tracking-to-mochapot`):

- The three out of percolator's `node.conf`, into mochaPot's after Music
  Assistant, and optional in `fleet.json` (so `--all` skips them); Karakeep's
  Meilisearch prerequisite moves with it.
- Their routers use `authelia-forwardauth@file` (the shared Traefik's
  ForwardAuth to percolator), as they did on grinder. **Caveat:** that is the
  same cross-node ForwardAuth that doesn't redirect for Komodo on cellar
  (Backlog), so check it there first.
- Tunnel routes and Gatus checks to mochaPot; DNS and firewall tests follow.
- READMEs (percolator's and mochaPot's: apps, ports, data, first visits), the
  hardware doc (rows, why, failure and memory tables), MAP, carry-over map,
  migration plan (phase 7, step 6), image upgrades.

**Way back:** the commit reverts cleanly; nothing ran on a machine. If the
loop on percolator already started any of the three, `./compose.sh <app> down`
there; their data folders are empty.

## 2026-11-23 — percolator and grinder surveyed; disks as installed; grinder takes the growing data

**What.** The owner ran a hardware survey on two machines (pasted in chat,
2026-11-23 IST) and decided, in chat at 22:11 and 22:13 IST:

- The ThinkCentre M710q now at `192.168.1.163` (DHCP) is **percolator**; the
  HP x360 at `192.168.1.119` (USB adapter, no Wi-Fi: the board) is **grinder**.
- **The disks stay as installed**, which swaps the 2026-11-22 plan's two:
  percolator boots from the 256 GB EVM NVMe (cellar's old system disk),
  grinder from a 1 TB WD SN530 NVMe. The old Seagate ST1000LM035 is in
  percolator's 2.5" bay for now, holding an installer image.
- **Immich moves from percolator to grinder**, onto the big disk and beside
  its machine learning.
- **OpenCloud follows it** (owner, 22:31 IST), for the same disk: with both on
  grinder, percolator's 256 GB holds only small, slow-growing data.
- **Paperless too, and grinder's self-tracking and house apps leave**
  (owner, 22:49 IST; Claude proposed the split by role and the owner chose
  it): Karakeep, FitTrackee and Traccar to percolator (behind sign-in, like
  the rest there), ESPHome to cellar beside Home Assistant, Speedtest Tracker
  to sieve (it measures the line; small, nothing depends on it).

The owner had also weighed percolator on the x360; Claude advised against it
(same CPU class, all ingress through a USB adapter, the voice rooms) and the
owner kept percolator on the ThinkCentre.

**What the surveys showed** (`docs/hardware.md`, "Checked on the machines"):
both UEFI, Debian 13, kernel 6.12.117, AVX, SSH up with password login still
on, clocks synced. The M710q has one 8 GB stick (ChannelB empty) and Intel
Bluetooth. The x360 has a mixed pair (SK Hynix + G.Skill 3200, both at 2133).

**Changed** (`claude/immich-to-grinder`):

- `immich` and `opencloud` out of percolator's `node.conf`, into grinder's
  after `immich-ml`. OpenCloud keeps `OC_OIDC_ISSUER` on Authelia, now
  reached through Pi-hole's record; its router names the `cloudflare`
  resolver; its upgrade-gate prerequisite moves to grinder in `fleet.json`.
- Immich reaches its ML as `immich-machine-learning:3003` on grinder's `proxy`
  network; `IMMICH_ML_URL` is gone. immich-ml publishes no port and its
  `firewall` file is removed.
- Mail: percolator's relay at `192.168.1.11:587` (grinder is already in
  `MAIL_RELAY_CLIENTS`; the certificate carries that address), with a copy of
  the relay's `ca.crt` on grinder (Immich README).
- The shared `stacks/network/traefik` (grinder, cellar, mochaPot) gets
  `readTimeout: 0s`, as traefik-ingress has, so long uploads aren't cut at
  60 s; Immich's router names the `cloudflare` resolver.
- The tunnel route and the Gatus check point at grinder; Pi-hole's record
  follows on the next render on sieve and mochaPot.
- `docs/hardware.md` (both rows, the failure and memory tables, disks), the
  migration plan (both apps in phase 8, grinder's Traefik first), READMEs,
  MAP, carry-over map, `docs/image-upgrades.md` and `docs/recovery-kit.md`
  (OpenCloud's gate and secrets are on grinder).
- grinder's `local.env.example` gains `LLDAP_ADMIN_GROUP` and
  `LLDAP_HOUSEHOLD_GROUP` (same names as percolator's) for OpenCloud's roles.
- Paperless: out of percolator, into grinder after OpenCloud; mail to
  `${PERCOLATOR_LAN_IP}` instead of `mail-relay`; its router names the
  resolver; `PAPERLESS_OCR_LANGUAGE` moves to grinder's env example.
  `mail-relay/require-bundle.sh` now builds `bundle.crt` itself on a node with
  a copied `ca.crt` and no relay (before, only the relay's own `prepare.sh`
  made it, on percolator), so Paperless's `SSL_CERT_FILE` (mail and its OIDC
  login) works on grinder. The relay README says how to copy the CA.
- Karakeep, FitTrackee, Traccar: into percolator's `node.conf` after FreshRSS;
  their ForwardAuth label is `authelia@file` (percolator's middleware name,
  not the shared Traefik's `authelia-forwardauth@file`). Tunnel routes and
  Gatus checks to percolator; Karakeep's Meilisearch gate in `fleet.json` too.
  Ports 3030, 5001, 8082 and Traccar's 5055 are now percolator's.
- ESPHome: into cellar's `node.conf` after Home Assistant; host-networked
  there too, its firewall unchanged; Gatus under cellar.
- Speedtest Tracker: into sieve's `node.conf`. traefik-edge has no Docker
  provider, so its route moved from labels to `traefik-edge/dynamic/sieve.yml`;
  persianPerch reads it at `${SIEVE_LAN_IP}:8765`; Gatus under sieve.
- Node READMEs (grinder, percolator, cellar, sieve), hardware, MAP, README,
  migration plan, carry-over map, recovery kit, image upgrades.
- Tests: the backup test finds Immich in grinder's plan; the DNS test sends
  `opencloud`, `immich` and `paperless` to `.14`, `karakeep` to `.11`,
  `esphome` to `.12`, `speedtest` to `.10`; the host-networked firewall test
  checks ESPHome on cellar and FitTrackee's route rule on percolator; a new
  test builds the bundle from a copied CA and picks up a replaced one.

**Open**

- percolator's second stick (16 GB planned; one in).
- No CrowdSec in front of Immich, OpenCloud or Paperless on grinder (Backlog).
- Traccar's phone setting points at the old address (Backlog).
- The Seagate: still meant for the offline copies; long SMART test and wipe.

**Undo.** Revert the branch's commits: every app returns to where the
2026-11-22 plan had it, Immich with `IMMICH_ML_URL=http://192.168.1.14:3003` and
immich-ml's firewall file.

## 2026-11-22 — Layout by failure: Home Assistant to cellar; disks recounted; backups before percolator

**What.** The owner recounted the disks and asked Claude to decide the split of
apps across the machines by function and by what each failure takes down,
memory included. Decided (Claude, at the owner's request):

- **Machines as planned.** percolator stays on its ThinkCentre (ingress and
  sign-in on built-in Ethernet); grinder stays on the x360 board.
- **Home Assistant moves from mochaPot to cellar.** Built-in Ethernet instead of
  a USB adapter; not percolator, so the house keeps working when sign-in is
  down; cellar is the quietest node. The cost: cellar now carries Home
  Assistant and backups together. Music Assistant stays on mochaPot (owner).
  The kiosk shows Home Assistant on cellar at `http://192.168.1.12:8123`.
- **Disks** (owner's count: two 1 TB, one 512 GB and one 256 GB NVMe, two
  256 GB SATA SSDs, two 128 GB M.2 SATA, plus roastery's own 1 TB): grinder on
  the 256 GB NVMe (the old plan's "512 GB Intel NVMe" for grinder was wrong);
  the 512 GB NVMe kept for roastery (owner); spares are a 256 GB SATA SSD
  (sieve's kind) and a 128 GB M.2 SATA (mochaPot's kind). No spare for the 1 TB
  drives.
- **Memory unchanged:** 8 / 16 / 16 / 8 / 16 GB.
- **Backups before percolator** (owner, 2026-11-21): the migration plan's
  phases 4 and 5 swapped. Backups are phase 4, with only sieve and cellar;
  each later node joins in its own phase.

The table of what each failure stops, and the memory estimates, are in
`docs/hardware.md`, "When a node goes down".

**Changed.** `nodes/cellar/node.conf` and `nodes/mochaPot/node.conf` (APPS);
the voice firewalls (`$CELLAR_LAN_IP`); cloudflared's route for
`homeassistant`; the Gatus check (now under cellar's switch); purrCafe's and
persianPerch's Home Assistant URL; the kiosk's `KIOSK_URL`; the HA README's
`trusted_proxies`; tests; `docs/hardware.md`, `migration-plan.md`, `voice.md`,
`MAP.md`, `carry-over-map.md`, the node READMEs, `fleet.json`. Pi-hole's record
for `homeassistant` follows from `node.conf` (`refresh-dns`).

**Not done.** Nothing on a machine. sieve's firewall still has the three voice
rules from mochaPot (applied 2026-11-19); re-run and delete, as in the backlog.

## 2026-11-18 — W4 and W5: voice in each room; the tailnet step

**What.** The owner asked to finish W4 and W5. Both are written; neither has
run on a machine. Also fixed steps 4 and 5 of phase 1 in the migration plan,
which an earlier edit had run together.

**W4, voice** (`stacks/voice/`, [docs/voice.md](docs/voice.md)). Each
ThinkCentre (sieve, percolator, cellar) runs three apps:

- `whisper`: speech to text, `rhasspy/wyoming-whisper` 3.8.1.
- `piper`: text to speech, `rhasspy/wyoming-piper` 2.5.3.
- `voice-satellite`: Linux Voice Assistant 1.1.18, which handles the wake
  word, the mic and the speaker.

Home Assistant on mochaPot is the only client.

Decisions (Claude's, open to change):

- **Satellite: Linux Voice Assistant**, not Wyoming Satellite. Wyoming Satellite
  is no longer maintained, and Linux Voice Assistant replaced it. It speaks the
  ESPHome protocol and has the wake word built in, so there's no openWakeWord
  service.
- **Audio through the ops user's PipeWire**, over its PulseAudio socket, which
  is how the image expects it. `host-setup.sh` installs PipeWire and sets it up
  for a headless node:
  - lingering, so it runs with nobody logged in;
  - a WirePlumber setting so it doesn't wait for a logged-in seat.

  `prepare.sh` won't start the satellite without the socket.
- **Only mochaPot is let in.** Neither protocol authenticates, so each app's
  firewall file allows mochaPot alone: 10300 and 10200, plus 6053 and mDNS for
  the satellite. The satellite's peripheral API, which listens everywhere by
  default, is switched off.
- **Whisper model `base-int8` to start** (`VOICE_WHISPER_MODEL`, fleet.env).
  Not measured: the first room settles it. percolator's
  `local.env.example` has the `tiny-int8` line ready.
- **Images one release back:** Whisper 3.9.0 and Piper 2.5.4 both came out on
  2026-11-17.

**W5, the tailnet.** The old init's tailscale step is now the payload's
`tailnet` step (`payload/purrbrews-node.sh`). It runs only when named:

```
… bash -s -- --user barista -- <node> --only tailnet
```

It refuses to run together with `network`. Settings are in
`payload/payload.env`. It does the same as the old step:

- `--netfilter-mode=off`, so UFW is the only gate: 22 on `tailscale0`, and
  41641/udp.
- On cellar and grinder, the subnet routers: forwarding, the UFW route rules
  for 443 and 53, and the NAT unit.
- An auth key by file only, deleted once used.

**Fixed along the way:**

- The route was `192.168.1.0/23`, which is not a network (a /23 starts on an
  even third number). An earlier address sweep had turned the old
  `192.168.0.0/23` into it, in both the policy and the README, and Tailscale
  would have refused it. It's `192.168.0.0/23` again, which holds the house's
  `192.168.1.0/24`. A test now checks the route against `LAN_CIDR` and the
  policy's auto-approver.
- The Remote Desktop grant (for roastery) is out of `tailscale/policy.hujson`.
  `tailscale/README.md` is rewritten without roastery or the old init.

**Evidence** (sandbox, 2026-11-18):

- **Voice:**
  - `docker compose config` renders all three apps with sample settings,
    including the room-name default.
  - Digests were read from Docker Hub's tags API (its registry endpoint refused
    this sandbox) and from GHCR.
  - The images themselves weren't run: there's no Docker daemon here.
- **Tests:** 113 passed as root, 116 as an unprivileged user. New ones:
  - voice on exactly the three ThinkCentres;
  - its firewall rules from mochaPot only, on each;
  - the tailnet step only when named;
  - the route and the policy agree;
  - the step run as root against stand-in `tailscale`/`ufw`/system commands.
    A router gets the NAT unit, forwarding and `--advertise-routes`, and the
    key is passed as `file:` and deleted. A plain node gets none of that.
    With no key and no terminal it doesn't run `up`.
- shellcheck is clean.

**Not checked:** `host-setup.sh` (it needs systemd user sessions; none here),
the real images and devices, and a real `tailscale up`. These are phases 9 and
10, in the Backlog.

**Undo:** revert the commits. Nothing outside the repo changed.

**Next:** W6, the node READMEs, as each node comes up. Everything else is the
owner's phases.

## 2026-11-18 — W3: the recovery kit, built from americano

**What.** The owner said "next?" after W2 merged. W3 was next in
[the plan](docs/migration-plan.md): flask, the offline recovery kit, was built by
PowerShell on roastery, which is gone. It's now `recovery/`, in bash, for
americano. What goes on the sticks and in the vault is unchanged in kind.
Nothing ran on a node or on a stick.

**What's new:**

- `recovery/make-flask.sh`, ported from `make-flask.ps1`. It has the same
  steps (download, verify against the pinned keys, stage, write, read back) and
  the same `--prepare` and `--check` modes. It finds sticks with `diskutil` on
  macOS and `lsblk` on Linux. It keeps macOS's leftovers (`._` files, Spotlight)
  off the sticks and out of the checks, and packs the boot-time archive as root
  whoever builds it.
- `recovery/fill-vault.sh`, ported from `fill-vault.ps1`. It reads over SSH, and
  values go to `keepassxc-cli` on stdin only.
- `recovery/vault.tiers`: the vault list in one place, which the script reads
  and two tests check against the doc and against the apps' `secrets*.conf`.
- `recovery/RECOVERY.md`, rewritten for this fleet. Case B is now "cellar is
  gone".
- `docs/recovery-kit.md`, which replaces `docs/flask.md`.
- `recovery/live/` came over unchanged apart from comments.

**Decisions** (Claude's, open to change):

- **The name stays flask**, and so do the labels FLASK-A and FLASK-B: stick A
  already has Ventoy and that label (2026-09-30).
- **Ventoy is installed from Linux**, because there's no macOS installer: a
  node, or stick A booted on a ThinkCentre. Commands in the doc.
- **Mac tools added:** restic, rclone and the KeePassXC `.dmg` for both Mac
  architectures, because americano is now where the kit gets used.
- **Versions:** restic 0.19.1, rclone 1.76.0 (6 November, a security release),
  Debian Live 13.7.0. KeePassXC stays on **2.7.12** even though 2.8.0 came out
  on 4 November: 2.7's AppImage is the one proven in the live system. Try 2.8 at
  the yearly check, with a boot.
- **Vault list brought up to date:**
  - Added `CAFE_APP_ENCRYPTION_KEY` and `CAFE_ACTUAL_ENCRYPTION_PASSWORD`
    (Tier 2), `MAIL_RELAY_PASSWORD` and `LLM_UPSTREAM_API_KEY` (Tier 4).
  - Dropped `OPENCLOUD_THUMBNAILS_TRANSFER_TOKEN` (gone in OpenCloud 9.1) and
    roastery's Windows password.
  - `PIHOLE_WEBPASSWORD` is only the secondary's; the primary has none.
- **Boot test on a ThinkCentre with the cable out**, not in a VM: Apple Silicon
  can't boot x86, and a VM doesn't test the firmware anyway.

**Evidence** (sandbox, 2026-11-18):

- `./make-flask.sh --prepare` for real, against the live sites:
  - All four pinned keys imported with matching fingerprints.
  - Signatures were good on Debian's SHA512SUMS, restic's and rclone's
    SHA256SUMS, and all four KeePassXC files.
  - Every download matched its signed checksum, and LiveInjection matched its
    pinned hash.
- Written onto two stand-in sticks (folders): 146 files each read back against
  `SHA256SUMS`, and `sha256sum -c` agrees. The restic and rclone binaries from
  the stick run (`restic 0.19.1`, `rclone v1.76.0`). Both archives are owned
  0/0, with 755 on dirs and scripts and 644 on the desktop files. `ventoy.json`
  names the 13.7.0 ISO.
- Failures stop it, as they should:
  - An edited restic SHA256SUMS gave "signature not good … no stick was
    touched".
  - An edited download gave "checksum mismatch", and the file was deleted.
- Tests: 108 passed. New ones in `tests/test_recovery.py`:
  - the list against the doc and the apps;
  - no bash 4 features;
  - `fill-vault.sh` against a stand-in keepassxc-cli: values never in its
    output or arguments, and only what changed is rewritten;
  - `--check` catches a changed file and notes extras.
- shellcheck is clean; CI now shellchecks `recovery/` too.

**Not checked:** a real stick, macOS (`diskutil`, `plutil`, bash 3.2; building
bash 3.2 here wasn't allowed), the real `keepassxc-cli`, and a boot of the new
build. All are in the Backlog.

**Undo:** revert the commit. Nothing outside the repo changed. The old kit is
still in `deprecated/`.

**Next:** the owner's part of phase 5, then flask the same day. In code, W4
(voice) is next.

## 2026-11-18 — W2: the backup repository moves to cellar (code)

**What.** The owner said "next" after W1; W2 was the next item in
[the plan](docs/migration-plan.md). The restic repository now lives on cellar,
in an SFTP-only account, and nothing in the backup code wakes or names
roastery any more. Nothing ran on a node.

**Decisions** (Claude's, open to change):

- **One account for every node, cellar included.** cellar backs itself up over
  SFTP to its own address, like the others. So every file in the repository
  belongs to the account, and any node can read the index another wrote. If the
  hub wrote by path as root instead, its files would be root's and unreadable to
  the rest. Only `drive-sync.sh` reads the folder by path (as root, read-only),
  which was the plan's "let the hub read its own repository by path".
- **Where:** chroot `BACKUP_REPO_ROOT=/srv/backup` (new in `stacks/fleet.env`),
  the repository at `/srv/backup/restic`, seen by the nodes as `/restic`, so
  `BACKUP_REPOSITORY` didn't change. `/srv` must be on cellar's NVMe.
- **One keys file.** `restic/dump-store.keys` became `restic/backup.keys`.
  `repo-setup.sh` and `dump-store-setup.sh` both read it, and cellar's own key
  goes in without a line. Each key is pinned to its node's address (`from=`).
- **rclone stays as restic's SFTP transport.** It was there for Windows; Linux
  wouldn't need it, but it's the path the tests and the old fleet exercised.
  Its built-in remote was renamed `pbroastery` → `pbrepo`.
- **Drive authorization** now runs `rclone authorize` on americano, not roastery.
- **Account name:** `restic` at first, against the cat-breed rule; the owner
  chose `burmilla` the same day.

**Changed:** `stacks/_lib/restic-env.sh` (no wake-on-LAN; `parse_repo`,
`reach_repo`, `repo_local_path`), `stacks/_lib/backup.sh` (`keys` prints one
line for `backup.keys`; `install` also removes a leftover
`purrbrews-wake-roastery` unit), every script in `stacks/backup/restic`, the new
`repo-setup.sh` (with `--check`, which changes nothing), its README, the
systemd unit comments, `stacks/README.md`, `docs/operations.md`,
`docs/migration-plan.md`, and a stale line in `tailscale/README.md`.

**Two existing bugs fixed on the way**, both in files W2 had to change:
`dump-store-setup.sh` looked for nodes in `stacks/<node>` (gone since the
restructure), so it would have refused every line. And its `sshd -T | grep -q`
check warned falsely: with `pipefail`, grep quitting early SIGPIPEs sshd.

**Evidence:**

- Tests: 96 passed as root (the root-only drive-sync and nightly ones
  included); 100 passed as an unprivileged user (the eight that refuse root);
  shellcheck clean. New tests check: the repository is on the hub; nothing live
  wakes roastery; `repo_local_path`; `repo-setup.sh --check` pins each key to its
  address; and it refuses bad lines.
- In the sandbox, against a real OpenSSH server (2026-11-18): `repo-setup.sh`
  made the account and the chroot and reloaded sshd. `restic-init.sh` created the
  repository through the account. A backup and `snapshots` worked. All 14 files
  in the repository were owned by `restic`. A shell command was refused ("This
  service allows sftp connections only"). `sftp` saw only `/restic`, and
  `cd /etc` failed. The same key from another address got "Permission denied".
  `drive-sync.sh` copied the folder by path, and the copy opened with restic.
- Re-run as `burmilla` after the rename (2026-11-18, fresh account): setup,
  init, a backup and `snapshots` worked, with no file in the repository owned by
  anyone else. The rename turned up a fault, now fixed: the account's home had
  been a fixed `/var/lib/purrbrews-repo`, so a renamed account would get a home
  owned by the old one, and sshd ignores keys there. It is `/var/lib/<account>`
  now.

**Not done:** nothing on cellar. Phase 5 is still the owner's: the account,
`restic-init.sh`, each node's keys and `enable`, the restore test.

**Undo:** revert the commit. Nothing outside the repo changed.

**Next:** W3, the recovery kit, or phase 1's owner checks; the plan's order
is the owner's to choose.

## 2026-11-18 — W1: the bootstrap payload; Pi-hole's fleet list fixed

**What.** The owner asked to start the payload. `payload/` is what
purrbrews-bootstrap runs after its own steps to make a machine a node
(`payload/README.md`). `purrbrews-node.sh`, the entry script, does these
steps, each safe to run again:

1. `packages`: installs NetworkManager.
2. `repo`: clones the repo as the ops user; a re-run only fetches.
3. `node`: checks the node exists in `nodes/`.
4. `folders`: makes `/srv/data`, `/srv/media` and `/etc/purrbrews`, and writes `/opt/purrbrews/.env`.
5. `hosts`: lists the other nodes in `/etc/hosts`.
6. `timers`: installs the daily fetch, which never moves the checkout.
7. `network`: last, sets the static address and fixed MAC, detached, with a rollback.

Built from the old `init/`. Node addresses, gateway, LAN and timezone are
read from `stacks/fleet.env` in the new checkout: one source. Root runs only
the payload's own verified files, never files from the checkout, which the
ops user can write to.

**Found on the way.** `stacks/_lib/refresh-dns.sh` still called
`init/purrbrews-mac.sh`, which moved to `deprecated/` on 2026-11-16, so
rendering Pi-hole's records on sieve and mochaPot would have failed. The
tests stub that call, so they didn't catch it. It now reads
`scripts/fleet-macs.sh`, which shares the payload's fleet list
(`payload/lib/fleet.sh`). A test now fails if live code calls the archive.

**Evidence.**
- **MACs unchanged:** `bash scripts/fleet-macs.sh` gives each node the MAC
  the old fleet had (sieve `02:33:68:72:0b:17`, as in `deprecated/README.md`).
- **Tests:** `tests/test_payload.py` (new) runs the `repo`, `node`,
  `folders` and `hosts` steps twice as root against a throwaway checkout and
  an unprivileged ops user. It also checks the MACs, overrides and broken
  lists, the Pi-hole records, and that network is the last step and asks first.
- **Full suite:** passes as root (90+9 run, 8 skipped) and as a normal user.
  shellcheck is clean, and CI now also lints `payload/` and `scripts/`.

**Not done.** The `packages`, `timers` and `network` steps haven't run on a
machine. The payload isn't served from americano yet. Tailscale is still phase 10.

**How to undo.** Revert this entry's commit. Nodes made with it keep their
`.env`, timer and network profile; `nmcli connection delete purrbrews-<iface>`
undoes the address.

**Next step.** The owner serves the payload from americano; then one fresh
machine through the one-liner, twice (phase 1), before sieve.

## 2026-11-18 — Disks re-planned: the ThinkCentres don't boot from M.2 SATA

**What.** The owner reported that the ThinkCentres don't boot from the 128 GB
M.2 SATA drives, so those two are the x360s' boot drives, and that the x360
board (grinder) has a 2.5" SATA bay as a second drive slot. The disks were
re-planned around that (`docs/hardware.md`):

| Node | Was (2026-11-16) | Now |
|---|---|---|
| sieve | 128 GB M.2 SATA | 256 GB SATA SSD (2.5" bay) |
| percolator | 256 GB SATA SSD (OS) + 1 TB NVMe | 1 TB NVMe (OS and data) |
| cellar | 1 TB NVMe | unchanged |
| mochaPot | 128 GB M.2 SATA | unchanged |
| grinder | 512 GB NVMe | unchanged (owner) |

The second 128 GB M.2 SATA drive is the spare, which matters because
mochaPot's SanDisk has a history of command timeouts. grinder's 2.5" bay
stays free.

**Why.** Claude first proposed the 512 GB NVMe for sieve and the 256 GB SSD
in grinder's bay. The owner kept the 512 GB on grinder and put sieve on the
256 GB SSD (2026-11-18 00:48 IST). The old HDDs stay the offline backup copies.

**Changed.** `docs/hardware.md`, and the disk comments in the
`local.env.example` files: percolator now has one disk, and sieve's is the
SATA SSD.

**How to undo.** Revert this entry's commit.

**Next step.** The remaining machine checks (including that a ThinkCentre
boots from a 2.5" SATA SSD); then W1, the bootstrap payload.

## 2026-11-17 — The owner's answers to the 2026-11-16 entry

**What.** The owner answered the open decisions in the Backlog (in chat,
2026-11-17 21:28 IST). Recorded here and applied on `claude/stack-rebuild`.

- **P1 to P9 confirmed** as written below: machines, addresses, the repository
  on cellar, Immich ML on grinder, LiteLLM's shape and route, the secondary
  Pi-hole on mochaPot, the `proxy` network, the stack groups.
- **Every app starts empty.** Nothing is restored from the old fleet. The
  owner has already backed up what is needed (not seen by Claude). So phase 0
  of the plan is done, phase 5 starts a new restic repository, and phase 6
  brings each app up empty. meowGram 2.0.0 needs no dump first on an empty install.
- **The LLM provider is still to be chosen.** Until then LiteLLM is set up for
  any OpenAI-compatible endpoint: `LLM_UPSTREAM_API_BASE` (new),
  `LLM_UPSTREAM_MODEL` (now the bare model id) and `LLM_UPSTREAM_API_KEY`, all
  asked for by `./setup-secrets.sh`. LiteLLM's `openai/` prefix is in the template.
- **Voice runs the engines (Whisper and Piper) on all three ThinkCentres**,
  percolator included.
- **The branch is approved.** Pushing is public, so it waits for the owner to
  say how: push the branch and open a PR, or merge to `main` and push.

**Pushed** as PR #92 (owner chose "push and open a PR").

**Images updated** (owner: "update the containers along the way"). Every app
starts empty, so no data has to survive these upgrades. Every pinned image is
on its newest release as of 2026-11-17, read from each registry's tag list,
with a few limits:

- **Databases stay on their major version** (Postgres 16 and 18, PostGIS on
  16, Mongo 7, pgvector on pg16): the apps that use them pin those majors.
- **Apps with a newer major were held to their current one** in this first
  pass: n8n on 2.x and OpenCloud on 7.x. Both were then moved on the owner's
  request; see the n8n and OpenCloud paragraph below.
- **Pairs moved together:** Immich server and ML to v3.4.1 (Immich's own
  compose keeps the same Postgres image); Komodo Core and Periphery to 2.3.4;
  the Scrutiny hub and collector to v0.10.0; both Pi-holes to 2026.11.0;
  Meilisearch to v1.55.0, the version Karakeep 0.35.0's compose pins (the
  Dependabot ignore rule moved with it).
- **Floating tags re-resolved to today's digest:** karakeep-chrome `release`,
  unbound `main`, samba `latest`.
- **The embedding worker's base** moved to `python:3.14.10-slim`, still 3.14,
  because torch's wheels decide when 3.15 is safe.

Digests come from `scripts/images.py`, one image at a time; each has a
linux/amd64 build. Release notes were not read for each image; nothing has
run on a node.

**n8n and OpenCloud, and the release notes** (owner, 2026-11-17 21:44:
"update opencloud and n8n as well … read the latest release notes … list any
new functional features"). The notes between each old and new pin were read
from GitHub releases and upstream upgrade docs. The results are in
`docs/image-updates-2026-11.md`. Three corrections and one change came out of it:

- **n8n is 2.48.4, not 2.49.0.** The first pass took the newest tag, and n8n's
  2.49.0 and all of 3.x are betas (pre-releases on GitHub). 2.48.4 is the
  newest stable release. 3.x waits for its stable release.
- **OpenCloud is 9.1.1, not 9.2.0.** 9.2.0 is the rolling channel, which
  upstream says is not for production. 9.1.x is the production line on the
  same image.
- **`THUMBNAILS_TRANSFER_TOKEN` removed** from OpenCloud's compose file and
  secrets: from 9.x OpenCloud ignores it.
- **Every other image was checked against its project's latest stable
  release:** all match. Radicale's image (3.9.1.1) trails upstream's 3.9.2,
  which isn't packaged yet. Meilisearch stays on v1.55.0 for Karakeep.

**Evidence.** In a cloud workspace with Python 3.13, restic, rclone and
sqlite3, on the commit with the image updates:

- `python3 -m unittest discover -s tests`, as a normal user: 90 run, OK, 3
  skipped (the root-only tests).
- The same as root: 90 run, OK, 8 skipped (the tests that refuse root). The
  three root-only backup tests passed: dump-and-files into a local repository,
  drive-sync refusing an empty or different repository, and glob dumps named
  by path. That is the first run of those three since the layout changed.
- `test_groom_record` loads and passes on 3.13.
- `shellcheck --severity=warning` is clean.

**How to undo.** Revert this entry's commits. The decisions themselves are the owner's.

**Next step.** The owner reviews and merges PR #92 once CI is green; then
phase 1: the machine checks, the router's facts, and W1, the bootstrap payload.

## 2026-11-16 — Rebuild after the move: stack layout, roastery out, cloud AI in (session handoff)

**What.** The owner asked for the repo to be analysed, then for an app-by-app
carry-over map, a hardware rearrangement, a complete migration plan, the old
files archived under `deprecated/` (the old runbook included) and a new runbook,
all on a new branch. Done on `claude/stack-rebuild` (branched from `main` at
`375c274`), in commits finished on 2026-11-17 IST. **Not pushed**: a push is
public and was not asked for.

**Decided by the owner (this session and before it)**

- D1. The fleet is rebuilt after the move, on the hardware at hand, organised
  by stack (network, identity, fleet management and so on) instead of by node.
- D2. roastery is out of commission until further notice: its 3080 died in the
  move. The local LLMs are down with it.
- D3. AI goes through a light web wrapper around a cloud model: a LiteLLM proxy
  and a small UI.
- D4. The network node is a ThinkCentre in the living room next to the router,
  not the laptop. A tablet or an ESP32 screen can be added there later.
- D5. Bootstrap comes from the separate purrbrews-bootstrap repository; this
  repo's `bootstrap/` is archived.
- D6. Reuse whatever can be reused (configs, container code); archive the rest.
- D7. Lay the hardware out from the old runbook and the hardware the owner
  listed. The file the owner pointed to, `infrastructure.md`, could not be
  found: not in this repo or its history, not in purrBrews-infra, not in the
  Project. The old runbook only cites it.
- D8. The LAN is `192.168.1.x` behind a Humax router (Tata Play Fiber) whose
  DHCP can be turned off.
- D9. Each of the three ThinkCentres sits in a different room with a USB
  speaker and a conference-room mic, and runs Whisper and Piper locally.

**Proposed by Claude, built into the branch, waiting for the owner's yes**

- P1. Machines: sieve, percolator and cellar stay the three ThinkCentres,
  mochaPot the x360 laptop, grinder the x360 board. Memory 8/16/16/8/16 GB
  (cellar gains a stick). Disks as in `docs/hardware.md`; the second 1 TB NVMe
  goes to cellar.
- P2. Node names, roles and last octets stay: `.10` to `.14`. Gateway assumed
  `192.168.1.1`.
- P3. The restic repository moves to cellar's NVMe, still over SFTP. Google
  Drive and the two old HDDs remain the second and offline copies.
- P4. Immich's machine learning runs on grinder's CPU.
- P5. LiteLLM runs on grinder with no master key and no database, reachable on
  grinder's own Docker network and, from elsewhere, through Traefik and
  Authelia with a service account (the pattern roastery's route used). Open
  WebUI stays as the "small UI". One model name, `default`.
- P6. The route is `llm.${DOMAIN}` and the LLDAP group `llm_api_group`
  (were `ollama.…` and `ollama_api_group`).
- P7. The secondary Pi-hole stays on mochaPot, for its battery.
- P8. Every node's Docker network is called `proxy` with a pinned
  `PROXY_SUBNET`, so an app can move nodes without an edit. This also answers
  the old Backlog's proposal about `fleet.py deploy` failing at the firewall
  on a node with no pinned subnet.
- P9. Stack groups: network, identity, mail, apps, home, automation, ai,
  monitoring, fleet-management, backup. Node definitions under `nodes/`.

**What changed, in short** (the full list is `docs/carry-over-map.md`)

- Every app has one home, `stacks/<group>/<app>`; a node is `nodes/<node>/`.
  Per-node copies of Traefik (three of them), Periphery, the Scrutiny
  collector and the restic settings became one folder each.
- `_lib` finds apps by name and refuses an app the node's `node.conf` doesn't list.
- New: `stacks/ai/litellm`. Rewritten: `stacks/ai/immich-ml` (CPU image).
  Repointed: Open WebUI, pourOver, Immich, Authelia, Gatus.
- Archived, unedited, at their old paths under `deprecated/`: the old runbook,
  README, project card and map; `bootstrap/`; `init/`; all of
  `stacks/roastery`; the superseded per-node copies; the PowerShell and init tests.
- New docs: `docs/carry-over-map.md`, `docs/hardware.md`,
  `docs/migration-plan.md`, `docs/MAP.md`, `README.md`, `PROJECT.md`, this file.
  `AGENTS.md`: pointers to the new layout only.

**Evidence**

- `python3 -m unittest discover -s tests`: 88 run, 87 pass, 3 skipped, 1 error.
  The skipped three are the root-only backup tests (edited for the layout, not
  run: they need root and restic). The error is `tests/test_groom_record.py`
  failing to import on Python 3.10 (`datetime.UTC` needs 3.11); it did the same
  on `main` on this machine.
- `shellcheck --severity=warning` over every `.sh` in `stacks`, `nodes`,
  `tailscale`: clean.
- `python3 scripts/fleet.py validate`: "Validated 5 nodes and 54 apps".
- Digests read from ghcr.io on 2026-11-16 with `scripts/images.py`:
  `berriai/litellm:v1.83.14-stable`, `immich-machine-learning:v3.3.3`.

**Not done, and not verified**

- Nothing ran on a node. No `docker compose config`, no render with real
  settings, no UFW. The merged Traefik on mochaPot (host-networked apps), the
  one-or-two-disk collector, LiteLLM and CPU Immich ML are untested.
- Backups do not work as they stand: `BACKUP_REPOSITORY` points at an account
  on cellar that does not exist, and the hub's scripts and README still
  describe waking roastery (W2).
- The payload that finishes a node after purrbrews-bootstrap is not written (W1).
- Voice is not designed (W4). The tailnet join step is archived with init (W5).
- Node READMEs are the old ones with a banner. Many app READMEs and comments
  still mention roastery (W6). `tailscale/policy.hujson` still grants Remote Desktop.
- The hardware table is from lists, not from the machines.

**How to undo.** The branch is the whole change: don't merge it, or
`git revert` its commits. `main` and tag `freeze-2026-10` are untouched.

**Next step.** The owner reads the proposals above and `docs/hardware.md`,
then phase 0 of the plan (save what exists) before anything is reinstalled.
