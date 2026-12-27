"""Offline checks for scripts/verify-node.sh (on a node) and scripts/verify-fleet.sh (on the Mac).

Stubs stand in for docker, sudo, systemctl, ufw, ssh and curl, so what the checks conclude (pass, fail,
skip, warn) and the page the Mac writes can be checked without a node, and so can the promise that
nothing is changed."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[1]
NODE = ROOT / 'scripts/verify-node.sh'
FLEET = ROOT / 'scripts/verify-fleet.sh'
BASH = shutil.which('bash')
GIT = shutil.which('git')
PIN = 'ghcr.io/x/app:2@sha256:' + 'a' * 64


def stub(path, body):
    path.write_text('#!/bin/sh\n' + textwrap.dedent(body))
    path.chmod(0o755)


@unittest.skipUnless(os.name == 'posix' and BASH and GIT, 'needs POSIX Bash and git')
class VerifyNode(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)
        self.root = self.work / 'root'
        self.bin = self.work / 'bin'
        self.bin.mkdir()
        (self.work / 'ps').mkdir()
        self.calls = self.work / 'calls'
        self.calls.write_text('')
        stub(self.bin / 'sudo', 'exec "$@"\n')
        stub(self.bin / 'docker', '''
            echo "docker $1" >> "$WORK/calls"
            case "$1" in
              ps) dir="$(printf '%s' "$*" | sed 's#.*working_dir=##; s# .*##')"; cat "$WORK/ps/$(basename "$dir")" 2>/dev/null ;;
              inspect) cat "$WORK/labels" 2>/dev/null ;;
            esac
            ''')
        stub(self.bin / 'systemctl', '''
            echo "systemctl $*" >> "$WORK/calls"
            case "$*" in
              *list-units*) echo "purrbrews-backup@cellar.timer loaded active waiting" ;;
              is-active*) cat "$WORK/timer-state" 2>/dev/null || echo active ;;
              *LastTriggerUSec*) echo "Sat 2026-12-27 01:30:00 IST" ;;
              *Result*) echo success ;;
            esac
            ''')
        stub(self.bin / 'ufw', 'echo "ufw $*" >> "$WORK/calls"; echo "Status: active"\n')
        self.env = dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}', WORK=str(self.work),
                        PURRBREWS_ROOT=str(self.root), GIT_AUTHOR_NAME='t', GIT_AUTHOR_EMAIL='t@t',
                        GIT_COMMITTER_NAME='t', GIT_COMMITTER_EMAIL='t@t')
        self.root.mkdir()
        self.git('init', '-q')
        self.write('.gitignore', '.env\n*.env.local\n')
        self.write('.env', 'NODE=cellar\n')
        self.write('stacks/fleet.env', 'CELLAR_LAN_IP=192.168.1.12\nTZ=Asia/Kolkata\n')
        self.write('nodes/cellar/node.conf', 'APPS=(good wrong stopped idle)\n')
        for app in ['good', 'wrong', 'stopped', 'idle']:
            self.write(f'stacks/g/{app}/docker-compose.yml', f'services:\n  x:\n    image: {PIN}\n')
        self.git('add', '-A')
        self.git('commit', '-qm', 'one')
        self.sha = self.git('rev-parse', 'HEAD')
        ps = {
            'good': f'good|running|Up 2 hours (healthy)|{PIN}\n',
            'wrong': 'wrong|running|Up 2 hours|ghcr.io/x/app:1@sha256:' + 'b' * 64 + '\n',
            'stopped': f'stopped|exited|Exited (143) 3 hours ago|{PIN}\n',
        }
        for app, rows in ps.items():
            (self.work / 'ps' / app).write_text(rows)
        (self.work / 'labels').write_text('traefik.enable=true\ntraefik.http.routers.app.rule=Host(`app.example.test`)\n')

    def write(self, rel, text):
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def git(self, *args):
        return subprocess.run([GIT, '-C', str(self.root), *args], env=self.env, check=True,
                              capture_output=True, text=True).stdout.strip()

    def run_node(self):
        done = subprocess.run([BASH, str(NODE), self.sha], env=self.env, capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        return {tuple(line.split('|')[1:3]): line.split('|')[3:]
                for line in done.stdout.splitlines() if line.startswith('@@check|')}, done.stdout

    def test_each_app_gets_a_verdict(self):
        checks, out = self.run_node()
        self.assertEqual(checks[('node', 'commit')][0], 'PASS')
        self.assertEqual(checks[('app', 'good')][0], 'PASS')
        self.assertEqual(checks[('app', 'wrong')][0], 'FAIL')
        self.assertIn('but git pins', checks[('app', 'wrong')][1])
        self.assertEqual(checks[('app', 'stopped')][0], 'SKIP', 'stopped by hand is skipped, not failed')
        self.assertEqual(checks[('app', 'idle')], ['SKIP', 'not running here'])
        self.assertIn('@@host|good|app.example.test', out)
        self.assertEqual(checks[('firewall', 'ufw')][0], 'PASS')

    def test_an_unhealthy_container_or_a_paused_timer_fails(self):
        (self.work / 'ps' / 'good').write_text(f'good|running|Up 2 minutes (unhealthy)|{PIN}\n')
        (self.work / 'timer-state').write_text('inactive\n')
        checks, _ = self.run_node()
        self.assertEqual(checks[('app', 'good')][0], 'FAIL')
        self.assertEqual(checks[('backup', 'purrbrews-backup@cellar.timer')][0], 'FAIL')
        self.assertIn('sudo systemctl start', checks[('backup', 'purrbrews-backup@cellar.timer')][1])

    def test_an_address_the_node_sets_for_itself_is_named(self):
        self.write('nodes/cellar/.env.local', 'CELLAR_LAN_IP=192.168.1.13\n')
        checks, _ = self.run_node()
        self.assertEqual(checks[('settings', 'CELLAR_LAN_IP')],
                         ['WARN', 'this node says 192.168.1.13, fleet.env says 192.168.1.12'])

    def test_old_firewall_rules_are_counted_by_the_update_script_s_own_rule(self):
        self.write('scripts/update-node.sh', (ROOT / 'scripts/update-node.sh').read_text())
        self.git('add', '-A')
        self.git('commit', '-qm', 'with the update script')
        self.sha = self.git('rev-parse', 'HEAD')
        stub(self.bin / 'ufw', '''
            echo "ufw $*" >> "$WORK/calls"
            case "$*" in
              *numbered*) printf 'Status: active\\n[ 1] 22/tcp ALLOW IN Anywhere # purrbrews cellar: ssh\\n[ 2] 9120/tcp ALLOW FWD 192.168.1.0/24 # purrbrews cellar: komodo core from LAN\\n' ;;
              *) echo 'Status: active' ;;
            esac
            ''')
        checks, _ = self.run_node()
        self.assertEqual(checks[('firewall', 'old rules')][0], 'WARN')
        self.assertTrue(checks[('firewall', 'old rules')][1].startswith('1 no app asks for'), 'ssh is never counted')

    def test_it_changes_nothing(self):
        self.write('nodes/cellar/stray.txt', 'x\n')
        before = self.git('status', '--porcelain')
        checks, _ = self.run_node()
        self.assertEqual(checks[('node', 'stray files')][0], 'WARN')
        self.assertEqual(self.git('status', '--porcelain'), before)
        self.assertEqual(self.git('rev-parse', 'HEAD'), self.sha)
        verbs = {line.split()[0] + ' ' + line.split()[1] for line in self.calls.read_text().splitlines() if line}
        allowed = {'docker ps', 'docker inspect', 'ufw status'}
        self.assertTrue({v for v in verbs if not v.startswith('systemctl')} <= allowed, verbs)
        sysverbs = {line.split()[1] for line in self.calls.read_text().splitlines() if line.startswith('systemctl')}
        self.assertTrue(sysverbs <= {'list-units', 'is-active', 'show'}, sysverbs)


@unittest.skipUnless(os.name == 'posix' and BASH, 'needs POSIX Bash')
class VerifyFromTheMac(unittest.TestCase):
    PW = 'tabby-pass-42'

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)
        self.bin = self.work / 'bin'
        self.bin.mkdir()
        stub(self.bin / 'ssh', '''
            for a in "$@"; do last="$a"; done
            for a in "$@"; do case "$a" in barista@*) host="${a#barista@}" ;; esac; done
            echo "ARGS $*" >> "$WORK/argv"
            [ "$host" = 192.168.1.13 ] && exit 255
            case "$last" in
              true) exit 0 ;;
              bash\\ -s*) cat > "$WORK/stdin-$host"
                         case "$host" in
                           192.168.1.12) printf '@@node|cellar\\n@@check|app|komodo|PASS|1 running\\n@@host|komodo|komodo.example.test\\n' ;;
                           192.168.1.11) printf '@@node|percolator\\n@@check|app|freshrss|SKIP|stopped by hand\\n@@check|app|vault<b>|FAIL|unhealthy & sad\\n' ;;
                           *) printf '@@node|x\\n@@check|node|commit|PASS|on abc\\n' ;;
                         esac ;;
            esac
            ''')
        stub(self.bin / 'curl', 'echo "$*" >> "$WORK/curl"; printf "302 https://auth.example.test/?rd=x"\n')
        stub(self.bin / 'stty', 'exit 0\n')
        self.env = dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}', WORK=str(self.work),
                        PURRBREWS_LOG_DIR=str(self.work / 'logs'))

    def fleet(self, *args):
        return subprocess.run([BASH, str(FLEET), '--to', 'HEAD', '--no-open', *args], input=f'{self.PW}\n',
                              env=self.env, capture_output=True, text=True)

    def test_a_failure_fails_the_run_and_the_page_shows_every_node(self):
        done = self.fleet()
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn('1 to fix', done.stdout)
        self.assertIn("skipped: mochaPot (192.168.1.13) doesn't answer", done.stdout)
        page = next((self.work / 'logs').glob('verify-*.html')).read_text()
        for node in ['cellar', 'percolator', 'grinder', 'sieve', 'mochaPot']:
            self.assertIn(f'>{node}<', page)
        self.assertIn('vault&lt;b&gt;', page, 'what a node says is escaped')
        self.assertIn('unhealthy &amp; sad', page)
        self.assertIn('komodo.example.test sends you to sign in', page)
        self.assertNotIn('<script', page)
        self.assertNotIn('http://', page.replace('https://', ''))

    def test_the_password_goes_on_stdin_only(self):
        self.fleet()
        self.assertNotIn(self.PW, (self.work / 'argv').read_text())
        sent = (self.work / 'stdin-192.168.1.12').read_text()
        lines = sent.split('\n')
        self.assertEqual(lines[:3], ['IFS= read -r PURRBREWS_SUDO_PW', self.PW, 'IFS= read -r VERIFY_B64'])
        # bash -s reads its script from stdin, so each read line must come just before its value:
        # run the start of what was sent and check the password lands in the variable.
        got = subprocess.run([BASH, '-s'], input='\n'.join(lines[:4]) + '\nprintf %s "$PURRBREWS_SUDO_PW"\n',
                             capture_output=True, text=True)
        self.assertEqual(got.stdout, self.PW, got.stderr)
        for f in (self.work / 'logs').iterdir():
            self.assertNotIn(self.PW, f.read_text())

    def test_all_good_exits_zero(self):
        done = self.fleet('--node', 'grinder')
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('All good', done.stdout)


if __name__ == '__main__':
    unittest.main()
