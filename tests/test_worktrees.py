"""Run inside a Linux test sandbox. No host checkout, network or remote required."""
import base64
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "guest"))
import worktrees as wt


class Tasks(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        base = Path(temp.name)
        wt.ROOT, wt.TREES, wt.WORK, wt.LOCK = base / "root", base / "piw-trees", base / "work", base / "tasks.lock"
        wt.ROOT.mkdir()
        wt.WORK.mkdir()
        self.repo = wt.WORK / "example"
        self.repo.mkdir()
        wt.git(self.repo, "init", "-b", "main")

    def commit(self):
        folder = self.repo / "folder & π"
        folder.mkdir()
        (folder / "value").write_text("first")
        wt.git(self.repo, "add", ".")
        wt.git(self.repo, "-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "-m", "initial")
        (folder / "value").write_text("unstaged")
        return folder

    def open(self, n, mode, path):
        return wt.main("prepare", str(n), mode, base64.b64encode(str(path).encode()).decode())

    def test_concurrent_writers_review_and_cold_recovery(self):
        source = self.commit()
        with ThreadPoolExecutor(2) as pool:
            a, b = pool.map(lambda n: self.open(n, "auto", source), (2, 3))
        for data, number in [(a, 2), (b, 3)]:
            path = Path(data["dir"])
            self.assertTrue(data["dirty"])
            self.assertEqual(wt.git(path, "branch", "--show-current"), f"piw/pi-{number}")
            self.assertEqual((path / "value").read_text(), "first")
            (path / "value").write_text(str(number))
            self.assertEqual(self.open(number, "resume", path), data)
            self.assertEqual(self.open(number, "auto", source), data)
        review = self.open(4, "review", source)
        self.assertEqual(self.open(4, "resume", source)["mode"], "review")
        self.assertEqual((Path(review["dir"]) / "value").read_text(), "unstaged")
        self.assertEqual(wt.git(self.repo, "worktree", "list").count("\n"), 2)
        self.assertEqual((Path(a["dir"]) / "value").read_text(), "2")
        self.assertEqual((Path(b["dir"]) / "value").read_text(), "3")

    def test_unborn_ambiguous_untracked_or_missing_path(self):
        with self.assertRaisesRegex(ValueError, "first commit"):
            self.open(2, "auto", wt.WORK)
        self.commit()
        empty = self.repo / "not tracked"
        empty.mkdir()
        with self.assertRaisesRegex(ValueError, "not in HEAD"):
            self.open(2, "auto", empty)
        self.assertFalse(wt.TREES.exists())
        task = self.open(2, "auto", wt.WORK)
        self.assertEqual(task["mode"], "task")
        self.assertEqual(self.open(3, "review", wt.WORK)["dir"], str(self.repo))
        wt.git(self.repo, "worktree", "remove", task["dir"])
        Path(task["dir"]).mkdir()
        with self.assertRaisesRegex(ValueError, "missing or replaced"):
            self.open(2, "resume", task["dir"])
        wt.git(wt.WORK, "init", "second")
        with self.assertRaisesRegex(ValueError, "Several"):
            self.open(4, "auto", wt.WORK)

    def test_non_git_and_missing_review_metadata(self):
        empty = wt.WORK / "empty"
        empty.mkdir()
        self.assertEqual(self.open(2, "auto", empty)["mode"], "shared")
        self.open(3, "review", empty)
        (wt.history("3") / ".piw-task.json").unlink()
        with self.assertRaisesRegex(ValueError, "Missing task metadata"):
            self.open(3, "resume", empty)

    def test_primary_checkout_cannot_be_taken_by_relocation_or_old_metadata(self):
        self.open(1, "resume", wt.WORK)
        with self.assertRaisesRegex(ValueError, "reserved for Pi 1"):
            self.open(2, "relocate", self.repo)
        self.repo.rename(wt.ROOT / "unused")
        self.open(1, "resume", wt.WORK)
        self.open(2, "auto", wt.WORK)
        wt.git(wt.WORK, "init", "-b", "main")
        self.open(1, "resume", wt.WORK)
        self.assertIn("gitdir", wt.read("1"))
        for mode in ("relocate", "resume"):
            with self.assertRaisesRegex(ValueError, "reserved for Pi 1"):
                self.open(2, mode, wt.WORK)
        self.assertEqual(self.open(3, "review", wt.WORK)["mode"], "review")

    def test_summary_detects_clone_after_attach_without_rewriting_session(self):
        self.commit()
        source = wt.ROOT / "source"
        self.repo.rename(source)
        self.open(1, "resume", wt.WORK)
        wt.main("claim", "1", "ticket:12")
        prior = wt.read("1")
        self.assertEqual(wt.main("summary", "1")["1"]["mode"], "shared")
        wt.git(wt.WORK, "clone", "--quiet", str(source), ".")
        self.assertEqual(wt.main("summary", "1")["1"]["mode"], "checkout")
        self.open(2, "auto", wt.WORK)
        self.open(3, "review", wt.WORK)
        summary = wt.main("summary", "1")
        self.assertEqual([summary[n]["mode"] for n in ("1", "2", "3")], ["checkout", "task", "review"])
        self.assertEqual(summary["1"]["claims"], ["ticket:12"])
        self.assertEqual(wt.read("1"), prior)

    def test_session_status_is_live_and_missing_checkout_does_not_hide_other_writers(self):
        source = self.commit()
        (source / "value").write_text("first")
        self.open(1, "resume", wt.WORK)
        writer = Path(self.open(2, "auto", self.repo)["dir"])
        self.open(3, "review", self.repo)
        (writer / "new-file").write_text("untracked")
        result = wt.main("summary", "1")
        self.assertEqual((result["2"]["branch"], result["2"]["changes"]), ("piw/pi-2", "dirty"))
        self.assertEqual((result["3"]["branch"], result["3"]["changes"]), ("main", "clean"))
        wt.git(self.repo, "switch", "--detach")
        wt.git(self.repo, "worktree", "remove", "--force", str(writer))
        result = wt.main("summary", "1")
        self.assertEqual(result["2"]["changes"], "unavailable")
        self.assertTrue(result["3"]["branch"].startswith("detached "))
        self.assertEqual(result["1"]["changes"], "no Git")

    def test_summary_preserves_shared_warning_when_two_writers_predate_git(self):
        self.repo.rename(wt.ROOT / "source")
        self.open(1, "resume", wt.WORK)
        self.open(2, "auto", wt.WORK)
        wt.git(wt.WORK, "init", "-b", "main")
        summary = wt.main("summary", "1")
        self.assertEqual([summary[n]["mode"] for n in ("1", "2")], ["shared", "shared"])

    def test_session_summary_separates_claims_and_interrupted_work(self):
        self.open(1, "resume", wt.WORK)
        wt.main("claim", "1", "spec:refunds")
        journal = wt.history("1") / ".piw-recovery"
        journal.mkdir()
        (journal / "worker-0000000000000000.json").write_text('{"kind":"worker","state":"failed"}')
        summary = wt.main("summary", "1")["1"]
        self.assertEqual(summary["unfinished"], 1)
        self.assertEqual(summary["claims"], ["spec:refunds"])

    def test_reserved_branch_is_never_overwritten(self):
        self.commit()
        wt.git(self.repo, "branch", "piw/pi-2")
        data = self.open(2, "auto", self.repo)
        self.assertRegex(wt.git(data["dir"], "branch", "--show-current"), r"^piw/pi-2-[a-f0-9]{8}$")
        self.assertEqual(wt.git(self.repo, "rev-parse", "piw/pi-2"), wt.git(self.repo, "rev-parse", "main"))

    def test_manual_tree_adopted_once(self):
        self.commit()
        manual = wt.WORK / "manual"
        wt.git(self.repo, "worktree", "add", "-b", "custom", str(manual), "HEAD")
        self.assertEqual(self.open(2, "auto", manual)["dir"], str(manual))
        self.assertNotEqual(self.open(3, "auto", manual)["dir"], str(manual))
        self.assertEqual(self.open(4, "review", manual)["dir"], str(manual))

    def test_ticket_conflict_survives_resume_and_archive_releases(self):
        self.commit()
        for n in (2, 3):
            self.open(n, "auto", self.repo)
        self.open(4, "review", self.repo)

        def attempt(n):
            try:
                wt.main("claim", n, "ticket:42")
                return n
            except ValueError:
                return None
        with ThreadPoolExecutor(2) as pool:
            winners = [n for n in pool.map(attempt, ["2", "3"]) if n]
        self.assertEqual(len(winners), 1)
        owner = winners[0]
        other = "3" if owner == "2" else "2"
        self.open(owner, "resume", wt.read(owner)["dir"])
        wt.main("claim", owner, "ADR:0007")
        wt.main("claim", owner, "spec:refunds")
        with self.assertRaises(ValueError):
            wt.main("release", other, "ticket:42")
        with self.assertRaises(ValueError):
            wt.main("claim", other, "adr:7")
        with self.assertRaises(ValueError):
            wt.main("claim", "4", "spec:test")
        wt.main("archive", owner)
        self.assertEqual(wt.main("list", other), {})
        self.assertEqual(attempt(other), other)


if __name__ == "__main__":
    unittest.main()
