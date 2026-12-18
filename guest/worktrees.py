"""Session checkout allocation and cooperative task ownership, inside the guest."""
import base64
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

WORK = Path("/work")
TREES = Path("/piw-trees")
ROOT = Path("/root")
LOCK = Path("/opt/piw/tasks.lock")
ID = re.compile(r"[1-9][0-9]{0,7}")


def history(number):
    if not ID.fullmatch(number):
        raise ValueError("Invalid Pi session")
    return ROOT / ("piw-history" if number == "1" else "piw-history-" + number)


def read(number):
    path = history(number) / ".piw-task.json"
    return json.loads(path.read_text()) if path.exists() else {}


def save(number, data):
    folder = history(number)
    folder.mkdir(exist_ok=True)
    if folder.is_symlink():
        raise ValueError("Invalid Pi history folder")
    with tempfile.NamedTemporaryFile("w", dir=folder, delete=False) as tmp:
        json.dump(data, tmp)
        tmp.flush()
        os.fsync(tmp.fileno())
    os.replace(tmp.name, folder / ".piw-task.json")


def sessions():
    for path in ROOT.glob("piw-history*"):
        match = re.fullmatch(r"piw-history(?:-([1-9][0-9]{0,7}))?", path.name)
        if match:
            number = match[1] or "1"
            task = read(number)
            if task:
                yield number, task


def git(folder, *args, optional=False):
    cmd = ["git", "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false",
           "-C", str(folder), *args]
    result = subprocess.run(cmd, capture_output=True, timeout=90,
                            env={**os.environ, "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1"})
    if result.returncode:
        if optional:
            return ""
        raise ValueError("Git could not complete " + args[0] + ". Inspect git status and git worktree list in Bash.")
    return result.stdout.decode("utf-8").removesuffix("\n")


def repo(folder):
    if not any(os.path.lexists(p / ".git") for p in (folder, *folder.parents)):
        return None
    def path(option):
        return Path(git(folder, "rev-parse", "--path-format=absolute", option)).resolve(strict=True)
    return path("--show-toplevel"), path("--git-common-dir"), path("--git-dir")


def checked_path(raw):
    if not raw.startswith("/") or len(raw) > 4096 or re.search(r"[\x00-\x1f\x7f]", raw):
        raise ValueError("Expected an absolute sandbox directory")
    path = Path(raw).resolve(strict=True)
    if not path.is_dir():
        raise ValueError("Saved folder missing. Restore it or use piw relocate.")
    return path


def check_writer(number, info):
    top, common, gitdir = info
    if number != "1" and common == gitdir and top.is_relative_to(WORK):
        raise ValueError("Primary checkout reserved for Pi 1. Use a separate worktree or a review session.")
    for owner, task in sessions():
        if owner != number and task.get("mode") != "review" and task.get("gitdir") == str(gitdir):
            # Let Pi 1 recover even if an older launcher assigned a duplicate writer.
            if number == "1" and common == gitdir:
                continue
            raise ValueError("Checkout already assigned to Pi " + owner)


def prepare(number, mode, raw):
    folder = checked_path(raw)
    prior = read(number)
    if mode == "resume" and prior:
        if str(folder) != prior["dir"]:
            raise ValueError("The saved folder changed. Check piw sessions before relocating.")
        info = repo(folder)
        if prior.get("gitdir") and (not info or str(info[2]) != prior["gitdir"]):
            raise ValueError("The original worktree is missing or replaced. Restore or relocate the session.")
        if info and prior.get("mode") != "review":
            check_writer(number, info)
            if not prior.get("gitdir"):
                prior.update(gitdir=str(info[2]), mode="task" if info[0].is_relative_to(TREES) else "checkout")
                save(number, prior)
        return prior
    if mode in ("auto", "review") and prior:
        # Windows may have lost power after guest allocation but before saving the .dir file.
        if prior.get("request") == [mode, raw]:
            return prepare(number, "resume", prior["dir"])
        raise ValueError("Session already exists. Check the saved session records.")
    if mode not in ("auto", "review", "resume", "relocate"):
        raise ValueError("Invalid session mode")
    if mode == "resume" and number != "1":
        raise ValueError("Missing task metadata. Restore the saved history or use piw relocate.")
    task = {"dir": str(folder), "mode": "shared", "request": [mode, raw]}
    info = repo(folder)
    # The default Pi starts at /work. Never guess between multiple repositories.
    if mode in ("auto", "review") and not info and folder == WORK:
        candidates = [p for p in WORK.iterdir() if not p.is_symlink() and (p / ".git").exists()]
        if len(candidates) > 1:
            raise ValueError("Several repositories found. In Bash, cd into one and press Ctrl+Alt+N.")
        if candidates:
            folder = candidates[0]
            info = repo(folder)
            task["dir"] = str(folder)
    if mode == "review" or (mode == "relocate" and prior.get("mode") == "review"):
        task["mode"] = "review"
    elif info:
        top, common, gitdir = info
        # Reserve the primary checkout for Pi 1. A manually created linked
        # checkout can be adopted by its first writer without making a nested tree.
        owners = [n for n, peer in sessions() if n != number and peer.get("mode") != "review"
                  and peer.get("gitdir") == str(gitdir)]
        if mode == "auto" and (common == gitdir or owners or top.is_relative_to(TREES)):
            if not common.is_relative_to(WORK):
                raise ValueError("This repository is outside /work. Use a checkout under /work for managed tasks.")
            commit = git(folder, "rev-parse", "--verify", "HEAD^{commit}", optional=True)
            if not commit:
                raise ValueError("Make the first commit before starting a second writer, or choose Review current files.")
            sub = folder.relative_to(top)
            if sub.parts and git(top, "cat-file", "-t", commit + ":" + str(sub), optional=True) != "tree":
                raise ValueError("This subfolder is not in HEAD. Start from the repository root or choose Review current files.")
            dirty = bool(git(top, "status", "--porcelain", "--untracked-files=normal"))
            TREES.mkdir(mode=0o700, exist_ok=True)
            if TREES.is_symlink():
                raise ValueError("Refusing a linked task directory")
            target = TREES / ("pi-" + number)
            branch = "piw/pi-" + number
            if os.path.lexists(target):
                raise ValueError("Task folder already exists. Inspect git worktree list. Nothing was overwritten.")
            if git(top, "show-ref", "--verify", "--hash", "refs/heads/" + branch, optional=True):
                branch += "-" + os.urandom(4).hex()
            git(top, "worktree", "add", "--quiet", "-b", branch, str(target), commit)
            folder = checked_path(str(target / sub))
            if not folder.is_relative_to(target):
                raise ValueError("Invalid worktree subfolder")
            info = repo(folder)
            task.update(dir=str(folder), base=commit, dirty=dirty, origin=str(top))
        task["mode"] = "task" if info[0].is_relative_to(TREES) else "checkout"
        check_writer(number, info)
    if info:
        task["gitdir"] = str(info[2])
    if mode == "relocate":
        task["claims"] = prior.get("claims", [])
    save(number, task)
    return task


