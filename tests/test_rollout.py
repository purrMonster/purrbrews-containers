"""Offline checks for scripts/rollout-2026-12-25.sh: tabbyTally's copy before its one-way update."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'scripts/rollout-2026-12-25.sh'
BASH = shutil.which('bash')
OLD = 'ghcr.io/purrmonster/tabbytally:0.1.1@sha256:old'
NEW = 'ghcr.io/purrmonster/tabbytally:0.6.0@sha256:new'

HARNESS = r'''
source <(sed '$d' "$SCRIPT")
STATE="$WORK/state"; COPIES="$WORK/copies"; mkdir -p "$STATE"
running() { cat "$WORK/running"; }
pinned() { printf '%s\n' "$PINNED"; }
cd "$WORK/node"
copy_tabbytally
'''


def _stub(path, body):
    path.write_text('#!/bin/sh\n' + body)
    path.chmod(0o755)


@unittest.skipUnless(os.name == 'posix' and BASH, 'needs POSIX Bash')
class TabbyTallyCopy(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)
        bin_dir = self.work / 'bin'
        bin_dir.mkdir()
        (self.work / 'node').mkdir()
        _stub(bin_dir / 'sudo', 'exec "$@"\n')
        _stub(bin_dir / 'docker', 'case "$*" in\n'
              '  *pg_dump*) echo DUMP ;;\n'
              '  *pg_restore*) cat >/dev/null; echo "1; TABLE DATA public payments" ;;\n'
              'esac\n')
        _stub(bin_dir / 'date', 'echo "$FAKE_STAMP"\n')
        _stub(self.work / 'node/compose.sh', 'exit 0\n')
        self.env = dict(os.environ, PATH=f'{bin_dir}:{os.environ["PATH"]}', SCRIPT=str(SCRIPT),
                        WORK=str(self.work), PINNED=NEW)

    def run_copy(self, running, stamp):
        (self.work / 'running').write_text(running + '\n')
        env = dict(self.env, FAKE_STAMP=stamp)
        done = subprocess.run([BASH, '-c', HARNESS], env=env, capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        record = self.work / 'state/tabbytally-copy'
        return record.read_text().strip() if record.exists() else None

    def test_first_run_copies_before_the_update(self):
        recorded = self.run_copy(OLD, '20261226-100000')
        self.assertTrue(recorded.endswith('tabbytally-20261226-100000.pgdump'))
        self.assertEqual(Path(recorded).read_text().strip(), 'DUMP')

    def test_rerun_on_the_old_image_keeps_the_newest_copy(self):
        first = self.run_copy(OLD, '20261226-100000')
        second = self.run_copy(OLD, '20261226-120000')
        self.assertNotEqual(first, second)
        self.assertTrue(second.endswith('tabbytally-20261226-120000.pgdump'))
        self.assertTrue(Path(first).exists(), 'the earlier copy stays on disk')

    def test_up_to_date_keeps_the_recorded_copy(self):
        first = self.run_copy(OLD, '20261226-100000')
        again = self.run_copy(NEW, '20261226-120000')
        self.assertEqual(first, again)


if __name__ == '__main__':
    unittest.main()
