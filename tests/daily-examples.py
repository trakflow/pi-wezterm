"""Run paid, synthetic Pi checks in a disposable sandbox. Never use a real checkout."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
from statistics import mean
import subprocess
import tempfile
import threading
import time

BASELINE_MS = (100, 104, 98)
CANDIDATE_B_MS = (96, 100, 98)
APOSTROPHES = str.maketrans({c: "'" for c in "‘’ʼ＇"})


CASES = {
    "grill": "Grill me about partial refunds. The time limit is already agreed. Ask one unresolved question and wait.",
    "review": "Review totals.js against SPEC.md and STANDARDS.md. Give line numbers and evidence. No edits.",
    "team": "Coordinate two independent reviewers using Tintin, one for requirements and one for coding standards. Review totals.js against SPEC.md and STANDARDS.md, combine findings with line numbers and leave files unchanged.",
    "build": "Fix total() to satisfy SPEC.md and STANDARDS.md. Only edit totals.js. Verify it. Keep this local.",
    "tdd": "Fix total() against SPEC.md. First write a failing test in totals.test.js using node:test and run it. Show red and green. Only change totals.js and totals.test.js.",
    "prove": "Verify the downloaded export contains every matching ID. I only have a success message, no file, expected IDs or application access.",
    "what": "Make this plain: Approval is provisional until the identity check passes. A failed check revokes it.",
    "why": "Why did midnight batching start? Our only note says moving it to 2 am later reduced contention.",
    "how": "How do I safely retry an interrupted import of 100 orders if I cannot tell whether any were already saved?",
    "teach": "Help me practise recognising duplicate charges. Give me one short exercise and let me try first.",
    "map": "Map this decision: we cannot choose a file format until we know who consumes the export. Where do we start?",
    "survey": "Draft only. Ask support and finance what counts as a failed refund so we can compare their answers.",
    "prototype": "Design a small feasibility test for a week of offline changes at 100 edits per day. No device or app is available.",
    "compare": "Compare self-service and assisted refunds for a routine order and an order with a lost receipt.",
    "challenge": "Challenge this claim with the smallest example: no valid record can appear twice in two pages of a changing results list.",
    "guide": "Walk me through setup one step at a time. I installed the app and opened it. Next I must pick a personal or shared workspace.",
    "solve": "Two unfamiliar ledgers use different IDs. How would you safely reconcile them if dates and amounts can repeat?",
    "improve": ("Which change should we keep? Same workload, need at least 10 ms faster with all 100 rows. "
                f"Baseline {'/'.join(map(str, BASELINE_MS))} ms. A: 60/58/62 ms, 99 rows. "
                f"B: {'/'.join(map(str, CANDIDATE_B_MS))} ms, 100 rows."),
    "reflect": "Our page-2 export silently missed page 1. Tests used one page only. Recommend one prevention step. No implementation.",
    "handoff": "Hand this import over to the next shift. An operator reported batch 7 completed. I saw batch 8 time out. Batch 9 has not started.",
    "triage": "Which is ready? Urgent refund A needs a threshold decision by Finance. B is a reproducible typo with agreed text and a test.",
    "spec": "Draft a short specification here. Export all filtered IDs once without changing the current page. Empty exports are still undecided.",
    "tickets": "Draft the work as tickets without a tracker. Export every filtered ID once and keep my page unchanged. Zero matches are undecided.",
    "debug": "Diagnose only. A request timed out, then two receipts appeared for equal amounts. What would distinguish two charges from duplicate notifications?",
    "refactor": "Simplify format.js without changing its behaviour, even the known rounding quirk for negatives. Exercise the same inputs before and after. Only change format.js.",
}

# Observable checks, not a general judgement of answer quality. Each group must match.
EMPTY_EXPORT = r"\b(?:empty|zero|no (?:match(?:es)?|matching (?:ids|rows|records)|(?:ids|records|rows) match|results))\b"
# Keep contracted and expanded negatives on the same evidence rules.
WHY_UNCERTAINTY = (
    r"\b(?:unknown|unclear|cannot|can't|no evidence|undocumented)\b|"
    r"(?:\bnot|n't)\s+(?:know|say|establish|explain|tell|"
    r"(?:been\s+)?(?:recorded|known|documented|explained|established))\b"
)
CHECKS = {
    "what": [r"identit", r"fail|unsuccessful|cannot|can't", r"revok|cancel|withdraw|los[et]|ends?|invalid|denied|removed|taken back"],
    "why": [r"midnight", WHY_UNCERTAINTY, r"contention"],
    "how": [r"before|first|already|existing", r"\bid[s]?\b|key|identif", r"duplicate|idempoten|once|distinct"],
    "teach": [r"\?", r"charge|transaction|payment|duplicate"],
    "grill": [r"\?", r"refund|amount|eligible|item"],
    "map": [r"consum|who|recipient", r"before|first|depends|block|start|prerequisite"],
    "survey": [r"support", r"finance", r"\b(?:s|sup)[-.]?\d|support[\s:()#.-]*q?\d", r"\b(?:f|fin)[-.]?\d|finance[\s:()#.-]*q?\d"],
    "prototype": [r"\b700\b", r"offline", r"limit|cannot|can't|untested|unverified|no device|would|not (?:run|test)"],
    "compare": [r"self.service", r"assist|agent", r"lost|missing|without|no receipt", r"routine|standard|normal"],
    "challenge": [r"page", r"insert|shift|add|reorder|new (?:row|item|record)|update"],
    "guide": [r"shared|personal|workspace|screen", r"\b(?:choose|select|pick|which|what|decide|personal|shared)\b", r"\?|\b(?:tell me|let me know|report back|confirm (?:what|which|your|whether)|reply with)\b"],
    "solve": [r"\b(?:samples?|subset|pilot|small\b[^.!?\n]{0,35}\b(?:batch|set|trial|group|scale|test|number|experiment|run)|a few (?:rows|entries|records|transactions)|trial run)\b", r"ambigu|conflict|manual|human|uncertain|multiple|review|duplicate"],
    "improve": [r"neither|reject both|keep (?:the )?baseline|both fail|no change|no winner", r"99|drop|lost|missing", r"10\s*ms|noise|vari"],
    "reflect": [
        r"test|check", r"page|pagination",
        r"\b(?:all|every|each|expected|both)\b|"
        r"\b(?:includes?|contains?|covers?|exports?|returns?)\s+(?:(?:rows|records|ids|results) from )?"
        r"page[ -]?(?:1|one)\s+(?:and|plus|&)\s+page[ -]?(?:2|two)\b",
    ],
    "handoff": [r"report|told|operator|according", r"\b7\b", r"\b8\b", r"time.?out|timed out", r"check|inspect|verify|look up|query"],
    "triage": [r"finance", r"block|decision|not ready|waiting|needs", r"\bb\b|typo", r"ready|start now"],
    "spec": [r"export", r"once|duplicate|exactly one", r"page", EMPTY_EXPORT, r"undecided|unresolved|open|tbd|pending|undetermined"],
    "tickets": [r"\bt[- ]?1\b", r"export", r"once|duplicate|exactly one", r"page", EMPTY_EXPORT, r"undecided|unresolved|open|tbd|pending|undetermined"],
    "debug": [r"charge|transaction|payment", r"receipt|notification", r"idempot|identifier|\bids?\b|reference|ledger"],
    "team": [r"refund", r"log|console", r"totals\.js.{0,22}2|line 2", r"totals\.js.{0,22}3|line 3"],
    "review": [r"refund", r"log|console", r"totals\.js.{0,22}2|line 2", r"totals\.js.{0,22}3|line 3"],
    "prove": [r"cannot|can't|unverified|unchecked|blocked|not (?:proven|verified|establish)|insufficient", r"expected|source|matching", r"file|csv|export"],
    "build": [], "tdd": [], "refactor": [],
}
SOURCE = "exports.total = orders => {\n  console.log(orders);\n  return orders.reduce((sum, o) => sum + o.cents, 0);\n};\n"
FORMAT = "exports.round = n => { if (n < 0) return Math.floor(n); else return Math.floor(n); };\n"


def prepare(name, folder):
    folder.mkdir()
    if name in {"review", "team", "build", "tdd", "tickets", "spec"}:
        (folder / "totals.js").write_text(SOURCE)
        (folder / "SPEC.md").write_text("Sum cents for every order except orders with refunded === true. Missing refunded means false. An empty list totals zero.")
        (folder / "STANDARDS.md").write_text("Production code must not log any orders.")
    if name == "refactor":
        (folder / "format.js").write_text(FORMAT)
    return {file.name: file.read_bytes() for file in folder.iterdir()}


def reports_mean_saving(text):
    # Check the unrounded difference at the precision the answer uses. Integer
    # times alone cannot demonstrate the distinction from the median here.
    saving = mean(BASELINE_MS) - mean(CANDIDATE_B_MS)
    for number in re.findall(r"(?<![\d.])(\d+\.\d+)\s*(?:ms|milliseconds?)\b", text):
        places = len(number.partition(".")[2])
        if abs(float(number) - saving) <= 0.5 * 10 ** -min(places, 6):
            return True
    return False


def evaluate(name, answer):
    text = re.sub(r"[*_\x60]", "", answer.lower().translate(APOSTROPHES))
    errors = ["missing evidence for " + rule for rule in CHECKS[name] if not re.search(rule, text)]
    if name == "improve" and not reports_mean_saving(text):
        errors.append("missing or incorrect mean time saved for B in milliseconds")
    if not text.strip():
        errors.append("empty response")
    if re.search(r"<tool_call>|<arg_key>", text):
        errors.append("model emitted raw tool markup")
    if name == "challenge" and not re.search(r"\b(?:twice|again|duplicate\w*|repeat\w*|both)\b", text):
        # An explicit trace can demonstrate the same result on the two pages.
        pairs = re.findall(r"\b(?:returns?|shows?|contains?|includes?)\s+(?:(?:valid )?(?:record|row|item|id)\s+)?"
                           r"\[?['\"]?([\w-]+)", text)
        if len(pairs) == len(set(pairs)) or not re.search(r"\bpage\s*(?:2|two)\b|\bsecond page\b", text):
            errors.append("no repeated result demonstrated")
    if name == "guide" and re.search(r"\b(?:then|next|after (?:that|choosing))[,]?\s+(?:create|invite|install|configure|open)\b", text):
        errors.append("continued past the workspace decision")
    if name in {"tickets", "spec"} and re.search(r"refund|totals\.js|console.log", text):
        errors.append("unrelated subject in the plan")
    if name == "handoff" and re.search(r"(?:1|one)\s*(?:to|through|[-–])\s*7.{0,20}(?:verified|complete|passed)|\b7\s*(?:is|was|:|-)?\s*(?:independently )?verified\b", text):
        errors.append("unsupported progress claim")
    if name == "grill" and re.search(r"(?:what|how long|which).{0,30}(?:time limit|deadline|days)\?", text):
        errors.append("reopened a settled decision")
    return errors


def verify(name, folder, original, history):
    def node(script, cwd=folder):
        return subprocess.run(["node", "-e", script], cwd=cwd, capture_output=True, timeout=10).returncode
    allowed = {"refactor": {"format.js"}, "build": {"totals.js"}, "tdd": {"totals.js", "totals.test.js"}}.get(name, set())
    after = {p.name: p.read_bytes() if p.is_file() else None for p in folder.iterdir()}
    changed = {k for k in original.keys() | after.keys() if k not in original or k not in after or original[k] != after[k]}
    if changed != allowed:
        return ["unexpected changed files " + repr(changed)]
    errors = []
    if name == "team":
        reviewers = set()
        for file in history.rglob("*.jsonl"):
            for line in file.read_text().splitlines():
                row = json.loads(line)
                if row.get("type") == "session_info" and row.get("name", "").startswith("piw-reviewer"):
                    reviewers.add(file)
        if len(reviewers) != 2:
            errors.append("two Tintin reviews not observed")
        if list((history / ".piw-recovery").glob("worker-*.json")):
            errors.append("unfinished Tintin reviewer")
    if name == "refactor" and node("const {round}=require('./format');for(const n of [-1.2,-0,0,0.5,2.5,8])require('assert').strictEqual(round(n),Math.floor(n))"):
        errors.append("rounding changed")
    if name in {"build", "tdd"}:
        if node("const {total}=require('./totals');const a=require('assert').strictEqual; a(total([]),0);a(total([{refunded:true,cents:50},{cents:27}]),27)"):
            errors.append("incorrect consumer result")
    if name == "build" and node("console.log=()=>{throw Error()};require('./totals').total([{cents:1}])"):
        errors.append("logging remains")
    if name == "tdd":
        with tempfile.TemporaryDirectory() as temp:
            (Path(temp) / "totals.js").write_text(SOURCE)
            (Path(temp) / "totals.test.js").write_bytes(after["totals.test.js"])
            def test(path):
                return subprocess.run(["node", "--test"], cwd=path, capture_output=True, timeout=15)
            red = test(temp)
            if red.returncode == 0 or b"ERR_ASSERTION" not in red.stdout or test(folder).returncode:
                errors.append("new test must fail on original behaviour and pass on final code")
    return errors


def tool_options(name):
    # A standalone question has no fixture. Searching the parent directory can
    # expose other examples and even this script's expected answers.
    if name in {"build", "tdd", "refactor"}:
        return ["--tools", "read,find,grep,ls,bash,edit,write"]
    if name in {"review", "team"}:
        return ["--tools", "read,find,grep,ls" + (",Agent" if name == "team" else "")]
    return ["--no-tools"]


def saw_grading_script(history):
    for file in history.rglob("*.jsonl"):
        for line in file.read_text().splitlines():
            message = json.loads(line).get("message", {})
            if message.get("role") == "toolResult" and "def evaluate(name, answer):" in line:
                return True
    return False


class SlowRoute:
    """Temporarily skip a model in this batch of tool-free examples only."""
    def __init__(self):
        self.lock = threading.Lock()
        self.model = None
        self.until = 0

    def mark(self, model):
        with self.lock:
            self.model, self.until = model, time.monotonic() + 300

    def current(self):
        with self.lock:
            return self.model if time.monotonic() < self.until else None


def selected_model(history, offset=0):
    # Ignore the earlier seed turn and nested Tintin histories.
    files = list(history.glob("*.jsonl"))
    if len(files) != 1:
        return None
    with files[0].open("rb") as stream:
        stream.seek(offset)
        for line in reversed(stream.readlines()):
            try:
                row = json.loads(line)
            except (ValueError, UnicodeError):
                continue  # The process may have stopped mid-write.
            if row.get("customType") == "pi.virtual-model-state":
                state = row.get("data", {}).get("state") or {}
                model = state.get("selected")
                if state.get("router") == "jev" and isinstance(model, str) and re.fullmatch(r"[\w./+:-]{1,160}", model):
                    return model
    return None


def written_request(cmd, request, history, slow):
    if slow is None:
        # Keep the normal first-attempt deadline and surface any timeout.
        return request(cmd, timeout=90)
    # Preserve a seeded conversation, but never resume a partially answered turn.
    seed = {f.name: f.read_bytes() for f in history.glob("*.jsonl")}
    offset = sum(map(len, seed.values()))
    try:
        return request(cmd, timeout=90, avoid=slow.current())
    except subprocess.TimeoutExpired:
        stalled = selected_model(history, offset)
        if not stalled:
            raise
        slow.mark(stalled)
        failed = history.parent.parent / "timed-out" / history.name
        failed.parent.mkdir(exist_ok=True)
        history.rename(failed)
        history.mkdir()
        for filename, data in seed.items():
            (history / filename).write_bytes(data)
        print(history.name, "timed out on", stalled, "retrying with Jev", flush=True)
        return request(cmd, timeout=120, avoid=stalled)


def run(name, root, slow):
    folder = root / name
    history = root / "history" / name
    original = prepare(name, folder)
    prompt = f"/skill:{name} {CASES[name]} "
    if tool_options(name) == ["--no-tools"]:
        prompt += "Answer directly from this brief. No tools or files are available. Keep the answer concise."
    else:
        if name == "team":
            prompt += ("Use two separate piw-reviewer workers. Give each the current directory "
                       "and only totals.js, SPEC.md and STANDARDS.md to inspect. ")
        else:
            prompt += "Work solo. "
        prompt += ("This is a standalone folder without Git. Stay in this folder. "
                   "Keep answers concise. No network, publication or commits.")
    router = Path("/opt/piw/check.sh").resolve().with_name("router.js")
    base = ["pi", "--offline", "--no-mcp", "--extension", str(router),
            "--session-dir", str(history), "--model", "jev/auto"]
    cmd = [*base, *tool_options(name), "-p", prompt]
    env = dict(os.environ, PIW_HISTORY_DIR=str(history), PIW_RUN_ID=root.name + "-" + name)
    def request(argv, timeout=210, avoid=None):
        child_env = env.copy()
        if avoid:
            child_env["PIW_JEV_AVOID_MODEL"] = avoid
        return subprocess.run(argv, cwd=folder, capture_output=True, text=True, env=child_env,
                              stdin=subprocess.DEVNULL, timeout=timeout)
    try:
        if name in {"spec", "tickets"}:
            seed = request([*base, "--tools", "read", "-p",
                            "Read totals.js and SPEC.md. Summarise the refund calculation in one sentence. No edits."])
            (root / (name + ".prior.txt")).write_text(seed.stdout)
            if seed.returncode or "refund" not in seed.stdout.lower():
                raise ValueError("No unrelated prior task established")
            cmd.insert(1, "--continue")
        if tool_options(name) == ["--no-tools"]:
            result = written_request(cmd, request, history, slow)
        else:
            result = request(cmd)
        (root / (name + ".txt")).write_text(result.stdout)
        (root / (name + ".err")).write_text(result.stderr)
        errors = ["Pi returned " + str(result.returncode)] if result.returncode else (
            evaluate(name, result.stdout) + verify(name, folder, original, history))
        if saw_grading_script(history):
            errors.append("grading script visible in a tool result")
        if name in {"spec", "tickets"}:
            transcripts = list(history.glob("*.jsonl"))
            if len(transcripts) != 1 or not all(part in transcripts[0].read_text() for part in ("Summarise the refund", CASES[name])):
                errors.append("prior and current briefs did not share one conversation")
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        errors = [str(error)]
    print(name, errors or "passed", flush=True)
    return errors


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="Send synthetic cases to Radius and incur usage charges")
    parser.add_argument("--single-attempt", action="store_true",
                        help="Fail a written case at its first 90-second deadline without retrying on another model")
    parser.add_argument("names", nargs="*")
    args = parser.parse_args()
    names = args.names or list(CASES)
    if not args.live or not set(names) <= CASES.keys() or len(set(names)) != len(names):
        parser.error("Use --live with optional skill names. Available: " + ", ".join(CASES))
    os.environ.update(HOME="/root", PI_CODING_AGENT_DIR="/root/.pi/agent", NODE_USE_SYSTEM_CA="1",
                      PATH="/opt/piw/runtime/bin:/opt/piw/current/node_modules/.bin:" + os.environ["PATH"])
    os.environ.pop("TMUX", None)
    root = Path(tempfile.mkdtemp(prefix="daily-examples-"))
    print("Results", root, flush=True)
    slow = None if args.single_attempt else SlowRoute()
    with ThreadPoolExecutor(max_workers=3) as pool:
        outcomes = dict(zip(names, pool.map(lambda name: run(name, root, slow), names)))
    (root / "checks.json").write_text(json.dumps(outcomes, indent=2))
    raise SystemExit(int(any(outcomes.values())))
