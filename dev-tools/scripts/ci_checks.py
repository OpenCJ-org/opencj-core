#!/usr/bin/env python3
"""Run the checks of the GitHub "Core checks" workflow on one or more commits.

The workflow calls this script, so a local pass means the same checks pass on
GitHub. Every check runs even when an earlier one fails, so a single run shows
every problem instead of one per push.

By default each commit is checked in a clean temporary worktree: uncommitted
and untracked files in the current checkout can neither hide a failure nor
cause a false one. No push access or network is needed apart from the first
download of the pinned secret scanner, which is cached afterwards.
"""

import argparse
import hashlib
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request
from pathlib import Path


GITLEAKS_VERSION = "8.30.1"
GITLEAKS_URL = (
    "https://github.com/gitleaks/gitleaks/releases/download/"
    "v" + GITLEAKS_VERSION + "/gitleaks_" + GITLEAKS_VERSION + "_linux_x64.tar.gz"
)
GITLEAKS_SHA256 = "551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb"
DOWNLOAD_TIMEOUT_SECONDS = 60

# Git sends this object name for a ref that a push deletes.
DELETED_OBJECT = "0" * 40


def default_tool_directory():
    cache_home = os.environ.get("XDG_CACHE_HOME") or str(Path.home() / ".cache")
    return Path(cache_home) / "opencj-ci"


def run_git(arguments, working_directory):
    return subprocess.run(
        ["git", *arguments],
        cwd=working_directory,
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()


def install_gitleaks(tool_directory):
    """Return the pinned gitleaks binary, downloading and verifying it once."""
    version_directory = tool_directory / ("gitleaks-" + GITLEAKS_VERSION)
    binary_path = version_directory / "gitleaks"
    if binary_path.is_file():
        return binary_path

    version_directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=version_directory) as download_directory:
        archive_path = Path(download_directory) / "gitleaks.tar.gz"
        with urllib.request.urlopen(GITLEAKS_URL, timeout=DOWNLOAD_TIMEOUT_SECONDS) as response:
            archive_path.write_bytes(response.read())

        archive_digest = hashlib.sha256(archive_path.read_bytes()).hexdigest()
        if archive_digest != GITLEAKS_SHA256:
            raise RuntimeError(
                "gitleaks download has checksum " + archive_digest
                + ", expected " + GITLEAKS_SHA256
            )

        with tarfile.open(archive_path) as archive:
            archive.extract("gitleaks", download_directory, filter="data")

        # Rename last, so an interrupted download never leaves a binary behind.
        extracted_path = Path(download_directory) / "gitleaks"
        extracted_path.chmod(0o755)
        extracted_path.replace(binary_path)
    return binary_path


def check_commands(gitleaks_path):
    """Name and command of each workflow check, run from the checked-out commit."""
    return [
        (
            "Portable tests and catalogue",
            [sys.executable, "-B", "dev-tools/scripts/test.py", "portable"],
        ),
        (
            "Changed-commit whitespace",
            ["git", "show", "--format=", "--check", "HEAD"],
        ),
        (
            "Public history secret scan",
            [
                str(gitleaks_path),
                "git",
                ".",
                "--log-opts=HEAD",
                "--redact=100",
                "--no-banner",
            ],
        ),
    ]


def run_checks(checkout_directory, gitleaks_path, output=sys.stdout):
    """Run every check in checkout_directory and return the names that failed.

    Each check writes one result line to the file object output. A check's own
    output is shown only when it fails, so a passing push stays short.
    """
    failed_checks = []
    for check_name, command in check_commands(gitleaks_path):
        started_seconds = time.monotonic()
        with tempfile.TemporaryFile("w+") as check_output:
            result = subprocess.run(
                command,
                cwd=checkout_directory,
                stdout=check_output,
                stderr=subprocess.STDOUT,
            )
            elapsed_seconds = time.monotonic() - started_seconds
            if result.returncode == 0:
                print(
                    "  passed  {} ({:.1f} s)".format(check_name, elapsed_seconds),
                    file=output,
                    flush=True,
                )
                continue

            check_output.seek(0)
            output.write(check_output.read())
        print(
            "  FAILED  {} (exit status {})".format(check_name, result.returncode),
            file=output,
            flush=True,
        )
        failed_checks.append(check_name)
    return failed_checks


def check_commit_in_worktree(repository_root, commit, gitleaks_path, output=sys.stdout):
    """Check out commit in a temporary worktree, run the checks and remove it."""
    worktree_parent = tempfile.mkdtemp(prefix="opencj-ci-")
    worktree_path = Path(worktree_parent) / "core"
    try:
        # Submodules stay uninitialized, as in the workflow's checkout.
        run_git(
            ["worktree", "add", "--quiet", "--detach", str(worktree_path), commit],
            repository_root,
        )
        return run_checks(worktree_path, gitleaks_path, output)
    finally:
        if worktree_path.exists():
            subprocess.run(
                ["git", "worktree", "remove", "--force", str(worktree_path)],
                cwd=repository_root,
                check=False,
            )
        shutil.rmtree(worktree_parent, ignore_errors=True)


def pushed_commits(push_lines):
    """Commits named by pre-push hook input, without deletions or repeats."""
    commits = []
    for line in push_lines:
        fields = line.split()
        if len(fields) != 4:
            continue
        local_object = fields[1]
        if local_object == DELETED_OBJECT or local_object in commits:
            continue
        commits.append(local_object)
    return commits


def parse_arguments():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "commits",
        nargs="*",
        help="commits to check in clean temporary worktrees (default: HEAD)",
    )
    parser.add_argument(
        "--in-place",
        action="store_true",
        help=(
            "check the current checkout as it is; "
            "used by the workflow, whose checkout is already clean"
        ),
    )
    parser.add_argument(
        "--pushed-refs",
        action="store_true",
        help="read the commits from pre-push hook input on standard input",
    )
    parser.add_argument(
        "--tool-directory",
        type=Path,
        default=default_tool_directory(),
        help="where the pinned gitleaks binary is cached",
    )
    return parser.parse_args()


def main():
    arguments = parse_arguments()
    repository_root = Path(run_git(["rev-parse", "--show-toplevel"], Path.cwd()))

    try:
        gitleaks_path = install_gitleaks(arguments.tool_directory)
    except (OSError, RuntimeError) as error:
        print(
            "Cannot prepare the pinned gitleaks " + GITLEAKS_VERSION + ": " + str(error),
            file=sys.stderr,
        )
        return 2

    if arguments.in_place:
        failed_checks = run_checks(repository_root, gitleaks_path)
        if failed_checks:
            print("Core checks FAILED: " + ", ".join(failed_checks))
            return 1
        print("Core checks passed.")
        return 0

    if arguments.pushed_refs:
        commits = pushed_commits(sys.stdin.read().splitlines())
    else:
        commits = arguments.commits or ["HEAD"]

    failures_by_commit = {}
    for commit in commits:
        commit_id = run_git(["rev-parse", "--verify", commit + "^{commit}"], repository_root)
        commit_subject = run_git(["log", "-1", "--format=%s", commit_id], repository_root)
        print("Core checks for " + commit_id[:12] + " " + commit_subject, flush=True)
        failed_checks = check_commit_in_worktree(repository_root, commit_id, gitleaks_path)
        if failed_checks:
            failures_by_commit[commit_id] = failed_checks

    if failures_by_commit:
        for commit_id, failed_checks in failures_by_commit.items():
            print("Core checks FAILED for " + commit_id[:12] + ": " + ", ".join(failed_checks))
        return 1
    print("Core checks passed for " + str(len(commits)) + " commit(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
