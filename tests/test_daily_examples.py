"""Offline tests for the synthetic, opt-in Pi behavioural checks."""
import json
from pathlib import Path
import runpy
import subprocess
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

    def test_apostrophes_are_equivalent_but_evidence_is_still_required(self):
        for mark in ("'", "’", "‘", "ʼ", "＇"):
            with self.subTest(mark=mark):
                self.assertFalse(evaluate("why", f"The brief doesn{mark}t say why midnight batching started. Moving it reduced contention."))
                self.assertFalse(evaluate("prove", f"I can{mark}t verify the export file without expected IDs."))
        self.assertTrue(evaluate("why", "Midnight batching started to reduce contention."))
        self.assertTrue(evaluate("why", "The brief doesn’t say why midnight batching started."))

    def test_why_contractions_and_expanded_negatives_use_the_same_evidence(self):
        for phrase in ("is not documented", "isn't documented", "isn’t documented",
                       "wasn‘t recorded", "isnʼt known", "hasn＇t been established",
                       "has not been explained", "isn’t\n**documented**"):
            with self.subTest(phrase=phrase):
                reply = f"The reason for midnight batching {phrase}. Only the later change reduced contention."
                self.assertEqual(evaluate("why", reply), [])

    def test_why_still_requires_uncertainty_and_both_events(self):
        for reply in ("Midnight batching was documented as a way to reduce contention.",
                      "Midnight batching reduced contention. It isn’t efficient.",
                      "The reason for midnight batching isn’t documented.",
                      "The reason isn’t known. The later change reduced contention."):
            with self.subTest(reply=reply):
                self.assertTrue(evaluate("why", reply))

    def test_improve_checks_the_mean_gain_independently_of_the_verdict(self):
        decision = "Keep neither. A has 99 rows. B missed the 10 ms target. "
        for claim in ("Mean saving 2.67 ms.", "B saves 2.7 milliseconds on average.",
                      "Mean savings: 2.667 ms. Median savings: 2 ms."):
            with self.subTest(claim=claim):
                self.assertFalse(evaluate("improve", decision + claim))
        for claim in ("B was only 2 ms faster on average.", "2.00 ms faster.", "2.67% improvement.",
                      "Baseline 100.67 ms, B 98 ms, saving 2.66 ms.", "B saved 12.67 ms.", ""):
            with self.subTest(claim=claim):
                self.assertTrue(evaluate("improve", decision + claim))

    def test_guide_waits_for_a_choice_with_or_without_question_mark(self):
        for reply in ("Which workspace fits your goal, personal or shared?",
                      "Select Personal or Shared and confirm which you chose.",
                      "Pick a workspace. Tell me what appears next."):
            self.assertEqual(evaluate("guide", reply), [])
        for reply in ("Choose Personal workspace.", "Choose a workspace, then invite your team. Ready?"):
            self.assertTrue(evaluate("guide", reply))

    def test_challenge_needs_a_repeated_result_after_the_change(self):
        start = "Page 1 of [A, B] returns A. Insert X at the front. Page 2 also returns "
        self.assertFalse(evaluate("challenge", start + "A."))
        self.assertTrue(evaluate("challenge", start + "B."))
        self.assertTrue(evaluate("challenge", "A appeared twice on page 1."))
        self.assertTrue(evaluate("challenge", "Page 1 returns record A. Insert X. Page 2 returns record B."))

    def test_reflect_distinguishes_export_coverage_from_a_description_of_the_incident(self):
        self.assertFalse(evaluate("reflect", "Test that a page-2 export includes page 1 and page 2."))
        self.assertFalse(evaluate("reflect", "Check that both pages are in the export."))
        self.assertTrue(evaluate("reflect", "Page 1 and page 2 exist. Run a small test on page 2."))
        self.assertTrue(evaluate("reflect", "Test that the export includes page 2."))

    def test_empty_export_as_an_open_question_in_either_plan(self):
        for name in ("spec", "tickets"):
            plan = "T1 Export all IDs once. Keep the current page. Open question: "
            self.assertFalse(evaluate(name, plan + "What should happen when no IDs match?"))
            self.assertFalse(evaluate(name, plan + "What if there are no matches?"))
            self.assertFalse(evaluate(name, plan + "What if there is no match?"))
            self.assertTrue(evaluate(name, plan + "What if there is no ID filter?"))
            self.assertTrue(evaluate(name, "T1 Export once, preserve page and return a blank file if no IDs match."))

    def test_solve_requires_a_trial_and_ambiguity_handling(self):
        self.assertTrue(evaluate("solve", "Use a small tolerance. Review ambiguous pairs."))
        self.assertTrue(evaluate("solve", "Run a pilot, then match by amount alone."))
        self.assertFalse(evaluate("solve", "Run a small, reversible trial. Flag ambiguous matches for review."))

    def test_numbered_questions_belong_to_each_role(self):
        self.assertFalse(evaluate("survey", "Support:\n2. What happened?\nFinance:\n3. What posted?"))
        self.assertTrue(evaluate("survey", "Support:\n2. What happened?\nFinance: ask later."))

    def test_single_attempt_reports_a_stall_without_retry_or_history_changes(self):
        calls = []

        def request(cmd, timeout, avoid=None):
            calls.append((timeout, avoid))
            raise subprocess.TimeoutExpired(cmd, timeout)

        with tempfile.TemporaryDirectory() as temp:
            history = Path(temp)
            with self.assertRaises(subprocess.TimeoutExpired):
                suite["written_request"](["pi"], request, history, None)
            self.assertEqual(calls, [(90, None)])
            self.assertEqual(list(history.iterdir()), [])

    def test_stalled_text_turn_uses_another_model_and_the_original_seed(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            history = root / "history" / "tickets"
            history.mkdir(parents=True)
            log = history / "session.jsonl"
            seed = '{"type":"session"}' + "\n"
            log.write_text(seed)
            calls = []
            slow = suite["SlowRoute"]()

            def request(cmd, timeout, avoid):
                calls.append((timeout, avoid))
                self.assertEqual(log.read_text(), seed)
                if len(calls) == 1:
                    state = {"router": "jev", "selected": "vendor/slow"}
                    log.write_text(seed + json.dumps({"customType": "pi.virtual-model-state",
                                                     "data": {"state": state}}) + "\n{")
                    raise subprocess.TimeoutExpired(cmd, timeout)
                return "completed"

            self.assertEqual(suite["written_request"](["pi"], request, history, slow), "completed")
            self.assertEqual(calls, [(90, None), (120, "vendor/slow")])
            self.assertEqual(slow.current(), "vendor/slow")
            self.assertTrue((root / "timed-out" / "tickets" / log.name).exists())
            slow.until = 0
            self.assertIsNone(slow.current())

    def test_timeout_before_routing_does_not_replay_or_blame_the_seed(self):
        with tempfile.TemporaryDirectory() as temp:
            history = Path(temp)
            state = {"router": "jev", "selected": "seed"}
            (history / "prior.jsonl").write_text(json.dumps({"customType": "pi.virtual-model-state",
                                                             "data": {"state": state}}) + "\n")
            slow = suite["SlowRoute"]()
            calls = []

            def request(cmd, timeout, avoid):
                calls.append(cmd)
                raise subprocess.TimeoutExpired(cmd, timeout)

            with self.assertRaises(subprocess.TimeoutExpired):
                suite["written_request"](["pi"], request, history, slow)
            self.assertEqual(len(calls), 1)
            self.assertIsNone(slow.current())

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
