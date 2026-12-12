#!/usr/bin/env python3
"""Run against the actual bundled agent; creates and removes only UUID test jobs."""
import json, os, pathlib, shutil, subprocess, tempfile, time, unittest, uuid
AGENT = pathlib.Path(os.environ.get('MACPAIR_AGENT', 'dist/MacPair.app/Contents/Resources/MacPairAgent')).resolve()
ROOT = pathlib.Path.home() / 'Library/Application Support/MacPair/Jobs'

class AgentTests(unittest.TestCase):
    def test_native_sample(self):
        result = subprocess.run([str(AGENT)], capture_output=True, text=True, timeout=8, check=True)
        value = json.loads(result.stdout)
        self.assertEqual(value['version'], 1)
        self.assertGreater(value['cores'], 0)
        self.assertGreater(value['memoryTotal'], 0)
        self.assertGreater(value['diskTotal'], value['diskFree'])
        self.assertTrue(0 <= value['cpu'] <= 100)
        self.assertIsInstance(value['interfaces'], list)
        self.assertNotIn('password', value)

    def test_reject_unscoped_job(self):
        result = subprocess.run([str(AGENT), '--job', '/tmp'], capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 64)

    def job(self, text):
        path = ROOT / str(uuid.uuid4()).upper()
        path.mkdir(parents=True, mode=0o700)
        self.addCleanup(lambda: shutil.rmtree(path))
        (path / 'build.sh').write_text('#!/bin/bash\nset -eu\n' + text)
        return path

    def test_real_exit_code_and_lock_cleanup(self):
        path = self.job('echo actual-output\nexit 7\n')
        result = subprocess.run([str(AGENT), '--job', str(path)], capture_output=True, text=True, timeout=8)
        self.assertEqual(result.returncode, 7)
        self.assertIn('actual-output', result.stdout)
        self.assertFalse((path / 'running').exists())

    def test_duplicate_worker_rejected(self):
        path = self.job('sleep 5\n')
        (path / 'running').mkdir()
        result = subprocess.run([str(AGENT), '--job', str(path)], capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 75)

    def test_cancel_reaches_stubborn_children(self):
        path = self.job("trap '' TERM\n( trap '' TERM; sleep 4; touch \"$(dirname \"$0\")/orphan\" ) &\nwait\n")
        process = subprocess.Popen([str(AGENT), '--job', str(path)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        time.sleep(0.5)
        (path / 'cancel').touch()
        process.communicate(timeout=8)
        self.assertEqual(process.returncode, 130)
        time.sleep(2)
        self.assertFalse((path / 'orphan').exists(), 'compiler child survived cancellation')
        self.assertFalse((path / 'running').exists())

if __name__ == '__main__':
    unittest.main(verbosity=2)
