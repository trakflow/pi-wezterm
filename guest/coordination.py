"""Serialize Pi integration in the common Git directory and retain interruption evidence."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import shlex
import shutil
import subprocess
import sys
import tempfile
import time

# Each installed app revision shares its parent directory with the other revisions.
BASE = Path(__file__).resolve().parent.parent
COMMANDS = Path(__file__).resolve().parent / "commands"
KEY = re.compile(r"(?:worker|integration)-[a-f0-9]{16}")
GIT_WRITES = {"merge", "push", "pull", "rebase", "cherry-pick", "revert"}
# Keep exit diagnostics useful even when the failing step was a silent test.
# Only report the line number. Shell source and arguments can contain secrets.
ERR_TRAP = """trap 'printf "Integration stopped at line %d (exit %d).\\n" "$((LINENO-1))" "$?" >&2' ERR\n"""


# Only a linked checkout adds this directory to PATH. Reapply its import
# roots after per-command assignments such as PYTHONPATH=.. or env -u.
# Resolve the interpreter from the shell's current PATH, including any venv.
WORKER_PYTHON = r'''#!/bin/bash
bin=${0%/*}
path=":$PATH:"
while [[ $path == *":$bin:"* ]]; do path=${path//":$bin:"/:}; done
export PATH="${path:1:-1}"
if [[ -n ${PIW_PYTHON_ROOTS:-} && ${PYTHONPATH:-}: != "$PIW_PYTHON_ROOTS":* ]]; then
    export PYTHONPATH="$PIW_PYTHON_ROOTS${PYTHONPATH:+:$PYTHONPATH}"
fi
exec "${0##*/}" "$@"
'''


def install():
    # Leave the system Git, GitHub CLI and ordinary sandbox shells untouched.
    COMMANDS.mkdir(mode=0o700, exist_ok=True)
    for name in ("git", "gh"):
        shim = COMMANDS / name
        if not shim.exists() and shutil.which(name):
            with tempfile.NamedTemporaryFile("w", dir=COMMANDS, delete=False) as tmp:
                tmp.write('#!/bin/sh\nexec python3 -B ' + shlex.quote(str(Path(__file__).resolve())) +
                          ' guard ' + name + ' "$@"\n')
                os.fchmod(tmp.fileno(), 0o700)
            os.replace(tmp.name, shim)
    workers = COMMANDS / "worker"
    workers.mkdir(mode=0o700, exist_ok=True)
    for name in ("python", "python3"):
        shim = workers / name
        if not shim.exists() and shutil.which(name):
            with tempfile.NamedTemporaryFile("w", dir=workers, delete=False) as tmp:
                tmp.write(WORKER_PYTHON)
                os.fchmod(tmp.fileno(), 0o700)
            os.replace(tmp.name, shim)


def parse_command(tool, args):
    # Retain global flags when querying Git, particularly -C and --git-dir.
    values = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env",
              "--super-prefix", "-R", "--repo", "--hostname"}
    i = 0
    while i < len(args) and args[i].startswith("-"):
        i += 2 if args[i] in values else 1
    rest = args[i:]
    if tool == "git" and rest and rest[0] in GIT_WRITES:
        return rest[0], args[:i]
    if tool == "gh" and rest[:2] in (["pr", "merge"], ["pr", "create"]):
        return "gh " + " ".join(rest[:2]), []
    return None, []


def folder():
    return Path(os.environ["PIW_HISTORY_DIR"])


def write_record(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", dir=path.parent, delete=False) as tmp:
        json.dump(data, tmp)
        tmp.flush()
        os.fsync(tmp.fileno())
    os.replace(tmp.name, path)


def active(record):
    if record.get("state") != "running":
        return False
    if record["kind"] == "worker":
        return bool(os.environ.get("PIW_RUN_ID")) and record.get("run") == os.environ["PIW_RUN_ID"]
    lock = BASE / ("integration-" + record["repo"] + ".lock")
    if not lock.exists():
        return False
    with lock.open("r") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_SH | fcntl.LOCK_NB)
        except BlockingIOError:
            return handle.read().strip() == record.get("id")
    return False


def pending(history):
    results = []
    for path in sorted((history / ".piw-recovery").glob("*.json")):
        if not KEY.fullmatch(path.stem):
            continue
        try:
            record = json.loads(path.read_text())
        except FileNotFoundError:
            continue  # The operation completed while listing it.
        if active(record):
            continue
        if record["state"] == "running":
            record["state"] = "interrupted"
        results.append(dict(record, id=path.stem))
    return results


def recovery(action, key=None):
    history = folder()
    if action == "resolve":
        if not key or not KEY.fullmatch(key):
            raise ValueError("Use an exact recovery ID")
        path = history / ".piw-recovery" / (key + ".json")
        if active(json.loads(path.read_text())):
            raise ValueError("Operation still active")
        path.unlink()
    elif action != "list":
        raise ValueError("Unknown recovery action")
    task = history / ".piw-task.json"
    claims = json.loads(task.read_text()).get("claims", []) if task.exists() else []
    return {"claims": claims, "unfinished": pending(history)}


def locked(operation, git_options, command):
    def git(*args):
        return subprocess.check_output(["git", *git_options, "rev-parse", *args],
                                       text=True, stderr=subprocess.DEVNULL, timeout=10).rstrip("\n")
    try:
        common = Path(git("--path-format=absolute", "--git-common-dir")).resolve(strict=True)
    except subprocess.CalledProcessError:
        raise ValueError("Run integration from the intended Git checkout")
    repo = hashlib.sha256(os.fsencode(common)).hexdigest()
    lockfile = BASE / ("integration-" + repo + ".lock")
    with lockfile.open("a+") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError("Repository integration busy. Check the target and retry when the other writer finishes.")
        try:
            head = git("--verify", "HEAD")
        except subprocess.CalledProcessError:
            head = None
        path = folder() / ".piw-recovery" / ("integration-" + secrets.token_hex(8) + ".json")
        lock.seek(0)
        lock.truncate()
        lock.write(path.stem)
        lock.flush()
        record = dict(id=path.stem, kind="integration", operation=operation, state="running", repo=repo,
                      gitdir=str(common), before=head, started=int(time.time()))
        write_record(path, record)
        # The child keeps the lock if the supervisor exits first. Never log arguments or replay a command.
        result = subprocess.run(command, pass_fds=(lock.fileno(),))
        if result.returncode == 0:
            path.unlink()
        else:
            write_record(path, dict(record, state="failed", code=result.returncode))
            print("Check piw_recovery before retrying " + path.stem + ".", file=sys.stderr)
        return result.returncode if result.returncode >= 0 else 128 - result.returncode


def main(action, *args):
    if action == "install":
        install()
        return 0
    if action == "recovery":
        print(json.dumps(recovery(*args)))
        return 0
    os.environ["PATH"] = os.pathsep.join(p for p in os.environ["PATH"].split(os.pathsep)
                                        if p != str(COMMANDS))
    if action == "guard":
        tool, *argv = args
        operation, options = parse_command(tool, argv)
        if not operation:
            os.execvp(tool, [tool, *argv])
        return locked(operation, options, [tool, *argv])
    if action == "integrate" and len(args) == 1:
        return locked("integration sequence", [], ["bash", "-eo", "pipefail", "-c", ERR_TRAP + args[0]])
    raise ValueError("Invalid integration action")


if __name__ == "__main__":
    try:
        sys.exit(main(*sys.argv[1:]))
    except (KeyError, OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit("Pi coordination: " + str(error))
