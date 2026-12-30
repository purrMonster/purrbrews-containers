---
project: purrbrews-containers
status: active
status_reason: Rebuilt fleet in use on sieve, percolator, cellar and grinder; main pins the 24 and 25 December app releases, none confirmed running yet
resume_trigger: n/a
last_activity: 2026-12-25
last_reviewed: 2026-12-25
repo: https://github.com/purrMonster/purrbrews-containers
related: ["[[purrbrews-bootstrap]]", "[[persianPerch]]", "[[meowGram]]", "[[purrCafe]]", "[[pourOver]]", "[[luwak]]", "[[tabbyTally]]", "[[meowmery]]"]
tags: [project]
---

# purrBrews fleet (purrbrews-containers)

## What it is
Infrastructure as code for the purrBrews home lab: the Docker Compose stacks, grouped by
what they do, the scripts every node shares, and one small folder per machine saying which
apps it runs. Five Debian nodes. Stack: Debian 13, Docker Compose, Traefik, Authelia +
LLDAP, restic, Bash and Python tooling, tests in GitHub Actions. Index: [docs/MAP.md](docs/MAP.md).

## Current state
| Area | State | Evidence |
|---|---|---|
| Code | Rebuilt layout on `main`; stacks for Forgejo, meowmery, luwak, tabbyTally, voice, purrCafe 0.1.2 (then 1.2.0), pourOver and persianPerch merged 23 to 25 December | [runbook](runbook.md), PRs #127 to #147 |
| Release | No release tag (the only tag is `freeze-2026-10`). Nodes deploy by full commit ID. `main` pins luwak 0.3.1, tabbyTally 0.10.1, meowmery 0.2.0, purrCafe 0.1.3, pourOver 0.1.3, persianPerch 0.2.0 and meowGram 0.3.3 | [#147](https://github.com/purrMonster/purrbrews-containers/pull/147) |
| Code | Rebuilt layout on `main`; stacks for Forgejo, meowmery, luwak, tabbyTally, voice, purrCafe 1.2.0, pourOver and persianPerch merged 23 to 25 December | [runbook](runbook.md), PRs #127 to #147 |
| Release | No release tag (the only tag is `freeze-2026-10`). Nodes deploy by full commit ID. `main` pins luwak 0.3.1, tabbyTally 0.10.1, meowmery 0.2.0, purrCafe 1.2.0, pourOver 0.1.4, persianPerch 0.2.0 and meowGram 0.3.3 | [#147](https://github.com/purrMonster/purrbrews-containers/pull/147) |
| Deployment | sieve, percolator, cellar and grinder in use; mochaPot off the network for now. Last known running (24 Dec): luwak 0.2.2, tabbyTally 0.1.0, meowmery 0.1.0, purrCafe 1.1.0, meowGram 2.0.0. pourOver and persianPerch never started | [runbook](runbook.md), owner's output |
| Tests / CI | `pytest` and CodeQL green on `main` after #147 (117 passed, 13 skipped in a sandbox run the same day) | [Actions](https://github.com/purrMonster/purrbrews-containers/actions) |

## Open points
1. percolator's nightly backup and cellar's morning check failed on 23 and 24 December, cause unknown. Find it before any upgrade that changes a database.
2. No restore test yet of grinder's Forgejo, meowmery and tabbyTally data.
3. Roll out `main` with `scripts/rollout-2026-12-25.sh` on sieve, cellar, grinder, then percolator. tabbyTally 0.6.0 changes its database for good; the script copies it first.
4. meowGram 3.0.0 waits in #146: take and restore-test its dump first. The first group message ends the easy way back.
5. sieve's 8 unclean restarts (12 to 19 December) are unexplained; it is the only DNS while mochaPot is off.
6. persianPerch: cellar's `komodo` route must ask for the Authelia login before perch starts.
7. Gatus isn't watching percolator, cellar, grinder or the tunnel yet.
8. Runbook entries: the owner asked on 24 December to keep them local for now; `AGENTS.md` still asks for one after every session. Owner to settle.
9. Triage the Dependabot PRs; most target the pre-rebuild paths.

## Key decisions
- 2026-11-16 · Rebuild organised by stack, one home per app · [runbook](runbook.md)
- 2026-11-16 · roastery out; a cloud model through LiteLLM replaces the local LLMs · [runbook](runbook.md)
- 2026-11-17 · Proposals P1 to P9 confirmed; every app starts empty · [runbook](runbook.md)
- 2026-12-24 · Runbook updates stay local for now (owner)
- 2026-12-25 · One combined release PR for the 25 December releases; meowGram 3.0.0 kept apart (owner, #147)
- Earlier decisions (public repo, secrets born on the node, a Traefik per node, restic design, image pins, reviewed deploys) still hold: [deprecated/runbook.md](deprecated/runbook.md)

## How to resume
1. Read [AGENTS.md](AGENTS.md), the runbook's Backlog and newest entry, [docs/MAP.md](docs/MAP.md); `git status`, `git log -20`.
2. Take the first open point above.

## Card history
- 2026-11-16 · rewritten by Claude (Fable 5.2) for the rebuild; the earlier card is in `deprecated/PROJECT.md`
- 2026-12-25 · brought up to date by Claude after #147, once the app cards were updated
