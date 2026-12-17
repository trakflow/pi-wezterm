"""Real Linux processes and linked worktrees. Only temporary repositories, no remotes."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest


class Coordination(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.home = self.root / "history"
        self.home.mkdir()
        self.env = dict(os.environ, PIW_HISTORY_DIR=str(self.home), PIW_RUN_ID="current",
                        GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null")
        app = self.root / "app-test"
        app.mkdir()
        self.script = app / "coordination.py"
        shutil.copyfile(Path(__file__).resolve().parents[1] / "guest" / self.script.name, self.script)
        self.cli = [sys.executable, "-B", self.script]
        self.repo = self.root / "main"
        self.repo.mkdir()
        self.sibling = self.root / "second"
        # A fake gh ensures even accidental calls can never write to GitHub.
        gh = self.root / "gh"
        gh.write_text("#!/bin/sh\nexit 0\n")
        gh.chmod(0o700)
        self.env["PATH"] = str(self.root) + ":" + self.env["PATH"]
        self.call(*self.cli, "install")
        self.env["PATH"] = str(app / "commands") + ":" + self.env["PATH"]
        self.call("git", "init", "-b", "main")
        self.call("git", "-c", "user.name=Test", "-c", "user.email=t@example.invalid", "commit", "--allow-empty", "-m", "initial")
        self.call("git", "worktree", "add", "-b", "work", self.sibling)

    def call(self, *argv, cwd=None, ok=True):
        result = subprocess.run(argv, cwd=cwd or self.repo, env=self.env, text=True,
                                capture_output=True, timeout=10)
        if ok:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, argv)
        return result

    def status(self):
        return json.loads(self.call(*self.cli, "recovery", "list").stdout)

    def test_competing_writers_and_interrupted_supervisor(self):
        proc = subprocess.Popen([*self.cli, "integrate", "touch ready; while ! test -e finish; do sleep .05; done"],
                                env=self.env, cwd=self.repo)
        try:
            for _ in range(160):
                if (self.repo / "ready").exists():
                    break
                time.sleep(.025)
            self.assertTrue((self.repo / "ready").exists())
            self.assertEqual(self.status()["unfinished"], [])
            # Child must retain the lock after an unexpected supervisor exit.
            proc.kill()
            proc.wait(timeout=3)
            for cmd in (["git", "-C", str(self.sibling), "merge", "main"],
                        ["gh", "pr", "merge", "1"], ["gh", "-R", "org/repo", "pr", "create"],
                        [*self.cli, "integrate", "touch should-not-run"]):
                self.assertIn("busy", self.call(*cmd, ok=False).stderr)
            self.assertFalse((self.repo / "should-not-run").exists())
            self.call("git", "status", cwd=self.sibling)
            separate = self.root / "other"
            self.call("git", "init", separate)
            self.call(*self.cli, "integrate", "git status", cwd=separate)
            self.assertEqual(self.status()["unfinished"], [])
        finally:
            (self.repo / "finish").touch()
            proc.wait(timeout=5)
        for _ in range(50):
            records = self.status()["unfinished"]
            if records:
                break
            time.sleep(.05)
        self.assertEqual(records[0]["state"], "interrupted")
        self.call("git", "-C", self.sibling, "merge", "main")
        self.call(*self.cli, "recovery", "resolve", records[0]["id"])
        self.assertFalse(self.status()["unfinished"])

    def test_failed_sequence_keeps_claims_but_no_command_or_arguments(self):
        (self.home / ".piw-task.json").write_text('{"claims":["ticket:17"]}')
        self.call(*self.cli, "integrate", "echo private-task; false | true; touch wrong", ok=False)
        self.assertFalse((self.repo / "wrong").exists())
        status = self.status()
        self.assertNotIn("private-task", str(status))
        record, = status["unfinished"]
        self.assertEqual(record["state"], "failed")
        self.assertEqual(record["before"], self.call("git", "rev-parse", "HEAD").stdout.strip())
        self.call(*self.cli, "recovery", "resolve", "../.piw-task", ok=False)
        self.call(*self.cli, "recovery", "resolve", record["id"])
        self.assertEqual(self.status(), {"claims": ["ticket:17"], "unfinished": []})

    def test_silent_precondition_failure_names_line_and_recovery_id(self):
        result = self.call(*self.cli, "integrate",
                           'git status --short\ntest "$(git rev-parse HEAD)" = private-value\ntouch wrong', ok=False)
        self.assertEqual(result.returncode, 1)
        self.assertIn("line 2 (exit 1)", result.stderr)
        self.assertNotIn("private-value", result.stderr)
        record, = self.status()["unfinished"]
        self.assertIn(record["id"], result.stderr)
        self.assertFalse((self.repo / "wrong").exists())
        check = self.call(*self.cli, "integrate", "if false; then exit 9; fi\nprintf ok")
        self.assertEqual(check.stdout, "ok")
        self.assertEqual(check.stderr, "")

    def test_running_worker_only_becomes_interrupted_on_a_new_run(self):
        directory = self.home / ".piw-recovery"
        directory.mkdir()
        key = "worker-" + "a" * 16
        (directory / (key + ".json")).write_text('{"kind":"worker","state":"running","run":"current"}')
        self.assertFalse(self.status()["unfinished"])
        self.call(*self.cli, "recovery", "resolve", key, ok=False)
        self.env["PIW_RUN_ID"] = "new-run"
        self.assertEqual(self.status()["unfinished"][0]["state"], "interrupted")
        self.call(*self.cli, "recovery", "resolve", key)
        self.assertFalse(self.status()["unfinished"])
