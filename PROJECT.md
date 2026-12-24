---
project: purrbrews-containers
status: active
status_reason: Rebuilt after the house move and running on four of five nodes; mochaPot out of the network for now
resume_trigger: n/a
last_activity: 2026-12-24
last_reviewed: 2026-12-24
repo: https://github.com/purrMonster/purrbrews-containers
related: ["[[purrbrews-bootstrap]]", "[[persianPerch]]", "[[meowGram]]", "[[purrCafe]]", "[[pourOver]]", "[[luwak]]", "[[meowmery]]", "[[tabbyTally]]"]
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
| Code | One home per app under `stacks/`; backups, node setup and voice written | [docs/MAP.md](docs/MAP.md) |
| Release | None: nodes run a reviewed commit of `main` | [docs/operations.md](docs/operations.md) |
| Deployment | sieve, cellar, percolator and grinder run; mochaPot out of the network for now. luwak, meowmery, Forgejo and tabbyTally on grinder, voice in the PC Room | runbook, 2026-12-24 |
| Tests / CI | Offline tests run on every pull request | `.github/workflows` |

## Open points
The [runbook](runbook.md)'s Backlog has them all. First:
1. Why percolator's backup and cellar's check failed on 2026-12-23.
2. The 08:00 briefing on the phone.
3. sieve's restarts, and a second resolver while mochaPot is away.
4. The provider and model for LiteLLM.

## Key decisions
- 2026-11-16 · Rebuild organised by stack, one home per app · [runbook](runbook.md)
- 2026-11-16 · roastery out; a cloud model through LiteLLM replaces the local LLMs · [runbook](runbook.md)
- 2026-11-16 · The network node is a ThinkCentre by the router · [runbook](runbook.md)
- 2026-11-16 · Bootstrap from the purrbrews-bootstrap repository · [runbook](runbook.md)
- 2026-11-17 · Proposals P1 to P9 confirmed; every app starts empty; voice engines on all three ThinkCentres · [runbook](runbook.md)
- 2026-12-23 · luwak and meowmery on grinder, the vault in Forgejo beside them · [runbook](runbook.md)
- 2026-12-24 · The PC Room is the first voice room, on cellar · [docs/voice.md](docs/voice.md)
- Earlier decisions (public repo, secrets born on the node, a Traefik per node, restic design, image pins, reviewed deploys) still hold: [deprecated/runbook.md](deprecated/runbook.md)

## How to resume
1. Read [AGENTS.md](AGENTS.md), the runbook's Backlog and newest entry, [docs/MAP.md](docs/MAP.md); `git status`, `git log -20`.
2. Take the first open Backlog item; [docs/migration-plan.md](docs/migration-plan.md) has the phases behind them.

## Card history
- 2026-11-16 · rewritten by Claude (Fable 5.2) for the rebuild; the earlier card is in `deprecated/PROJECT.md`
- 2026-12-24 · state, open points and decisions brought up to date by Claude (Opus 5.6)
