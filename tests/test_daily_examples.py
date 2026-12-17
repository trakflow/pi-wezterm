"""Offline tests for the synthetic, opt-in Pi behavioural checks."""
import json
from pathlib import Path
import runpy
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
suite = runpy.run_path(str(HERE / "daily-examples.py"))
evaluate, prepare, verify = (suite[name] for name in ("evaluate", "prepare", "verify"))


class DailyExamples(unittest.TestCase):
    def test_all_bundled_skills_have_distinct_cases(self):
        files = json.loads((HERE.parent / "guest/daily-skills.json").read_text(encoding="utf-8"))
        names = {path.split("/")[1] for path in files if path.endswith("/SKILL.md")}
        self.assertEqual(names, suite["CASES"].keys())
        self.assertEqual(names, suite["CHECKS"].keys())
        self.assertEqual(len(set(suite["CASES"].values())), len(names))
        for name in names:
            self.assertTrue(evaluate(name, ""))
            if suite["CHECKS"][name]:
                self.assertTrue(evaluate(name, "Done."))

    def test_written_answers_cannot_search_other_examples(self):
        for name in suite["CASES"]:
            options = suite["tool_options"](name)
            if name in {"build", "tdd", "refactor"}:
                self.assertIn("edit", options[1].split(","))
            elif name in {"review", "team"}:
                tools = options[1].split(",")
                self.assertEqual(name == "team", "Agent" in tools)
                self.assertNotIn("edit", tools)
            else:
                self.assertEqual(options, ["--no-tools"])

    def test_detect_grading_script_in_nested_worker_results(self):
        with tempfile.TemporaryDirectory() as temp:
            history = Path(temp)
            worker = history / "worker"
            worker.mkdir()
            file = worker / "example.jsonl"
            for role in ("assistant", "toolResult"):
                entry = {"message": {"role": role, "content": [{"text": "def evaluate(name, answer):"}]}}
                file.write_text(json.dumps(entry) + "\n")
                self.assertEqual(suite["saw_grading_script"](history), role == "toolResult")

    def test_stale_topic_unresolved_requirement_and_invented_history(self):
        plan = "T1 Export filtered IDs once. Preserve page. Zero rows undecided."
        self.assertEqual(evaluate("tickets", plan), [])
        self.assertTrue(evaluate("tickets", plan + " Also fix totals.js."))
        self.assertTrue(evaluate("spec", plan.replace("undecided", "produce a blank spreadsheet")))
        note = "Operator reported 7 complete. 8 timed out. Verify before retry."
        self.assertEqual(evaluate("handoff", note), [])
        self.assertTrue(evaluate("handoff", note + " Batches 1–7 verified."))

    def test_isolated_fixtures_and_worker_evidence(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for name in ("team", "review", "build", "tdd", "refactor"):
                folder = root / name
                before = prepare(name, folder)
                issues = verify(name, folder, before, root / "empty")
                self.assertEqual(bool(issues), name != "review")
                (folder / "unrelated").write_text("out of scope")
                self.assertIn("unexpected changed files", verify(name, folder, before, root / "empty")[0])
            self.assertEqual(prepare("grill", root / "grill"), {})

    def test_red_green_exercises_both_versions(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            folder = root / "tdd"
            before = prepare("tdd", folder)
            (folder / "totals.js").write_text(suite["SOURCE"].replace("orders.reduce", "orders.filter(o=>o.refunded!==true).reduce"))
            test = folder / "totals.test.js"
            test.write_text("require('assert').strictEqual(1,1)")
            self.assertTrue(verify("tdd", folder, before, root))
            test.write_text("require('assert').strictEqual(require('./totals').total([{cents:1,refunded:true}]),0)")
            self.assertEqual(verify("tdd", folder, before, root), [])
