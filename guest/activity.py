"""Summarise observed Pi actions without printing prompts, tool arguments or results."""
from collections import Counter, deque
import json
from pathlib import Path
import re
import sys

from worktrees import history

ROOT = r"(?:~|/root)/\.pi/agent/skills/daily-skills/"
SKILL = re.compile(ROOT + r"([a-z][a-z0-9-]{0,63})/SKILL\.md")
EXPANSION = re.compile(r'^<skill name="([a-z][a-z0-9-]{0,63})" location="' + ROOT + r'\1/SKILL\.md">')
TOOLS = {"read", "ls", "find", "grep", "bash", "edit", "write", "Agent", "codemode",
         "piw_diff", "piw_claim", "piw_integrate", "piw_recovery", "get_subagent_result", "web_search"}
STATES = {"running", "completed", "failed", "stopped", "error", "aborted", "queued"}


def requested(message):
    content = message.get("content", [])
    if isinstance(content, list):
        content = next((b.get("text") for b in content if isinstance(b, dict) and b.get("type") == "text"), "")
    if isinstance(content, str) and "</skill>" in content:
        match = EXPANSION.match(content)
        if match:
            return match[1]


def reviewer_timing(intervals):
    """Compare completed Tintin lifetimes, independent of record arrival order."""
    for start, end in intervals:
        if type(start) is not int or type(end) is not int or not 0 <= start < end:
            return "unknown"
    ordered = sorted(intervals)
    if any(start < previous_end for (_, previous_end), (start, _) in zip(ordered, ordered[1:])):
        return "overlapping"
    return "sequential"


def timeline(path):
    recent = deque(maxlen=5)
    # Tintin reuses an ID when a reviewer resumes. Keep the owner of each
    # run even after its turn leaves the deque, so replays stay on that turn.
    run_requests = {}
    active_requests = {}
    request_number = 0
    pending = {}
    current = None
    skipped = 0
    with path.open("rb") as stream:
        for line in stream:
            try:
                row = json.loads(line)
            except (ValueError, UnicodeError):
                skipped += 1
                continue
            if not isinstance(row, dict):
                continue
            if row.get("customType") == "subagents:record" and current:
                data = row.get("data")
                if not isinstance(data, dict) or not isinstance(data.get("id"), str):
                    continue
                worker_id = data["id"]
                start = data.get("startedAt")
                run = (worker_id, start if type(start) is int else None)
                # A background dispatch can arrive before or after the running
                # record. A queued worker may get a new start time on launch.
                origin = run_requests.setdefault(run, active_requests.get(worker_id, request_number))
                status = data.get("status")
                status = status if isinstance(status, str) and status in STATES else "unknown"
                if status in ("queued", "running"):
                    active_requests.setdefault(worker_id, origin)
                elif active_requests.get(worker_id) == origin:
                    del active_requests[worker_id]
                age = request_number - origin
                if age >= len(recent):
                    continue
                owner = recent[-1 - age]
                role = data.get("type")
                role = role if role in ("piw-implementer", "piw-reviewer") else "other worker"
                owner["workers"][worker_id] = role + " " + status
                if role == "piw-reviewer" and status == "completed":
                    owner["reviews"][worker_id] = (start, data.get("completedAt"))
                else:
                    owner["reviews"].pop(worker_id, None)
            if row.get("type") != "message" or not isinstance(row.get("message"), dict):
                continue
            message = row["message"]
            role = message.get("role")
            if role == "user":
                request_number += 1
                current = dict(expanded=requested(message), skills=[], workers={}, reviews={}, calls=Counter(), steps=[])
                recent.append(current)
                pending.clear()
            elif current and role == "assistant":
                content = message.get("content")
                for part in content if isinstance(content, list) else []:
                    if not isinstance(part, dict) or part.get("type") != "toolCall":
                        continue
                    name = part.get("name")
                    name = name if isinstance(name, str) and name in TOOLS else "other"
                    current["calls"][name] += 1
                    if len(current["steps"]) < 16:
                        current["steps"].append(name)
                    args = part.get("arguments")
                    if name == "read" and isinstance(args, dict) and isinstance(part.get("id"), str):
                        match = SKILL.fullmatch(str(args.get("path", "")))
                        if match:
                            pending[part["id"]] = match[1]
            elif current and role == "toolResult" and message.get("toolName") == "Agent":
                details = message.get("details")
                if isinstance(details, dict) and details.get("status") == "background" and not message.get("isError"):
                    worker_id = details.get("agentId")
                    if isinstance(worker_id, str) and worker_id:
                        active_requests.setdefault(worker_id, request_number)
            elif current and role == "toolResult" and message.get("toolName") == "read":
                call_id = message.get("toolCallId")
                skill = pending.pop(call_id, None) if isinstance(call_id, str) else None
                if skill and message.get("isError") is False and skill not in current["skills"]:
                    current["skills"].append(skill)
    return recent, skipped


def report(folder, number):
    if folder.is_symlink():
        raise ValueError("Expected a regular Pi history folder")
    files = [p for p in folder.glob("*.jsonl") if not p.is_symlink() and p.is_file()]
    if not files:
        return "No saved Pi conversation for this session."
    turns, skipped = timeline(max(files, key=lambda p: (p.stat().st_mtime_ns, p.name)))
    lines = [f"Pi {number} | Latest saved conversation | Recent requests in reverse order"]
    for index, turn in enumerate(reversed(turns)):
        lines.append("Latest request" if index == 0 else f"Earlier request (-{index})")
        lines.append("  Skill command expanded: " + (turn["expanded"] or "none"))
        lines.append("  Daily Skills opened with read: " + (", ".join(turn["skills"]) or "none observed"))
        workers = Counter(turn["workers"].values())
        summary = ", ".join(f"{count} {state}" for state, count in sorted(workers.items()))
        lines.append(f"  Tintin Agent calls: {turn['calls']['Agent']} | Recorded workers: " + (summary or "none"))
        if len(turn["reviews"]) >= 2:
            lines.append("  Reviewer timing: " + reviewer_timing(turn["reviews"].values()))
        steps = " > ".join(turn["steps"]) or "none"
        if sum(turn["calls"].values()) > len(turn["steps"]):
            steps += " > ..."
        lines.append("  Tool calls: " + steps)
    if skipped:
        lines.append(f"Skipped {skipped} unreadable or incomplete records.")
    lines.append("Parent calls only. File access alone cannot confirm the method was followed. Shell reads and worker tools are excluded.")
    return "\n".join(lines)


if __name__ == "__main__":
    try:
        print(report(history(sys.argv[1]), sys.argv[1]))
    except (OSError, ValueError):
        sys.exit("Could not read the saved Pi activity. Check piw sessions and retry.")
