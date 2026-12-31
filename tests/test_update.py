"""Offline checks for scripts/update-node.sh (on a node) and scripts/update-fleet.sh (on the Mac).

A throwaway git repo stands in for /opt/purrbrews, and stubs stand in for docker, sudo, ufw and the
node's wrappers, so what the scripts decide (which apps, in which order, recreated or not, held,
dumped first) can be checked without a node."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[1]
NODE_SCRIPT = ROOT / 'scripts/update-node.sh'
FLEET_SCRIPT = ROOT / 'scripts/update-fleet.sh'
BASH = shutil.which('bash')
GIT = shutil.which('git')

HARNESS = r'''
source <(sed '$d' "$SCRIPT")
ROOT="$WORK/root"; STATE_HOME="$WORK/state"; COPIES="$WORK/copies"
main "$@"
'''


def stub(path, body):
    path.write_text('#!/bin/sh\n' + textwrap.dedent(body))
    path.chmod(0o755)


@unittest.skipUnless(os.name == 'posix' and BASH and GIT, 'needs POSIX Bash and git')
@unittest.skipIf(os.name == 'posix' and os.geteuid() == 0, 'update-node.sh refuses root; the normal-user run covers it')
class NodeUpdate(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)
        self.root = self.work / 'root'
        self.bin = self.work / 'bin'
        self.bin.mkdir()
        self.calls = self.work / 'calls'
        self.calls.write_text('')
        (self.work / 'running').mkdir()   # running/<app>: the images its containers run
        stub(self.bin / 'sudo', 'exec "$@"\n')
        stub(self.bin / 'docker', '''
            if [ "$1" = pull ]; then
              if [ "$2" = -q ]; then img="$3"; echo "docker pull $3" >> "$WORK/calls"
                [ -f "$WORK/quiet-pull-fails" ] && { echo "InvalidArgument: target.MediaType must be set" >&2; exit 1; }
              else img="$2"; echo "docker pull (plain) $2" >> "$WORK/calls"; fi
              [ -f "$WORK/pull-fails" ] && exit 1
              exit 0
            fi
            if [ "$1" = image ] && [ "$2" = inspect ]; then
              echo "docker image inspect $3" >> "$WORK/calls"
              [ -f "$WORK/present" ] && grep -qxF "$3" "$WORK/present" && exit 0
              [ -f "$WORK/pull-fails" ] && exit 1
              exit 0
            fi
            if [ "$1" = ps ]; then
              app="$(printf '%s' "$3" | sed 's#.*/##')"
              cat "$WORK/running/$app" 2>/dev/null
            fi
            ''')
        stub(self.bin / 'date', '''
            case "$*" in *%-H*) echo "${FAKE_HOUR:-12}" ;; *) /bin/date "$@" ;; esac
            ''')
        stub(self.bin / 'systemctl', '''
            case "$*" in
              *list-units*service*) [ -f "$WORK/backup-running" ] && echo "purrbrews-backup@nightly.service loaded active running" ;;
              *list-units*timer*) echo "purrbrews-backup@nightly.timer loaded active waiting" ;;
              *) echo "systemctl $*" >> "$WORK/calls" ;;
            esac
            exit 0
            ''')
        stub(self.bin / 'ufw', 'cat "$WORK/ufw-status" 2>/dev/null; [ "$1" = --force ] && echo "ufw $*" >> "$WORK/calls"; exit 0\n')
        self.env = dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}', SCRIPT=str(NODE_SCRIPT),
                        WORK=str(self.work), HOME=str(self.work), GIT_AUTHOR_NAME='t', GIT_AUTHOR_EMAIL='t@t',
                        GIT_COMMITTER_NAME='t', GIT_COMMITTER_EMAIL='t@t')
        self.make_repo()

    # ── the stand-in checkout ───────────────────────────────────────────────
    def write(self, rel, text, mode=0o644):
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(textwrap.dedent(text))
        path.chmod(mode)

    def git(self, *args):
        return subprocess.run([GIT, '-C', str(self.root), *args], env=self.env, check=True,
                              capture_output=True, text=True).stdout.strip()

    def commit(self, message):
        self.git('add', '-A')
        self.git('commit', '-qm', message)
        sha = self.git('rev-parse', 'HEAD')
        self.git('update-ref', 'refs/remotes/origin/main', sha)
        return sha

    def make_repo(self):
        self.root.mkdir()
        self.git('init', '-q')
        self.write('.gitignore', '.env\n*.env.local\n*.yml.rendered\ncalls\nconfig.yml\n')
        self.write('.env', 'NODE=cellar\n')
        self.write('nodes/cellar/node.conf', 'APPS=(traefik komodo homeassistant idle)\n')
        self.write('nodes/cellar/local.env.example', 'DOMAIN=REPLACE_ME\n')
        self.write('nodes/cellar/.env.local', 'DOMAIN=example.test\n')
        log = 'echo "$(basename "$0") $*" >> "$WORK/calls"\n'
        for name in ['compose.sh', 'render-configs.sh', 'firewall.sh', 'backup.sh']:
            self.write(f'nodes/cellar/{name}', '#!/bin/sh\n' + log, 0o755)
        self.write('nodes/cellar/setup-secrets.sh', '#!/bin/sh\n' + log + '[ -t 0 ] && echo TTY >> "$WORK/calls"\n', 0o755)
        self.write('stacks/_lib/common.sh', (ROOT / 'stacks/_lib/common.sh').read_text()
                   + '\nload_node() { :; }\nenv_value() { printf %s "$WORK/dumps"; }\n')
        for app, image in [('traefik', 'traefik:v3.7.22'), ('komodo', 'komodo:1'), ('homeassistant', 'ha:2026.12.2'),
                           ('idle', 'idle:1')]:
            self.write(f'stacks/g/{app}/docker-compose.yml', f'services:\n  x:\n    image: {image}\n')
            (self.work / 'running' / app).write_text(image + '\n')
        (self.work / 'running' / 'idle').unlink()
        self.write('stacks/g/komodo/firewall', 'route tcp 9120 LAN  # komodo core from LAN\n')
        self.write('stacks/g/homeassistant/backup', 'sqlite ha homeassistant/db.sqlite3\n')
        self.write('stacks/g/traefik/config.yml.template', 'a: 1\n')
        self.write('stacks/g/traefik/config.yml', 'a: 1\n')
        self.write('stacks/g/komodo/secrets.conf', 'KOMODO_JWT  hex 64\n')
        self.write('stacks/g/komodo/secrets.env.local', 'KOMODO_JWT=abc\n')
        self.base = self.commit('base')

    def node(self, *args, check=None):
        done = subprocess.run([BASH, '-c', HARNESS, 'harness', *args], env=self.env, capture_output=True, text=True)
        if check is not None:
            self.assertEqual(done.returncode, check, done.stdout + done.stderr)
        return done

    def calls_list(self):
        return [line.strip() for line in self.calls.read_text().splitlines() if line.strip()]

    # ── plan ────────────────────────────────────────────────────────────────
    def test_plan_lists_running_apps_the_commit_changes_and_changes_nothing(self):
        self.write('stacks/g/homeassistant/docker-compose.yml', 'services:\n  x:\n    image: ha:2026.12.3\n')
        self.write('stacks/g/idle/docker-compose.yml', 'services:\n  x:\n    image: idle:2\n')
        self.write('stacks/g/traefik/README.md', 'docs only\n')
        to = self.commit('ha')
        self.git('checkout', '-q', '--detach', self.base)
        out = self.node('plan', to, check=0).stdout
        self.assertIn('@@change homeassistant', out)
        self.assertNotIn('@@change traefik', out, 'a docs-only change restarts nothing')
        self.assertNotIn('@@change idle', out)
        self.assertIn('left alone, not running here: idle', out)
        self.assertIn('database dumped first', out)
        self.assertEqual(self.git('rev-parse', 'HEAD'), self.base, 'plan leaves the checkout where it was')
        self.assertEqual(self.calls_list(), [])

    def test_refuses_a_commit_that_is_not_on_main(self):
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        self.git('add', '-A')
        self.git('commit', '-qm', 'unmerged')
        unmerged = self.git('rev-parse', 'HEAD')
        self.git('checkout', '-q', '--detach', self.base)
        self.assertIn('@@result refused', self.node('apply', unmerged, check=3).stdout)
        self.assertEqual(self.calls_list(), [])

    def test_a_stray_folder_is_named_and_left_and_the_update_goes_on(self):
        self.write('stacks/g/homeassistant/docker-compose.yml', 'services:\n  x:\n    image: ha:2026.12.3\n')
        to = self.commit('ha')
        self.git('checkout', '-q', '--detach', self.base)
        self.write('nodes/cellar/komodo-periphery/keys/core.pub', 'public key\n')   # copied to the wrong folder
        plan = self.node('plan', to, check=0).stdout
        self.assertIn('left where they are: nodes/cellar/komodo-periphery/', plan)
        self.assertNotIn('--apply will stop', plan)
        stub(self.root / 'nodes/cellar/backup.sh',
             'echo "backup.sh $*" >> "$WORK/calls"; mkdir -p "$WORK/dumps/cellar/homeassistant"; echo x > "$WORK/dumps/cellar/homeassistant/ha.gz"\n')
        self.git('update-index', '--assume-unchanged', 'nodes/cellar/backup.sh')
        self.assertIn('@@result done', self.node('apply', to, check=0).stdout)
        self.assertTrue((self.root / 'nodes/cellar/komodo-periphery/keys/core.pub').exists(), 'the stray file is kept')

    def test_an_edited_tracked_file_or_a_stray_file_in_the_way_stops_it(self):
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('komodo')
        self.git('checkout', '-q', '--detach', self.base)
        self.write('stacks/g/komodo/docker-compose.yml', 'services: {}\n')   # in the way of the checkout
        plan = self.node('plan', to, check=0).stdout
        self.assertIn('--apply will stop here', plan)
        self.assertIn('@@result refused', self.node('apply', to, check=3).stdout)
        (self.root / 'stacks/g/komodo/docker-compose.yml').unlink()
        self.write('nodes/cellar/node.conf', 'APPS=(traefik)\n')            # an edit to a file in git
        done = self.node('apply', to, check=3)
        self.assertIn('local changes to files in git', done.stdout + done.stderr)
        self.assertEqual(self.calls_list(), [])

    # ── apply ───────────────────────────────────────────────────────────────
    def test_apply_goes_in_node_order_and_recreates_only_when_files_changed(self):
        self.write('stacks/g/homeassistant/docker-compose.yml', 'services:\n  x:\n    image: ha:2026.12.3\n')
        self.write('stacks/g/traefik/config.yml.template', 'a: 2\n')
        to = self.commit('two apps')
        self.git('checkout', '-q', '--detach', self.base)
        stub(self.root / 'nodes/cellar/render-configs.sh', 'echo "render-configs.sh" >> "$WORK/calls"\n')
        # backup.sh dump makes a fresh dump of homeassistant
        stub(self.root / 'nodes/cellar/backup.sh',
             'echo "backup.sh $*" >> "$WORK/calls"; mkdir -p "$WORK/dumps/cellar/homeassistant"; echo x > "$WORK/dumps/cellar/homeassistant/ha.gz"\n')
        self.git('update-index', '--assume-unchanged', 'nodes/cellar/render-configs.sh', 'nodes/cellar/backup.sh')
        out = self.node('apply', to, check=0).stdout
        calls = self.calls_list()
        ups = [c for c in calls if ' up ' in c]
        self.assertEqual([c.split()[1] for c in ups], ['traefik', 'homeassistant'])
        self.assertIn('--force-recreate', ups[0], 'a changed template means a recreate')
        self.assertIn('--wait', ups[1])
        self.assertLess(calls.index('backup.sh dump'), calls.index(ups[1]), 'the dump comes before the update')
        self.assertLess(max(i for i, c in enumerate(calls) if ' pull ' in c), calls.index('backup.sh dump'),
                        'every image is pulled before anything stops')
        self.assertIn('setup-secrets.sh', calls)
        self.assertNotIn('TTY', calls)
        self.assertTrue((self.work / 'copies').exists())
        self.assertEqual(self.git('rev-parse', 'HEAD'), to)
        self.assertIn('@@result done', out)
        self.assertTrue((self.work / 'state/last/from').exists(), 'a finished update is kept for back')

    def test_images_are_pulled_by_their_pin_before_a_value_the_node_makes_exists(self):
        # sieve's Gatus token: compose can't read the file until setup makes the value, which comes later
        self.write('stacks/g/komodo/docker-compose.yml',
                   'services:\n  x:\n    image: komodo:2\n    environment:\n      T: ${GATUS_TOKEN:?run ./setup-secrets.sh}\n')
        self.write('stacks/g/komodo/secrets.conf', 'KOMODO_JWT  hex 64\nGATUS_TOKEN  hex 64\n')
        to = self.commit('komodo makes a token')
        self.git('checkout', '-q', '--detach', self.base)
        out = self.node('apply', to, check=0).stdout
        calls = self.calls_list()
        self.assertIn('docker pull komodo:2', calls)
        self.assertFalse([c for c in calls if c.startswith('compose.sh') and ' pull' in c], 'compose is not asked to pull')
        self.assertLess(calls.index('docker pull komodo:2'), calls.index('setup-secrets.sh'))
        self.assertIn('@@result done', out)

    def test_a_quiet_pull_that_fails_is_tried_plainly_and_the_image_must_then_be_here(self):
        self.write('stacks/g/komodo/docker-compose.yml',
                   'services:\n  x:\n    image: codeberg.org/f/forgejo:16.0.6@sha256:' + 'e' * 64 + '\n')
        to = self.commit('forgejo-like pin')
        self.git('checkout', '-q', '--detach', self.base)
        (self.work / 'quiet-pull-fails').write_text('')
        out = self.node('apply', to, check=0).stdout
        calls = self.calls_list()
        self.assertIn('docker pull (plain) codeberg.org/f/forgejo:16.0.6@sha256:' + 'e' * 64, calls)
        self.assertIn('docker image inspect codeberg.org/f/forgejo@sha256:' + 'e' * 64, calls,
                      'checked by repo@digest, the form every image store looks up')
        self.assertIn('is on this node by its digest', out)
        self.assertIn('komodo', ' '.join(c for c in calls if ' up ' in c))

    def test_an_image_already_pulled_by_hand_passes_even_when_both_pulls_fail(self):
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: reg.example/k/komodo:2@sha256:' + 'f' * 64 + '\n')
        to = self.commit('komodo by digest')
        self.git('checkout', '-q', '--detach', self.base)
        (self.work / 'pull-fails').write_text('')
        (self.work / 'present').write_text('reg.example/k/komodo@sha256:' + 'f' * 64 + '\n')
        out = self.node('apply', to, check=0).stdout
        self.assertIn('@@result done', out)

    def test_a_failed_pull_puts_the_checkout_back_and_restarts_nothing(self):
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('komodo')
        self.git('checkout', '-q', '--detach', self.base)
        (self.work / 'pull-fails').write_text('')
        self.git('update-index', '--assume-unchanged', 'nodes/cellar/compose.sh')
        self.node('apply', to, check=1)
        self.assertFalse([c for c in self.calls_list() if ' up ' in c])
        self.assertEqual(self.git('rev-parse', 'HEAD'), self.base)

    # ── an app built on the node ────────────────────────────────────────────
    LOCAL = 'services:\n  x:\n    build: .\n    image: purrbrews/komodo:local\n'

    def make_komodo_local(self):
        # grinder's embedding-worker: its image is built from its Dockerfile here and is in no registry
        self.write('stacks/g/komodo/docker-compose.yml', self.LOCAL)
        self.write('stacks/g/komodo/Dockerfile', 'FROM scratch\n')
        (self.work / 'running/komodo').write_text('purrbrews/komodo:local\n')
        self.base = self.commit('komodo is built here')

    def test_an_app_built_here_is_built_not_pulled_before_anything_restarts(self):
        # 2026-12-28: a settings change alone put embedding-worker in the plan, and pulling it stopped grinder
        self.make_komodo_local()
        self.write('nodes/cellar/node.conf', 'APPS=(traefik komodo homeassistant idle)\n# changed\n')
        self.write('stacks/g/traefik/docker-compose.yml', 'services:\n  x:\n    image: traefik:v3.7.23\n')
        to = self.commit('settings')
        self.git('checkout', '-q', '--detach', self.base)
        self.assertIn('@@result done', self.node('apply', to, check=0).stdout)
        calls = self.calls_list()
        self.assertFalse([c for c in calls if c.startswith('docker pull') and ':local' in c])
        self.assertIn('docker pull traefik:v3.7.23', calls)
        self.assertEqual(calls.count('compose.sh komodo build'), 1)
        self.assertLess(calls.index('compose.sh komodo build'), min(i for i, c in enumerate(calls) if ' up ' in c))
        self.assertFalse([c for c in calls if c.endswith(' build') and 'komodo' not in c])

    def test_a_changed_dockerfile_is_built_and_going_back_builds_the_old_one_again(self):
        # both builds carry the same :local tag, so going back without a build would start the new one
        self.make_komodo_local()
        self.write('stacks/g/komodo/Dockerfile', 'FROM scratch\nLABEL v=2\n')
        to = self.commit('komodo Dockerfile')
        self.git('checkout', '-q', '--detach', self.base)
        stub(self.root / 'nodes/cellar/compose.sh', '''
             echo "compose.sh $*" >> "$WORK/calls"
             [ "$2" = build ] && echo "built from: $(tail -n1 "$WORK/root/stacks/g/komodo/Dockerfile")" >> "$WORK/calls"
             exit 0
             ''')
        self.git('update-index', '--assume-unchanged', 'nodes/cellar/compose.sh')
        self.node('apply', to, check=0)
        calls = self.calls_list()
        self.assertIn('built from: LABEL v=2', calls)
        self.assertIn('--force-recreate', [c for c in calls if ' up ' in c][0])
        self.calls.write_text('')
        self.node('back', check=0)
        calls = self.calls_list()
        up = next(i for i, c in enumerate(calls) if ' up ' in c)
        self.assertLess(calls.index('built from: FROM scratch'), up)

    def test_a_failed_build_puts_the_checkout_back_and_restarts_nothing(self):
        self.make_komodo_local()
        self.write('stacks/g/komodo/Dockerfile', 'FROM nowhere\n')
        to = self.commit('komodo Dockerfile')
        self.git('checkout', '-q', '--detach', self.base)
        stub(self.root / 'nodes/cellar/compose.sh',
             'echo "compose.sh $*" >> "$WORK/calls"; [ "$2" = build ] && exit 1; exit 0\n')
        self.git('update-index', '--assume-unchanged', 'nodes/cellar/compose.sh')
        out = self.node('apply', to, check=1)
        self.assertIn("couldn't build komodo's image", out.stderr)
        self.assertFalse([c for c in self.calls_list() if ' up ' in c])
        self.assertEqual(self.git('rev-parse', 'HEAD'), self.base)

    def test_the_stop_message_speaks_of_this_run_only(self):
        # an app finished by an earlier run made a failed pull say "the apps before it are updated"
        self.write('stacks/g/traefik/docker-compose.yml', 'services:\n  x:\n    image: traefik:v3.7.23\n')
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('two')
        self.git('checkout', '-q', '--detach', self.base)
        stub(self.root / 'nodes/cellar/compose.sh', '[ "$1 $2" = "komodo up" ] && exit 1; exit 0\n')
        self.git('update-index', '--assume-unchanged', 'nodes/cellar/compose.sh')
        self.assertIn('The apps before it are updated', self.node('apply', to, check=1).stderr)
        again = self.node('apply', to, check=1).stderr   # traefik is done, komodo is the first one tried now
        self.assertIn('No other app was restarted', again)
        self.assertNotIn('Nothing was restarted', again)
        (self.work / 'pull-fails').write_text('')
        again = self.node('apply', to, check=1).stderr
        self.assertIn('Nothing was restarted on this node in this run', again)
        self.assertNotIn('The apps before it are updated', again)

    def test_no_fresh_dump_stops_before_the_app_with_a_database(self):
        self.write('stacks/g/homeassistant/docker-compose.yml', 'services:\n  x:\n    image: ha:2026.12.3\n')
        to = self.commit('ha')
        self.git('checkout', '-q', '--detach', self.base)
        out = self.node('apply', to, check=1)
        self.assertIn('no fresh dump of homeassistant', out.stderr)
        self.assertFalse([c for c in self.calls_list() if ' up ' in c])
        self.assertEqual(self.git('rev-parse', 'HEAD'), self.base)

    def test_an_optional_database_that_never_existed_does_not_block_but_a_missing_new_dump_does(self):
        self.write('stacks/g/homeassistant/backup', 'sqlite ha homeassistant/*.db  optional\n')
        self.write('stacks/g/homeassistant/docker-compose.yml', 'services:\n  x:\n    image: ha:2026.12.3\n')
        to = self.commit('ha, database optional')
        self.git('checkout', '-q', '--detach', self.base)
        out = self.node('apply', to, check=0)
        self.assertIn('homeassistant: no database yet', out.stdout)
        self.assertIn('homeassistant', ' '.join(c for c in self.calls_list() if ' up ' in c))
        # once a dump has existed, a missing fresh one stops the update again
        self.git('checkout', '-q', '--detach', self.base)
        shutil.rmtree(self.work / 'state', ignore_errors=True)
        (self.work / 'dumps/cellar/homeassistant').mkdir(parents=True)
        (self.work / 'dumps/cellar/homeassistant/old.gz').write_text('x')
        out = self.node('apply', to, check=1)
        self.assertIn('no fresh dump of homeassistant', out.stderr)
        self.assertIn('Nothing was restarted on this node', out.stderr)

    def test_an_unanswered_optional_question_holds_the_app_and_skips_setup(self):
        # setup-secrets.sh can't ask without a terminal, and an optional key it can't ask lands blank for good
        self.write('stacks/g/komodo/secrets.conf', 'KOMODO_JWT  hex 64\nKOMODO_OIDC  prompt optional pasted from percolator\n')
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        self.write('stacks/g/traefik/docker-compose.yml', 'services:\n  x:\n    image: traefik:v3.7.23\n')
        to = self.commit('komodo oidc')
        self.git('checkout', '-q', '--detach', self.base)
        plan = self.node('plan', to, check=0).stdout
        self.assertIn('@@pending komodo KOMODO_OIDC', plan)
        self.assertIn('pasted from percolator', plan)
        out = self.node('apply', to, check=2).stdout
        calls = self.calls_list()
        self.assertNotIn('setup-secrets.sh', calls)
        self.assertIn('render-configs.sh', calls)
        self.assertEqual([c.split()[1] for c in calls if ' up ' in c], ['traefik'])
        self.assertIn('@@held komodo', out)
        self.assertTrue((self.work / 'state/current/from').exists(), 'a held update stays open')

        # answered later (setup over ssh -t), then only komodo
        (self.root / 'stacks/g/komodo/secrets.env.local').write_text('KOMODO_JWT=abc\nKOMODO_OIDC=\n')
        self.calls.write_text('')
        out = self.node('apply', to, 'komodo', check=0).stdout
        self.assertEqual([c.split()[1] for c in self.calls_list() if ' up ' in c], ['komodo'])
        self.assertIn('--force-recreate', [c for c in self.calls_list() if ' up ' in c][0])
        self.assertTrue((self.work / 'state/last/from').exists(), 'nothing left, so the update is finished')

    def test_a_rerun_carries_on_and_skips_what_is_done(self):
        self.write('stacks/g/traefik/docker-compose.yml', 'services:\n  x:\n    image: traefik:v3.7.23\n')
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('two')
        self.git('checkout', '-q', '--detach', self.base)
        stub(self.root / 'nodes/cellar/compose.sh',
             'echo "compose.sh $*" >> "$WORK/calls"; [ "$1 $2" = "komodo up" ] && [ ! -f "$WORK/fixed" ] && exit 1; exit 0\n')
        self.git('update-index', '--assume-unchanged', 'nodes/cellar/compose.sh')
        self.node('apply', to, check=1)
        (self.work / 'fixed').write_text('')
        self.calls.write_text('')
        out = self.node('apply', to, check=0).stdout
        self.assertIn('traefik: done in an earlier run', out)
        self.assertEqual([c.split()[1] for c in self.calls_list() if ' up ' in c], ['komodo'])

    # ── what the apps say before and after ──────────────────────────────────
    def test_an_app_whose_check_says_no_is_held_and_keeps_its_rendered_config(self):
        # Authelia before korat exists: its update-check.sh says no, and a restart mustn't read the new config
        self.write('stacks/g/traefik/config.yml.template', 'a: 2\n')
        self.write('stacks/g/traefik/update-check.sh', 'echo "  traefik: korat can\'t log in"; exit 3\n', 0o755)
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('traefik waits')
        self.git('checkout', '-q', '--detach', self.base)
        stub(self.root / 'nodes/cellar/setup-secrets.sh',
             'echo setup-secrets.sh >> "$WORK/calls"; echo "a: 2" > "$WORK/root/stacks/g/traefik/config.yml"\n')
        self.git('update-index', '--assume-unchanged', 'nodes/cellar/setup-secrets.sh')
        out = self.node('apply', to, check=2)
        self.assertIn("korat can't log in", out.stderr + out.stdout)
        ups = [c.split()[1] for c in self.calls_list() if ' up ' in c]
        self.assertEqual(ups, ['komodo'])
        self.assertNotIn('docker pull traefik:v3.7.22', self.calls_list(), 'a held app pulls nothing')
        self.assertIn('docker pull komodo:2', self.calls_list())
        self.assertEqual((self.root / 'stacks/g/traefik/config.yml').read_text(), 'a: 1\n')

    def test_a_closed_upgrade_gate_holds_the_app_and_is_asked_without_recording(self):
        self.write('stacks/g/komodo/prepare.sh',
                   '# upgrade-gate\n[ -n "$PURRBREWS_GATE_CHECK" ] || { echo NOT-A-CHECK; exit 9; }\n'
                   'echo "komodo: follow docs/image-upgrades.md, then KOMODO_UPGRADE_READY=2"; exit 1\n', 0o755)
        to = self.commit('gate')
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('komodo 2')
        self.git('checkout', '-q', '--detach', self.base)
        self.assertIn('@@hold komodo', self.node('plan', to, check=0).stdout)
        out = self.node('apply', to, check=2)
        self.assertIn('KOMODO_UPGRADE_READY=2', out.stderr + out.stdout)
        self.assertNotIn('NOT-A-CHECK', out.stderr + out.stdout)
        self.assertFalse([c for c in self.calls_list() if ' up ' in c])

    def test_a_failed_check_afterwards_is_reported_without_undoing(self):
        self.write('stacks/g/homeassistant/update-verify.sh', 'echo "  ha: refuses the token"; exit 1\n', 0o755)
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('verify')
        self.git('checkout', '-q', '--detach', self.base)
        out = self.node('apply', to, check=0).stdout
        self.assertIn('@@verify-failed homeassistant', out)
        self.assertIn('refuses the token', out)

    def test_a_required_question_for_an_app_not_running_doesnt_stop_setup(self):
        # pourOver isn't running on grinder: its unanswered questions are for its own first setup
        self.write('stacks/g/idle/secrets.conf', 'IDLE_USER  prompt the account\n')
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('idle asks')
        self.git('checkout', '-q', '--detach', self.base)
        plan = self.node('plan', to, check=0).stdout
        self.assertNotIn('@@pending', plan)
        self.assertIn('not needed now (not running here; their own first setup asks): idle', plan)
        self.node('apply', to, check=0)
        self.assertIn('setup-secrets.sh', self.calls_list())

    def test_the_dry_run_asks_the_apps_checks_as_they_are_at_the_new_commit(self):
        # Authelia showed as a plain update in the first dry run; its check only exists at the new commit
        self.write('stacks/g/traefik/update-check.sh',
                   '. "$(dirname "$0")/../../_lib/common.sh"\n'
                   'grep -q KORAT "$(dirname "$0")/secrets.env.local" || { echo "  traefik: korat missing"; exit 3; }\n', 0o755)
        self.write('stacks/g/traefik/docker-compose.yml', 'services:\n  x:\n    image: traefik:v3.7.23\n')
        to = self.commit('check')
        self.git('checkout', '-q', '--detach', self.base)
        (self.root / 'stacks/g/traefik/secrets.env.local').write_text('ADMIN=1\n')
        plan = self.node('plan', to, check=0).stdout
        self.assertIn('@@hold traefik', plan)
        self.assertIn('korat missing', plan)
        self.assertEqual(self.git('rev-parse', 'HEAD'), self.base)
        (self.root / 'stacks/g/traefik/secrets.env.local').write_text('KORAT=1\n')
        self.assertNotIn('@@hold', self.node('plan', to, check=0).stdout, 'it reads the node\'s settings as they are')

    # ── firewall ────────────────────────────────────────────────────────────
    UFW = textwrap.dedent('''\
        Status: active
             To                         Action      From
        [ 1] 22/tcp                     ALLOW IN    192.168.1.0/24             # purrbrews: ssh from LAN
        [ 2] 9120/tcp                   ALLOW FWD   192.168.1.0/24             # purrbrews cellar: komodo core from LAN
        [ 3] 9120/tcp                   ALLOW FWD   192.168.1.10               # purrbrews cellar: komodo periphery on sieve
        [ 4] 22/tcp                     ALLOW IN    100.64.0.0/10              # purrbrews cellar: ssh over the tailnet
        [ 5] 9120/tcp (v6)              ALLOW FWD   Anywhere (v6)              # purrbrews cellar: komodo core from LAN
        ''')

    def test_stale_firewall_rules_are_listed_and_pruned_newest_first_never_ssh(self):
        (self.work / 'ufw-status').write_text(self.UFW)
        self.write('stacks/g/komodo/firewall', 'route tcp 9120 $SIEVE_LAN_IP  # komodo periphery on sieve\n')
        to = self.commit('komodo firewall')
        self.git('checkout', '-q', '--detach', self.base)
        plan = self.node('plan', to, check=0).stdout
        self.assertIn('@@stale-firewall 2', plan)
        out = self.node('apply', to, '--prune-firewall', check=0).stdout
        calls = self.calls_list()
        self.assertIn('firewall.sh', calls)
        deletes = [c for c in calls if c.startswith('ufw --force delete')]
        self.assertEqual(deletes, ['ufw --force delete 5', 'ufw --force delete 2'])
        self.assertLess(calls.index('firewall.sh'), calls.index(deletes[0]), 'the new rules go in first')
        self.assertIn('deleted:', out)

    def test_a_rule_whose_source_moved_is_stale_though_its_label_is_still_asked_for(self):
        # sieve: the voice rules kept "whisper from Home Assistant only" when Home Assistant moved from
        # mochaPot (.13) to cellar (.12), so the rules from .13 stayed
        (self.work / 'ufw-status').write_text(textwrap.dedent('''\
            Status: active
                 To                         Action      From
            [ 1] 22/tcp                     ALLOW IN    192.168.1.0/24             # purrbrews: ssh from LAN
            [ 2] 10300/tcp                  ALLOW FWD   192.168.1.13               # purrbrews cellar: whisper from Home Assistant only
            [ 3] 10300/tcp                  ALLOW FWD   192.168.1.12               # purrbrews cellar: whisper from Home Assistant only
            [ 4] 9120/tcp                   ALLOW FWD   192.168.1.0/24             # purrbrews cellar: komodo core from LAN
            '''))
        self.write('stacks/_lib/common.sh', (self.root / 'stacks/_lib/common.sh').read_text()
                   + 'env_value() { case "$1" in CELLAR_LAN_IP) echo 192.168.1.12 ;; *) printf %s "$WORK/dumps" ;; esac; }\n')
        self.base = self.commit('the node\'s settings give cellar as .12')
        self.write('stacks/g/homeassistant/firewall', 'route tcp 10300 $CELLAR_LAN_IP  # whisper from Home Assistant only\n')
        to = self.commit('whisper from cellar')
        self.git('checkout', '-q', '--detach', self.base)
        plan = self.node('plan', to, check=0).stdout
        self.assertIn('@@stale-firewall 1', plan)
        self.assertIn('192.168.1.13', plan)
        self.node('apply', to, '--prune-firewall', check=0)
        deletes = [c for c in self.calls_list() if c.startswith('ufw --force delete')]
        self.assertEqual(deletes, ['ufw --force delete 2'], 'only the rule from the old address goes')

    def test_without_the_flag_no_rule_is_deleted(self):
        (self.work / 'ufw-status').write_text(self.UFW)
        self.write('stacks/g/komodo/firewall', 'route tcp 9120 $SIEVE_LAN_IP  # komodo periphery on sieve\n')
        to = self.commit('komodo firewall')
        self.git('checkout', '-q', '--detach', self.base)
        self.node('apply', to, check=0)
        self.assertFalse([c for c in self.calls_list() if c.startswith('ufw --force')])

    def test_pruning_runs_the_firewall_step_first_even_when_no_list_changed(self):
        # sieve: the voice satellite's rule was relabelled long ago and firewall.sh never re-ran
        (self.work / 'ufw-status').write_text(self.UFW)
        self.write('stacks/g/komodo/firewall', 'route tcp 9120 $SIEVE_LAN_IP  # komodo periphery on sieve\n')
        self.commit('relabelled earlier')
        self.base = self.git('rev-parse', 'HEAD')
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('komodo 2')
        self.git('checkout', '-q', '--detach', self.base)
        self.node('apply', to, '--prune-firewall', check=0)
        calls = self.calls_list()
        deletes = [c for c in calls if c.startswith('ufw --force delete')]
        self.assertIn('firewall.sh', calls)
        self.assertTrue(deletes)
        self.assertLess(calls.index('firewall.sh'), calls.index(deletes[0]))

    # ── values carried between nodes, steps done by script ──────────────────
    def test_relay_lists_gets_and_sets_a_value_and_restarts_the_app(self):
        self.write('stacks/g/komodo/secrets.conf', 'KOMODO_JWT  hex 64\nKOMODO_OIDC  from percolator authelia KOMODO_OIDC_CLIENT_SECRET\n')
        self.commit('from')
        listed = self.node('relay-list', check=0).stdout
        self.assertIn('@@relay komodo KOMODO_OIDC percolator authelia KOMODO_OIDC_CLIENT_SECRET', listed)
        got = self.node('relay-get', 'komodo', 'KOMODO_JWT', check=0).stdout
        import base64
        self.assertIn('@@value ' + base64.b64encode(b'abc').decode(), got)
        self.assertIn('@@value -', self.node('relay-get', 'komodo', 'KOMODO_OIDC', check=0).stdout)
        secret = 'cafe' * 16
        env = dict(self.env, PURRBREWS_RELAY_VALUE=base64.b64encode(secret.encode()).decode())
        done = subprocess.run([BASH, '-c', HARNESS, 'harness', 'relay-set', 'komodo', 'KOMODO_OIDC'], env=env,
                              capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertNotIn(secret, done.stdout + done.stderr, 'the value is never printed')
        self.assertIn(f'KOMODO_OIDC={secret}', (self.root / 'stacks/g/komodo/secrets.env.local').read_text())
        self.assertTrue((self.root / 'stacks/g/komodo/secrets.env.local.before-relay').exists())
        self.assertIn('compose.sh komodo up -d --force-recreate --wait --wait-timeout 300', self.calls_list())

    def test_the_dry_run_lists_what_the_target_commit_carries_before_the_checkout_moves(self):
        start = self.git('rev-parse', 'HEAD')
        self.write('stacks/g/komodo/secrets.conf', 'KOMODO_JWT  hex 64\nKOMODO_OIDC  from percolator authelia KOMODO_OIDC_CLIENT_SECRET\n')
        target = self.commit('from')
        self.git('checkout', '-q', '--detach', start)   # the node is still on its old commit
        self.assertNotIn('@@relay', self.node('relay-list', check=0).stdout)
        listed = self.node('relay-list', target, check=0).stdout
        self.assertIn('@@relay komodo KOMODO_OIDC percolator authelia KOMODO_OIDC_CLIENT_SECRET', listed)
        self.assertEqual(self.git('rev-parse', 'HEAD'), start, 'listing moves nothing')

    def test_a_prepare_step_says_what_it_would_do_in_the_dry_run_and_does_it_on_apply(self):
        self.write('stacks/g/traefik/update-prepare.sh',
                   '[ "$2" = --dry-run ] && { echo "  traefik (prepare): would create korat"; exit 10; }\n'
                   'echo "prepare traefik" >> "$WORK/calls"; touch "$WORK/korat"; echo "  traefik (prepare): korat created"\n', 0o755)
        self.write('stacks/g/traefik/update-check.sh', '[ -f "$WORK/korat" ] || { echo "  no korat"; exit 3; }\n', 0o755)
        self.write('stacks/g/traefik/docker-compose.yml', 'services:\n  x:\n    image: traefik:v3.7.23\n')
        to = self.commit('prepare')
        self.git('checkout', '-q', '--detach', self.base)
        plan = self.node('plan', to, check=0).stdout
        self.assertIn('would create korat', plan)
        self.assertNotIn('@@hold', plan, 'what the script will do itself is no hold')
        self.assertFalse((self.work / 'korat').exists(), 'the dry run changes nothing')
        out = self.node('apply', to, check=0).stdout
        calls = self.calls_list()
        self.assertLess(calls.index('prepare traefik'), calls.index(next(c for c in calls if 'traefik up' in c)))
        self.assertIn('@@done traefik', out)

    def test_the_backup_window_needs_the_one_off_flag_and_then_pauses_the_timers(self):
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('komodo 2')
        self.git('checkout', '-q', '--detach', self.base)
        self.env['FAKE_HOUR'] = '2'
        self.assertIn('--during-backups', self.node('apply', to, check=3).stderr)
        self.node('apply', to, '--during-backups', check=0)
        calls = self.calls_list()
        self.assertIn('systemctl stop purrbrews-backup@nightly.timer', calls)
        self.assertIn('systemctl start purrbrews-backup@nightly.timer', calls)
        self.assertLess(calls.index('systemctl stop purrbrews-backup@nightly.timer'),
                        calls.index(next(c for c in calls if ' up ' in c)))
        self.assertEqual(calls[-1], 'systemctl start purrbrews-backup@nightly.timer', 'the timers come back at the end')

    def test_an_unexpected_failure_says_where_and_puts_the_backup_timers_back(self):
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('komodo 2')
        self.git('checkout', '-q', '--detach', self.base)
        (self.work / 'state').write_text('not a folder\n')   # the state folder can't be made
        self.env['FAKE_HOUR'] = '2'
        done = self.node('apply', to, '--during-backups')
        self.assertNotEqual(done.returncode, 0)
        self.assertIn('STOPPED: line', done.stderr, 'the failing line is named')
        self.assertIn('@@result failed', done.stdout, 'the Mac gets a result to report')
        calls = self.calls_list()
        self.assertIn('systemctl stop purrbrews-backup@nightly.timer', calls)
        self.assertEqual(calls[-1], 'systemctl start purrbrews-backup@nightly.timer', 'the timers come back')
        self.assertFalse([c for c in calls if ' up ' in c])

    def test_templates_with_nothing_rendered_yet_do_not_stop_the_update(self):
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        self.write('stacks/g/komodo/zzz.yml.template', 'a: 1\n')   # an app that never rendered it
        to = self.commit('komodo 2')
        self.git('checkout', '-q', '--detach', self.base)
        self.assertIn('@@result done', self.node('apply', to, check=0).stdout)

    # ── back ────────────────────────────────────────────────────────────────
    def test_back_recreates_on_the_old_commit_but_leaves_a_migrated_database_alone(self):
        self.write('stacks/g/homeassistant/docker-compose.yml', 'services:\n  x:\n    image: ha:2026.12.3\n')
        self.write('stacks/g/komodo/docker-compose.yml', 'services:\n  x:\n    image: komodo:2\n')
        to = self.commit('two')
        self.git('checkout', '-q', '--detach', self.base)
        stub(self.root / 'nodes/cellar/backup.sh',
             'mkdir -p "$WORK/dumps/cellar/homeassistant"; echo x > "$WORK/dumps/cellar/homeassistant/ha.gz"\n')
        self.git('update-index', '--assume-unchanged', 'nodes/cellar/backup.sh')
        self.node('apply', to, check=0)
        self.calls.write_text('')
        out = self.node('back', check=0).stdout
        self.assertEqual(self.git('rev-parse', 'HEAD'), self.base)
        self.assertEqual([c.split()[1] for c in self.calls_list() if ' up ' in c], ['komodo'])
        self.assertIn('homeassistant: left on the new image', out)
        self.assertFalse((self.work / 'state/last').exists())


@unittest.skipUnless(os.name == 'posix' and BASH, 'needs POSIX Bash')
class FleetFromTheMac(unittest.TestCase):
    PW = 'tabby-secret-42'
    SHA = 'a' * 40

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)
        self.bin = self.work / 'bin'
        self.bin.mkdir()
        # ssh: records its arguments and what came on stdin; sieve doesn't answer
        stub(self.bin / 'ssh', f'''
            for a in "$@"; do last="$a"; done
            for a in "$@"; do case "$a" in barista@*) host="${{a#barista@}}" ;; esac; done
            echo "ARGS $*" >> "$WORK/argv"
            [ "$host" = 192.168.1.10 ] && exit 255
            case "$last" in
              true) exit 0 ;;
              *rev-parse*) echo {self.SHA} ;;
              bash\\ -s*) cat > "$WORK/stdin-$host"; mode="$(echo "$last" | cut -d' ' -f4)"
                         echo "$host $mode" >> "$WORK/runs"
                         case "$mode" in plan) echo '@@result planned' ;; apply) echo '@@result done' ;; esac ;;
            esac
            ''')
        stub(self.bin / 'stty', 'exit 0\n')
        self.env = dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}', WORK=str(self.work),
                        PURRBREWS_LOG_DIR=str(self.work / 'logs'))

    def fleet(self, *args, answers=''):
        return subprocess.run([BASH, str(FLEET_SCRIPT), *args], input=f'{self.PW}\n{answers}', env=self.env,
                              capture_output=True, text=True)

    def test_dry_run_plans_every_answering_node_in_order_and_changes_nothing(self):
        done = self.fleet()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        runs = (self.work / 'runs').read_text().split('\n')
        self.assertEqual([r for r in runs if r and 'relay' not in r], ['192.168.1.12 plan', '192.168.1.11 plan', '192.168.1.14 plan',
                                                  '192.168.1.13 plan'])
        self.assertIn("skipped: sieve (192.168.1.10) doesn't answer", done.stdout)
        self.assertIn(f'--apply --to {self.SHA}', done.stdout)

    def test_the_password_goes_on_stdin_only_never_on_a_command_line_or_in_the_log(self):
        self.fleet()
        self.assertNotIn(self.PW, (self.work / 'argv').read_text())
        self.assertIn(self.PW + '\n', (self.work / 'stdin-192.168.1.12').read_text())
        for log in (self.work / 'logs').iterdir():
            self.assertNotIn(self.PW, log.read_text())

    def test_apply_asks_once_then_updates_node_by_node(self):
        done = self.fleet('--apply', answers='yes\n')
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        runs = [r for r in (self.work / 'runs').read_text().split('\n') if r and 'relay' not in r]
        self.assertEqual(runs[4:], ['192.168.1.12 apply', '192.168.1.11 apply', '192.168.1.14 apply',
                                    '192.168.1.13 apply'])

    def test_a_node_that_ends_without_a_word_gets_its_backup_timer_checked(self):
        stub(self.bin / 'ssh', f'''
            for a in "$@"; do last="$a"; done
            case "$last" in
              true) exit 0 ;;
              *rev-parse*) echo {self.SHA} ;;
              *is-active*) echo inactive ;;
              bash\\ -s*) cat > /dev/null
                         case "$last" in *' plan '*) echo '@@result planned' ;; *' apply '*) exit 255 ;; esac ;;
            esac
            ''')
        done = self.fleet('--apply', '--during-backups', answers='yes\n')
        self.assertEqual(done.returncode, 1)
        self.assertIn('sent back no result', done.stdout)
        self.assertIn("cellar's backup timer is inactive", done.stdout)
        self.assertIn('sudo systemctl start purrbrews-backup@cellar.timer', done.stdout)

    def test_no_yes_no_update(self):
        done = self.fleet('--apply', answers='no\n')
        self.assertEqual(done.returncode, 1)
        self.assertNotIn('apply', (self.work / 'runs').read_text())

    def test_the_carry_on_line_after_a_stop_keeps_every_flag_of_the_run(self):
        stub(self.bin / 'ssh', f'''
            for a in "$@"; do last="$a"; done
            case "$last" in
              true) exit 0 ;;
              *rev-parse*) echo {self.SHA} ;;
              bash\\ -s*) cat > /dev/null
                         case "$last" in *' plan '*) echo '@@result planned' ;; *' apply '*) echo '@@result refused' ;; esac ;;
            esac
            ''')
        done = self.fleet('--apply', '--prune-firewall', '--during-backups', answers='yes\n')
        self.assertEqual(done.returncode, 1)
        self.assertIn(f'--apply --prune-firewall --during-backups --to {self.SHA}', done.stdout)

    def test_back_needs_one_node(self):
        self.assertEqual(self.fleet('--back').returncode, 1)

    def test_a_step_by_hand_pauses_the_run_then_is_checked_before_it_carries_on(self):
        """Run in a terminal (a pty), as from the Mac: held on the first apply, done after the pause."""
        import pty
        import select
        stub(self.bin / 'ssh', f'''
            for a in "$@"; do last="$a"; done
            case "$last" in
              true) exit 0 ;;
              *rev-parse*) echo {self.SHA} ;;
              bash\\ -s*) cat > /dev/null; echo "$last" | cut -d' ' -f4- >> "$WORK/runs"
                         case "$last" in
                           *' plan '*) echo '@@result planned' ;;
                           *' apply '*) n=$(cat "$WORK/n" 2>/dev/null || echo 0); echo $((n + 1)) > "$WORK/n"
                                        if [ "$n" = 0 ]; then echo '  authelia: korat missing'; echo '@@held authelia'; echo '@@result held'
                                        else echo '@@result done'; fi ;;
                         esac ;;
            esac
            ''')
        master, slave = pty.openpty()
        env = dict(self.env, PURRBREWS_NODES='percolator=192.168.1.11')
        proc = subprocess.Popen([BASH, str(FLEET_SCRIPT), '--apply'], stdin=slave, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, env=env)
        os.close(slave)
        os.write(master, f'{self.PW}\nyes\ndone\n'.encode())
        out, _ = proc.communicate(timeout=30)
        os.close(master)
        out = out.decode()
        self.assertEqual(proc.returncode, 0, out)
        self.assertIn('PAUSED on percolator: authelia', out)
        runs = [r.strip() for r in (self.work / 'runs').read_text().split('\n') if r.strip() and 'relay' not in r]
        self.assertEqual(runs, [f'plan {self.SHA}', f'apply {self.SHA}', f'apply {self.SHA} authelia'])
        self.assertIn('All nodes done', out)
        self.assertNotIn('Held for later', out)

    def test_a_value_is_carried_between_nodes_without_being_shown_or_logged(self):
        fake = 'b64fakevalue'  # a stand-in, not a real value
        stub(self.bin / 'ssh', f'''
            for a in "$@"; do last="$a"; done
            for a in "$@"; do case "$a" in barista@*) host="${{a#barista@}}" ;; esac; done
            case "$last" in
              true) exit 0 ;;
              *rev-parse*) echo {self.SHA} ;;
              bash\\ -s*) IFS= read -r l1; IFS= read -r pw; IFS= read -r l3; IFS= read -r value; cat > /dev/null
                         set -- $last; mode="$4"
                         case "$host:$mode" in
                           *:plan) echo '@@result planned' ;;
                           *:apply) echo '@@result done' ;;
                           192.168.1.12:relay-list) echo '@@relay komodo KOMODO_OIDC percolator authelia KOMODO_OIDC_CLIENT_SECRET' ;;
                           192.168.1.11:relay-get) echo '@@value {fake}' ;;
                           192.168.1.12:relay-get) echo '@@value -' ;;
                           192.168.1.12:relay-set) echo "$value" > "$WORK/set-value"; echo '@@relayed komodo KOMODO_OIDC' ;;
                           *:relay-list) : ;;
                         esac ;;
            esac
            ''')
        env = dict(self.env, PURRBREWS_NODES='cellar=192.168.1.12 percolator=192.168.1.11')
        done = subprocess.run([BASH, str(FLEET_SCRIPT), '--apply'], input=f'{self.PW}\nyes\n', env=env,
                              capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((self.work / 'set-value').read_text().strip(), fake, 'the value reached the node that needs it')
        self.assertIn('cellar komodo KOMODO_OIDC: carried over from percolator', done.stdout)
        self.assertNotIn(fake, done.stdout + done.stderr)
        for log in (self.work / 'logs').iterdir():
            self.assertNotIn(fake, log.read_text())

    def test_the_node_side_hands_the_password_to_sudo_and_runs_the_commit_s_script(self):
        """The boot text, run through bash as ssh would on a node, with git standing in for the checkout."""
        stub(self.bin / 'git', '''
            case "$*" in
              *show*) printf '%s\\n' 'echo "ARGS $*"; [ "$(sh "$SUDO_ASKPASS")" = "$TEST_PW" ] && echo PW_OK; command -v sudo' ;;
            esac
            exit 0
            ''')
        boot = FLEET_SCRIPT.read_text().split("<<'NODE_BOOT'\n", 1)[1].split('\nNODE_BOOT\n', 1)[0]
        stream = boot.replace('IFS= read -r PURRBREWS_SUDO_PW\n', f'IFS= read -r PURRBREWS_SUDO_PW\n{self.PW}\n', 1)
        sudo_ok = subprocess.run(['sudo', '-n', 'true'], capture_output=True).returncode == 0
        if not sudo_ok:
            self.skipTest('needs passwordless sudo to stand in for the node')
        done = subprocess.run([BASH, '-s', '--', 'plan', self.SHA, 'komodo'], input=stream, capture_output=True,
                              text=True, env=dict(self.env, TEST_PW=self.PW))
        self.assertIn(f'ARGS plan {self.SHA} komodo', done.stdout, done.stderr)
        self.assertIn('PW_OK', done.stdout)
        self.assertTrue(done.stdout.strip().endswith('/sudo'), 'sudo resolves to the askpass shim')


if __name__ == '__main__':
    unittest.main()
