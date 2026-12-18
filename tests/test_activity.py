"""The Windows activity view must never echo user or agent content."""
from pathlib import Path
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "guest"))
import activity

PREFIX = "/root/.pi/agent/skills/daily-skills/"


def message(role, **fields):
    return {"type": "message", "message": {"role": role, **fields}}


def call(tool, ident, path):
    return {"type": "toolCall", "id": ident, "name": tool,
            "arguments": {"path": path, "command": "private-command"}}


class Activity(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.source = self.folder / "latest.jsonl"

    def write(self, *rows):
        with self.source.open("a") as stream:
            for row in rows:
                print(json.dumps(row), file=stream)

    def read(self):
        return activity.report(self.folder, "2")

    def test_expanded_and_opened_are_independent(self):
        self.write(message("user", content="private-request mentioning tdd"),
                   message("assistant", content=[
                       call("read", "ok", PREFIX+"build/SKILL.md"),
                       call("read", "failed", PREFIX+"team/SKILL.md"),
                       call("read", "other", "/work/private/SKILL.md"),
                       call("read", "pending", PREFIX+"spec/SKILL.md"),
                       call("bash", "command", PREFIX+"tdd/SKILL.md")]),
                   message("toolResult", toolName="read", toolCallId="failed", isError=True),
                   message("toolResult", toolName="read", toolCallId="other", isError=False),
                   message("toolResult", toolName="read", toolCallId="ok", isError=False, content="private-result"),
                   message("user", content=[{"type":"text","text":'<skill name="review" location="'+PREFIX+
                           'review/SKILL.md">private-body</skill>\n\nprivate-brief'}]))
        before = self.source.read_bytes()
        text = self.read()
        self.assertEqual(self.source.read_bytes(), before)
        self.assertIn("expanded: review", text)
        self.assertIn("opened with read: build", text)
        self.assertNotIn("private", text)
        self.assertNotIn("team", text)
        self.assertNotIn("tdd", text)
        self.assertNotIn("spec", text)

    def test_tintin_worker_lifecycle_and_latest_history(self):
        self.assertIn("No saved", self.read())
        self.write(message("user",content="private"),
                   message("assistant", content=[call("Agent","1","private"), call("Agent","2","private")]))
        for status in ("running", "completed"):
            self.write({"type":"custom","customType":"subagents:record",
                        "data":{"type":"piw-reviewer","id":"42","status":status,"result":"private"}})
        old = self.folder / "old.jsonl"
        old.write_text("{}")
        os.utime(old, (0,0))
        (self.folder / "shortcut.jsonl").symlink_to(old)
        with self.source.open("a") as stream:
            stream.write('{"incomplete":')
        text = self.read()
        self.assertIn("Agent calls: 2 | Recorded workers: 1 piw-reviewer completed", text)
        self.assertIn("Skipped 1", text)
        self.assertNotIn("private", text)

    def test_completed_reviewer_counts_do_not_prove_overlap(self):
        def record(ident, start, end, role="piw-reviewer"):
            return {"type": "custom", "customType": "subagents:record",
                    "data": {"id": ident, "type": role, "status": "completed",
                             "startedAt": start, "completedAt": end, "result": "private"}}

        self.write(message("user"), record("b", 150, 180), record("b", 150, 180),
                   record("writer", 100, 200, "piw-implementer"))
        self.assertNotIn("Reviewer timing", self.read())
        self.write(record("a", 100, 200))
        self.assertIn("Reviewer timing: overlapping", self.read())
        self.write(message("user"), record("c", 100, 150), record("d", 150, 250))
        self.assertIn("Reviewer timing: sequential", self.read())
        for index, bad in enumerate(("private", None, True, 350, 400)):
            self.write(message("user"), record(f"e{index}", 100, 200),
                       record(f"f{index}", bad, 350))
            latest = self.read().split("Earlier request")[0]
            self.assertIn("Reviewer timing: unknown", latest)
            self.assertNotIn("private", latest)

    def test_late_reviews_stay_with_the_request_that_launched_them(self):
        def record(ident, status):
            return {"customType": "subagents:record",
                    "data": {"type": "piw-reviewer", "id": ident, "status": status,
                             "startedAt": 100, "completedAt": 200}}

        self.write(message("user"), message("assistant", content=[
            call("Agent", "a", "private"), call("Agent", "b", "private")]))
        for ident in ("a", "b"):
            self.write(message("toolResult", toolName="Agent",
                               details={"status": "background", "agentId": ident}),
                       record(ident, "running"))
        for _ in range(4):
            self.write(message("user"))
        self.write(record("a", "completed"))
        self.assertIn("1 piw-reviewer completed, 1 piw-reviewer running",
                      self.read().split("Earlier request (-4)")[1])
        self.write(message("user"), record("b", "completed"), record("a", "completed"))
        text = self.read()
        self.assertNotIn("piw-reviewer", text)
        self.assertNotIn("Reviewer timing", text)
        self.assertEqual(text.count("Recorded workers: none"), 5)

    def test_resumed_reviewers_keep_each_requests_timing(self):
        def record(ident, start, end=None):
            return {"customType": "subagents:record",
                    "data": {"id": ident, "type": "piw-reviewer",
                             "status": "running" if end is None else "completed",
                             "startedAt": start, "completedAt": end}}

        def dispatch(ident):
            return message("toolResult", toolName="Agent",
                           details={"status": "background", "agentId": ident})

        self.write(message("user"), dispatch("a"), dispatch("b"),
                   record("a", 100, 200), record("b", 150, 250),
                   message("user"), record("a", 300), dispatch("a"),
                   record("a", 300, 350), dispatch("b"), message("user"),
                   record("b", 350, 400), record("b", 150, 250))
        latest, resumed, original = self.read().split("Earlier request")
        self.assertIn("Recorded workers: none", latest)
        self.assertIn("Reviewer timing: sequential", resumed)
        self.assertIn("Reviewer timing: overlapping", original)

        for _ in range(5):
            self.write(message("user"))
        self.write(record("a", 500), record("b", 510), dispatch("a"), dispatch("b"),
                   record("a", 500, 550), record("b", 510, 600))
        latest = self.read().split("Earlier request")[0]
        self.assertIn("2 piw-reviewer completed", latest)
        self.assertIn("Reviewer timing: overlapping", latest)

    def test_background_dispatch_can_precede_the_first_worker_record(self):
        self.write(message("user"), message("assistant", content=[call("Agent", "a", "private")]),
                   message("toolResult", toolName="Agent", isError=False,
                           details={"status": "background", "agentId": "private-id"}),
                   message("user"),
                   {"customType": "subagents:record",
                    "data": {"id": "private-id", "type": "piw-reviewer", "status": "completed"}})
        text = self.read()
        self.assertIn("Agent calls: 1 | Recorded workers: 1 piw-reviewer completed", text)
        self.assertIn("Agent calls: 0 | Recorded workers: none", text)
        self.assertNotIn("private", text)

    def test_limits_history_and_rejects_control_sequences(self):
        self.write(message("user",content="first"),
                   message("assistant",content=[call("Agent","1","")]))
        for n in range(5):
            self.write(message("user",content="secret"),
                       message("assistant", content=[call("\x1b[32m",str(n),"secret")]))
        text = self.read()
        self.assertEqual(text.count("Agent calls: 0"),5)
        self.assertNotIn("\x1b", text)
        self.assertNotIn("secret", text)
