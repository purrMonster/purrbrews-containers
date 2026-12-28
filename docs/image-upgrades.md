# Image upgrades

Every registry image in this repo (Compose files, Dockerfile bases, the
restore test's Postgres client) is pinned by tag and digest:
`image: name:tag@sha256:…`. The tag says what it is; the digest means a pull can
never change what runs, even for upstream channels that only publish `main` or
`latest` (Unbound, Samba, Karakeep's browser). Images built here (`:local`) are
the only exception. `tests/` enforces this, and that one tag has one digest
everywhere, and that paired images share a version.

Dependabot proposes new versions as PRs and moves the tag and digest together.
To pin something by hand, `python3 scripts/images.py <image:tag> …` asks the
public registry for the digest without credentials, pulls or containers. A
resolvable digest proves the image exists, not that it works with our data.

Merging a PR changes nothing on a node: nodes only fetch `main` daily, and a
node moves when a reviewed commit is checked out and deployed there
([operations](operations.md)).

## Images that move together

- Immich server (`stacks/apps/immich`) and machine learning (`stacks/ai/immich-ml`): same version.
- Komodo Core (cellar) and every Periphery: same version.
- The Scrutiny hub (cellar) and its collectors: same version.
- Pi-hole on sieve and mochaPot: same version, but deploy the secondary
  (mochaPot) first, check resolution, then sieve in a separate window.

## Database majors stay put

Postgres stays at the major each volume was created with (14 for Immich's own
image, 16, 17, 18), Mongo at 7.0, Valkey at 9, Redis at 8. A major change against an
existing volume is a dump and restore, done by hand; Dependabot ignores those
(see `.github/dependabot.yml`).

## Upgrades that change data one way

Four apps migrate their data on start, and the old version can't read it
afterwards. For these, each app's `prepare.sh` (run by `compose.sh` before
`up`) calls `stacks/_lib/upgrade-gate.sh`: with existing data, it refuses to
start a version that hasn't been acknowledged in the node's `.env.local`.

| App (node) | Key in `.env.local` | Acknowledge |
|---|---|---|
| OpenCloud (grinder) | `OPENCLOUD_UPGRADE_READY` | the pinned major, e.g. `9` |
| Meilisearch for Karakeep (mochaPot) | `KARAKEEP_SEARCH_UPGRADE_READY` | the version, e.g. `1.55.0` |
| Traccar (mochaPot) | `TRACCAR_UPGRADE_READY` | the version, e.g. `6.16` |
| Open WebUI (grinder) | `OPENWEBUI_UPGRADE_READY` | the version, e.g. `0.14.3` |

The gate records the version the data is on in `.upgrade-gate-<KEY>`, beside
the data (so it's backed up and restored with it): on a fresh install, and
after an acknowledged upgrade. Redeploying that same version, a fresh node's
second deploy included, needs no key. Data without a record (from before
2026-10-13) needs the key once, then it's recorded.

The refusal names the exact value. Every later bump (major for OpenCloud) changes the acknowledged version,
so the gate closes again by itself. It is a reminder, not a backup: set the key
only after the steps below. Plain `docker compose` bypasses it.

Each one, in general: read the release notes from the running version up;
take a backup you've checked (last night's snapshot, or a copy of the data
directory with the app stopped); set the key; `./compose.sh <app> up -d`;
check the app, not just that the container is healthy. To go back: stop the
app, restore the data directory, set the image back in Git. Reverting the image
alone doesn't work once the data has been migrated.

### OpenCloud majors

> **2026-11-17:** the rebuild moved OpenCloud from 7.2 to 9.1 on an empty
> install, so none of the steps below were needed. Pin the **production**
> line (`opencloudeu/opencloud`), never `opencloudeu/opencloud-rolling`: upstream
> says rolling releases are not for production. From 9.x, thumbnail settings
> live under `webdav: thumbnails:` and use `WEBDAV_THUMBNAILS_*` names, and the
> `THUMBNAILS_TRANSFER_TOKEN` variable is gone (it was removed from the compose
> file). Guest links need `OC_ENABLE_GUEST_LINKS` and the
> `auth_guest.service_account` settings that `opencloud init` writes on a fresh
> 9.x install.

Read the [upstream upgrade guide](https://docs.opencloud.eu/docs/admin/maintenance/upgrade/upgrade-guide/)
and the migration notes for each intervening major, including the
[7.x configuration migration](https://docs.opencloud.eu/docs/admin/maintenance/upgrade/upgrade-7.x.x/)
when crossing that boundary. Follow the supported sequence; do not assume a
major can be skipped or that replacing the image performs every migration.

1. Stop client writes and stop OpenCloud for a consistent backup of its entire
   config and data directories plus matching secrets. Rehearse the upgrade on
   an isolated restore before changing the live copy.
2. Pin the target tag and digest with `scripts/images.py`. Compare the generated
   config with the target's defaults and apply the version-specific migration
   instructions; never run forced initialization over existing identity state.
3. Set `OPENCLOUD_UPGRADE_READY` in grinder's `.env.local` to the pinned major
   printed by the gate, then `./compose.sh opencloud up -d`.
4. Verify admin/household OIDC, bot app-token DAV, file checksums, shares, iOS
   Files integration and desktop sync, then repeat the restore check.

Rollback requires stopping the new service and restoring its matching old
config, data, secrets and image digest. An image-only downgrade is not a rollback.
The major gate is a reminder; patch/minor releases still need release-note review.
Radicale has no gate: no mandatory collection-format migration was found for
our standalone 3.8.3 storage configuration in the
[tagged changelog](https://github.com/Kozea/Radicale/blob/v3.8.3/CHANGELOG.md)
and [v3 documentation](https://radicale.org/v3.html). Review future release
notes; optional sharing formats are not enabled here.

### Meilisearch for Karakeep

> **2026-11-17:** every app starts empty in the rebuild, so this move needs no
> steps now: Karakeep 0.35.0 and Meilisearch v1.55.0 start fresh and record
> their version themselves. The steps below are for the next bump, on a running
> install; they were written for 1.10 → 1.41.0 and still apply.

The pin is the version Karakeep's own compose pins for the release we run
(v1.55.0 for Karakeep 0.35.0), not the newest Meilisearch: Karakeep is only tested against that one.
Move it when Karakeep's compose moves, and raise the `getmeili/meilisearch`
ignore rule in `.github/dependabot.yml` with it.

A newer Meilisearch won't open an older index. The index holds nothing of its
own (bookmarks are in Karakeep's SQLite), so the simple way is to rebuild it:

1. `./compose.sh karakeep down`
2. Move `${DATA_DIR}/karakeep-meilisearch` aside (keep it for going back).
3. Set `KARAKEEP_SEARCH_UPGRADE_READY=<the new version>`, then `./compose.sh karakeep up -d`.
4. In Karakeep's admin settings, reindex all bookmarks; check a search.

The alternative, keeping the index, is a dump from the old version and an
import into the new one ([Meilisearch's guide](https://www.meilisearch.com/docs/resources/migration/updating)).
Going back: restore the moved directory and the old image.

Karakeep's browser moved to upstream's own `karakeep-chrome` image, configured
as in [Karakeep's compose](https://github.com/karakeep-app/karakeep/blob/v0.35.0/docker/docker-compose.yml).
Check a new bookmark gets its screenshot.

### Traccar 6.2 → 6.16

Traccar migrates its H2 database on start. With Traccar stopped, copy
`${DATA_DIR}/traccar/data`, set `TRACCAR_UPGRADE_READY=6.16`, start it, and
check the bike's latest position arrives and Home Assistant still sees it.

### Open WebUI `main` build → a release

The running build came from `main` (reported 0.11.3, wasn't that release); the
repo now pins a release (0.12.0 since 2026-10-13). Read the release notes from
0.11.3 up, back up `openwebui/webui.db` (grinder's `sqlite` backup line does this
nightly), set `OPENWEBUI_UPGRADE_READY` to the version `compose.sh` names, start
it, check a login and a chat.

0.14 changes the database on its first start, and 0.13 can't use it afterwards:
copy `openwebui/webui.db` with the app stopped, then set
`OPENWEBUI_UPGRADE_READY=0.14.3`. Python tools and functions must be `async`
from 0.14 on; it converts simple ones and names any it can't.

## Others worth a look before deploying

- Immich 3 → 4 (4.0.1, 2026-12): server and ML together, both on grinder.
  [Upstream's notes](https://immich.app/blog/v4-migration). Checked against
  this stack on 2026-12-28:
  - The database changes on the first start, one way. `update-node.sh` dumps
    it first and keeps a copy under `/root/purrbrews-update/<time>/immich/`.
  - Postgres stays as it is: 4.x needs VectorChord 0.4 or newer, and the pinned
    `14-vectorchord0.4.3` image has it. Postgres 18 or 19 is optional until
    Immich 5, so that move is a separate change.
  - New `/cache` mount (in this compose file, data dir `immich/cache`).
  - ML switches to its `v2` models and downloads them, so the first search and
    faces are slow; a re-run of the Smart Search and Face Detection jobs makes
    the library match.
  - Immich now sends its own security headers (CSP, HSTS) and refuses being
    framed by another site; nothing here frames it.
  - Phone apps must be v3 or v4; upstream no longer supports v2 apps.
  - OIDC settings are untouched; they stay in Immich's database.
  - Check: sign in, an upload gets its thumbnail and faces, a search returns
    results, and `docker logs immich-server` shows no migration error.
  - Way back (the old image can't read the migrated database):
    `./update-fleet.sh --back --node grinder` from the Mac puts the files back
    and leaves Immich on the new image. Then on grinder, as barista:
    `./compose.sh immich stop immich-server`, drop and recreate the database
    (`docker exec immich-postgres psql -U immich -d postgres -c 'DROP DATABASE immich' -c 'CREATE DATABASE immich'`),
    restore the kept copy
    (`sudo cat /root/purrbrews-update/<time>/immich/immich.pgdump | docker exec -i immich-postgres pg_restore -U immich -d immich`),
    then `./compose.sh immich up -d` and `./compose.sh immich-ml up -d`, which
    start 3.4.1 again.
- Traefik 3.7 → 3.8: [its migration notes](https://doc.traefik.io/traefik/v3.8/migrate/v3/).
  On percolator every route passes the CrowdSec plugin, so check one app right after.
- After any change to sieve (Pi-hole, Unbound, Gatus, ntfy, cloudflared): check
  resolution, DHCP, and both alert paths.
