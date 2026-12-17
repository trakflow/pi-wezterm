"""Transfer /work and Pi histories only. Never unpack guest data on Windows."""
import os
import re
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

HISTORY = re.compile(r"piw-history(?:-[1-9][0-9]{0,7})?")
ROOT = Path("/root")
WORK = Path("/work")
TREES = Path("/piw-trees")


def histories():
    return [p for p in ROOT.glob("piw-history*") if HISTORY.fullmatch(p.name)]


def check_dir(path):
    if path.is_symlink() or not path.is_dir():
        raise ValueError(f"Expected a regular directory at {path}")


def backup(path):
    # GNU tar reports files modified during capture.
    items = [WORK, *histories()]
    if os.path.lexists(TREES):
        items.append(TREES)
    for p in items:
        check_dir(p)
    subprocess.run(["tar", "-czf", path, "-C", "/", "--", *(str(p.relative_to("/")) for p in items)], check=True)
    # Refuse to report success for links the restore filter cannot accept.
    with tempfile.TemporaryDirectory() as check, tarfile.open(path, "r:gz") as archive:
        for member in archive:
            tarfile.data_filter(member, check)


def restore(path):
    check_dir(WORK)
    if os.path.lexists(TREES):
        raise ValueError("Restore needs a new sandbox without managed worktrees.")
    if any(WORK.iterdir()):
        raise ValueError("Restore needs a new, empty /work directory.")
    for p in histories():
        check_dir(p)
        if any(p.iterdir()):
            raise ValueError("Restore needs a project with no existing Pi histories.")
    if not hasattr(tarfile, "data_filter"):
        raise RuntimeError("Restore requires Python with tarfile.data_filter.")

    def member_filter(member, directory):
        parts = Path(member.name).parts
        if not parts or ".." in parts or not (parts[0] in ("work", "piw-trees") or
                (len(parts) >= 2 and parts[0] == "root" and HISTORY.fullmatch(parts[1]))):
            raise ValueError("Unexpected archive entry")
        return tarfile.data_filter(member, directory)

    with tempfile.TemporaryDirectory(dir="/") as tmp:
        stage = Path(tmp)
        with tarfile.open(path, "r:gz") as archive:
            archive.extractall(stage, filter=member_filter)
        check_dir(stage / "work")
        check_dir(stage / "root")
        trees = stage / "piw-trees"
        if os.path.lexists(trees):
            check_dir(trees)
        incoming = list((stage / "root").iterdir())
        for p in incoming:
            check_dir(p)
            if not HISTORY.fullmatch(p.name):
                raise ValueError("Unexpected history directory")
        # Replacing a directory with rename fails if it has acquired any files.
        for p in incoming:
            os.replace(p, ROOT / p.name)
        if trees.exists():
            os.replace(trees, TREES)
        os.replace(stage / "work", WORK)


if __name__ == "__main__":
    action, token = sys.argv[1:]
    if os.getuid() != 0 or not re.fullmatch("[0-9a-f]{32}", token):
        raise SystemExit("Expected a managed transfer")
    target = Path("/opt/piw") / ("transfer-" + token + ".tgz")
    if action == "backup":
        backup(target)
    elif action == "restore":
        restore(target)
    else:
        raise SystemExit("Unknown transfer")