def claim(number, action, key=""):
    task = read(number)
    if not task:
        raise ValueError("Unknown Pi session")
    if action == "archive":
        task.pop("claims", None)
        save(number, task)
        return {}
    if action != "list":
        if task["mode"] == "review":
            raise ValueError("Review sessions cannot own tasks")
        key = key.strip().lower()
        if not re.fullmatch(r"(ticket|spec|adr):[a-z0-9][a-z0-9._/#-]{0,119}", key):
            raise ValueError("Use a stable name such as ticket:42, spec:refunds or adr:17")
        kind, value = key.split(":", 1)
        if kind in ("adr", "ticket") and value.isdigit():
            key = kind + ":" + str(int(value))
    owners = {key: n for n, peer in sessions() for key in peer.get("claims", [])}
    if action == "list":
        return owners
    if key in owners and owners[key] != number:
        raise ValueError(key + " belongs to Pi " + owners[key] + ". Coordinate before editing.")
    held = set(task.get("claims", []))
    if action == "claim":
        held.add(key)
    elif action == "release":
        held.discard(key)
    else:
        raise ValueError("Invalid task action")
    task["claims"] = sorted(held)
    save(number, task)
    return {"session": number, "claims": task["claims"]}


def summary_mode(number, task, tasks):
    # Pi 1 can start in an empty /work before the user clones into it from Bash.
    # Reflect the checkout without changing ownership or the saved resume record.
    mode = task["mode"]
    if number != "1" or mode != "shared" or task.get("dir") != str(WORK):
        return mode
    if any(n != number and t["mode"] == "shared" and Path(t["dir"]).is_relative_to(WORK)
           for n, t in tasks.items()):
        return mode
    try:
        info = repo(WORK)
    except (ValueError, OSError, subprocess.SubprocessError):
        return mode
    return "checkout" if info and info[0] == WORK else mode


def checkout_status(folder):
    """Read only on demand. A stale or inaccessible tree must not hide its siblings."""
    try:
        path = checked_path(folder)
        if not any(os.path.lexists(parent / ".git") for parent in (path, *path.parents)):
            return {"branch": "", "changes": "no Git"}
        lines = git(path, "--no-optional-locks", "status", "--porcelain=v2", "--branch",
                    "--no-ahead-behind", "--untracked-files=normal").splitlines()
        head = next(line[14:] for line in lines if line.startswith("# branch.head "))
        if head == "(detached)":
            oid = next(line[13:] for line in lines if line.startswith("# branch.oid "))
            head = "detached " + oid[:8]
        dirty = any(not line.startswith("# ") for line in lines)
        return {"branch": head, "changes": "dirty" if dirty else "clean"}
    except (ValueError, OSError, subprocess.SubprocessError, StopIteration):
        return {"branch": "", "changes": "unavailable"}


def main(action, number, *args):
    with LOCK.open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if action == "prepare":
            mode, encoded = args
            result = prepare(number, mode, base64.b64decode(encoded, validate=True).decode("utf-8"))
            return {k: result[k] for k in ("dir", "mode", "dirty") if k in result}
        if action != "summary":
            return claim(number, action, *args)
        tasks = dict(sessions())
    # Release the coordination lock before scanning potentially large repositories.
    from coordination import pending
    status = {folder: checkout_status(folder) for folder in {t["dir"] for t in tasks.values()}}
    return {n: {"mode": summary_mode(n, t, tasks), "claims": t.get("claims", []),
                "unfinished": len(pending(history(n))), **status[t["dir"]]} for n, t in tasks.items()}


if __name__ == "__main__":
    try:
        print(json.dumps(main(*sys.argv[1:]), ensure_ascii=True))
    except (ValueError, OSError, KeyError, subprocess.SubprocessError) as exc:
        sys.exit("Pi workspace: " + str(exc))
