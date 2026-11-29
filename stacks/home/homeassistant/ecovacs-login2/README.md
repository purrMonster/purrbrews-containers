# Ecovacs login fix (temporary)

A stopgap until a Home Assistant release can log in to Ecovacs again. `ecovacs/`
is Home Assistant **2026.11.2**'s own Ecovacs integration, installed as a custom
integration so it takes the built-in one's place, with one change: it logs in
through the fix from DeebotUniverse/client.py PR
[#1920](https://github.com/DeebotUniverse/client.py/pull/1920) ("Use the app's
login2 flow to fix login error 1013"). **Remove it once a release has the fix**
(below).

## Why

Adding the DEEBOT N50 Pro Omni (class `a2ywac`) fails at the Ecovacs login, for
any account:

1. `user/login` answers `1013` "Please update to the latest version to continue"
   (deebot-client raises `DeviceVerificationRequiredError`)
2. the follow-up `user/sendEmailVerifyCode` (`verifyType=EMAIL_VERIFY_DEVICE`)
   answers `0003` "Parameter error. Please try again later."

Tracked in home-assistant/core#194725 (open, no fix linked as of 2026-11-29).
According to the PR, the current Ecovacs app uses neither request. It logs in with
`v2/.../user/login2` (account and password RSA-encrypted). When Ecovacs sees a
new device, the answer is `HIGH_RISK` with a risk ticket, the emailed code is
requested as `EMAIL_LOGIN_RISK_CHECK`, and the login finishes with
`v2/.../user/loginByRiskVerify`. PR #1920 does exactly that and reports the app
as 3.16.1 (3.14.0 before, hence "update to the latest version"). As of
2026-11-29 it is open and not merged.

## What's in `ecovacs/`

- HA 2026.11.2's `homeassistant/components/ecovacs/`, unchanged except:
  - `config_flow.py`, `controller.py`: import `Authenticator` and
    `create_rest_config` from `_deebot_auth` instead of
    `deebot_client.authentication`, and pass the plain password too
    (`password=`), which login2 needs. Self-hosted servers (bumper) get
    `password=None` and keep the old md5 login. Each change is marked
    `# purrbrews:`.
  - `manifest.json`: `deebot-client==18.8.0` (2026.11.2 pins 18.7.0) and a
    `version` (`18.8.0+pr1920.7b24e64`); HA won't load a custom integration
    without one. 18.8.0 is on PyPI with an Alpine (musllinux) wheel, and it's
    what Home Assistant's dev branch already pins.
  - `translations/en.json`: built from `strings.json` with the `[%key:…%]`
    references filled in from 2026.11.2 (core resolves those at build time).
- `_deebot_auth.py`: deebot-client 18.8.0's `authentication.py` with PR #1920
  (commit `7b24e64`) applied. The PR was written before 18.8.0's EC-key support,
  so `__encrypt` uses 18.8.0's generic `encrypt()`; imports are absolute; the
  logger also masks `ticket` (the PR's one-line `logging_filter.py` change).
  Nothing else differs from the PR. Vendoring this one module means no
  patched build of deebot-client: the rest of the library, including its
  compiled Rust part, is the published 18.8.0.

## Checking it

Checked 2026-11-29, in Claude's sandbox, not on a node and not against the real
Ecovacs servers (that needs the account; see "Is it working?"):

- **The vendored module = the PR.** deebot-client's own `tests/test_authentication.py`
  from the PR (47 tests, a fake Ecovacs API) with `deebot_client.authentication`
  swapped for `_deebot_auth.py` and the library at 18.8.0: 47 passed. The same
  tests against plain 18.8.0: 9 fail, as they should.
- **Home Assistant's Ecovacs tests**, at tag 2026.11.2 with deebot-client 18.8.0:
  114 passed with this `ecovacs/` in place. 2 fail, the same 2 as with the stock
  integration: `test_buttons[9eamof]` and `test_sensors[9eamof]`, snapshots of a
  T80 Omni that has two more lifespans in 18.8.0. Not this robot.
- **End to end:** [`tests/test_login2_flow.py`](tests/test_login2_flow.py) runs
  the real config flow and the real vendored login against a faked Ecovacs for
  country IN: login2 → `HIGH_RISK` → code emailed as `EMAIL_LOGIN_RISK_CHECK` →
  `loginByRiskVerify` → entry created. It also checks that no plain `user/login`
  or `verifyDevice` request is made and that neither the password nor the ticket
  is logged. Passes with this `ecovacs/`; fails with the stock 2026.11.2 one (no
  verification step).

To run those again: a Python 3.14 venv with `homeassistant==2026.11.2`,
`deebot-client==18.8.0`, `py-sucks==0.9.11` and HA's test requirements; a
sparse checkout of home-assistant/core at `2026.11.2` (`tests/`,
`packages/pytest-homeassistant/`, installed with `pip install -e`); copy
`ecovacs/` over `homeassistant/components/ecovacs` in the venv and
`tests/test_login2_flow.py` into `tests/components/ecovacs/`; then
`pytest tests/components/ecovacs -n0`.

## Install

On the node that runs `homeassistant` (cellar), as barista, from the deployed
checkout:

```sh
bash stacks/home/homeassistant/ecovacs-login2/install.sh
```

It copies `ecovacs/` to `$DATA_DIR/homeassistant/custom_components/ecovacs`,
restarts Home Assistant, waits for it to be healthy, and prints the Ecovacs log
lines and the deebot-client version in the container (18.8.0 expected: Home
Assistant installs it on start because the custom manifest asks for it). It
refuses when the running release isn't 2026.11.2, or when its deebot-client
already logs in with login2 (`--force` overrides either). `--no-restart` skips
the restart.

Then in Home Assistant: **Settings → Devices & services → Add integration →
Ecovacs**, Cloud, the Ecovacs email and password, country **India**. It will ask
for a verification code: Ecovacs emails one; enter it within a few minutes.

Expected in the log after the restart: a warning that the custom integration
`ecovacs` hasn't been tested by Home Assistant. That's this.

## Is it working?

- the config flow reaches the verification-code step instead of failing with
  "cannot connect" or "unknown", and finishes after the code
- the N50 Pro Omni (`a2ywac`) appears under the Ecovacs entry and reports its
  state; Settings → System → Logs has no `0003` or `1013`

If it still fails: enable debug logging for `deebot_client` (the integration's
⋮ → Enable debug logging), try again, and keep the log. Tokens, emails and the
risk ticket are masked in it. That log is what PR #1920 or core#194725 needs.

## Remove it (when the fix ships, or if this misbehaves)

```sh
bash stacks/home/homeassistant/ecovacs-login2/install.sh --remove
```

Deletes the custom `ecovacs` and **recreates** the container, so the image's
own deebot-client comes back along with the built-in integration. The Ecovacs
entry stays: the built-in integration reads the same data and logs in with the
account credentials stored in it, for as long as Ecovacs accepts them. Once it
falls back to a password login it hits the old, broken one: if it asks to
re-authenticate on a release without the fix, put this back.

Do this **before or with** the upgrade to the release that fixes core#194725:
a custom integration wins over the built-in one regardless of version, so
leaving it would pin Ecovacs at 2026.11.2's code. `install.sh` refuses to
install on any other release for the same reason. Before removing, check that
the release really has the fix: its deebot-client contains `user/login2` (or
the release notes say core#194725 is fixed).

## Updating it from the PR

If PR #1920 changes before it merges and the change matters:

```sh
git clone https://github.com/DeebotUniverse/client.py /tmp/deebot && cd /tmp/deebot
git fetch origin pull/1920/head:pr && git checkout 18.8.0 && git cherry-pick pr
```

Then rebuild `_deebot_auth.py` from `deebot_client/authentication.py` the same
way (absolute imports, the header, the logger with `ticket`), bump the commit in
`manifest.json`'s `version`, rerun the checks above, and install again. If a
release of deebot-client includes the PR before Home Assistant does, drop
`_deebot_auth.py`, import from `deebot_client.authentication` again and pin that
release instead.
