"""Offline checks for the shared entry point of the GitHub "Core checks" workflow."""

import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest

CORE_ROOT = Path(__file__).resolve().parents[2]
SOURCE = CORE_ROOT / "dev-tools/scripts/ci_checks.py"
WORKFLOW = CORE_ROOT / ".github/workflows/checks.yml"
SPEC = importlib.util.spec_from_file_location("ci_checks", SOURCE)
ci_checks = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ci_checks)

DELETED = "0" * 40


def git(repository, *arguments):
    return subprocess.run(
        ["git", *arguments],
        cwd=repository,
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()


class PushedCommitTests(unittest.TestCase):
    def test_deleted_refs_and_repeats_are_skipped(self):
        first = "a" * 40
        second = "b" * 40
        push_lines = [
            "refs/heads/main " + first + " refs/heads/main " + DELETED,
            "refs/tags/v1 " + first + " refs/tags/v1 " + DELETED,
            "(delete) " + DELETED + " refs/heads/old " + second,
            "refs/heads/topic " + second + " refs/heads/topic " + first,
            "",
        ]

        self.assertEqual(ci_checks.pushed_commits(push_lines), [first, second])


class CleanWorktreeTests(unittest.TestCase):
    """Run the real worktree checks on a synthetic repository with stand-in tools."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.repository = self.root / "core"
        self.repository.mkdir()
        git(self.repository, "init", "--quiet")
        git(self.repository, "config", "user.name", "Test")
        git(self.repository, "config", "user.email", "test@example.invalid")

        # The stand-in portable runner passes as committed.
        scripts = self.repository / "dev-tools/scripts"
        scripts.mkdir(parents=True)
        self.portable_runner = scripts / "test.py"
        self.portable_runner.write_text("import sys\nprint('detailed test log')\nsys.exit(0)\n")

        # The stand-in scanner records the commit it scanned, then passes.
        self.scan_record = self.root / "scanned"
        self.scanner = self.root / "gitleaks"
        self.scanner.write_text(
            "#!/bin/sh\ngit rev-parse HEAD > '" + str(self.scan_record) + "'\n"
        )
        self.scanner.chmod(0o755)

        # Keep the checks' output out of the portable run's own log.
        self.check_log = tempfile.TemporaryFile("w+")
        self.addCleanup(self.check_log.close)

    def check(self, commit):
        return ci_checks.check_commit_in_worktree(
            self.repository, commit, self.scanner, self.check_log
        )

    def commit_file(self, name, text):
        (self.repository / name).write_text(text)
        git(self.repository, "add", "--all")
        git(self.repository, "commit", "--quiet", "-m", "Add " + name)
        return git(self.repository, "rev-parse", "HEAD")

    def test_uncommitted_changes_do_not_affect_the_checked_commit(self):
        commit = self.commit_file("notes.txt", "clean\n")
        # A broken uncommitted runner and an untracked file must not matter.
        self.portable_runner.write_text("import sys\nsys.exit(1)\n")
        (self.repository / "untracked.txt").write_text("trailing space \n")

        failed = self.check(commit)

        self.assertEqual(failed, [])
        self.assertEqual(self.scan_record.read_text().strip(), commit)
        # A passing check prints one line and none of its own output.
        self.check_log.seek(0)
        log_lines = self.check_log.read().splitlines()
        self.assertEqual(len(log_lines), 3, log_lines)
        self.assertTrue(all(line.startswith("  passed  ") for line in log_lines), log_lines)

    def test_every_check_runs_after_a_failure_and_the_worktree_is_removed(self):
        self.portable_runner.write_text("import sys\nprint('runner broke')\nsys.exit(1)\n")
        commit = self.commit_file("notes.txt", "trailing space \n")

        failed = self.check(commit)

        self.assertEqual(
            failed,
            ["Portable tests and catalogue", "Changed-commit whitespace"],
        )
        self.assertTrue(self.scan_record.is_file(), "secret scan did not run after failures")
        # A failing check shows its own output.
        self.check_log.seek(0)
        self.assertIn("runner broke", self.check_log.read())
        worktrees = git(self.repository, "worktree", "list", "--porcelain")
        self.assertEqual(worktrees.count("worktree "), 1, worktrees)


class WorkflowTests(unittest.TestCase):
    def test_workflow_runs_only_the_shared_entry_point(self):
        """Proves CI cannot gain a check that the local entry point lacks."""
        run_commands = []
        for line in WORKFLOW.read_text().splitlines():
            stripped = line.strip()
            if stripped.startswith("run:"):
                run_commands.append(stripped[len("run:"):].strip())

        self.assertEqual(
            run_commands,
            ["python3 -B dev-tools/scripts/ci_checks.py --in-place"],
        )


if __name__ == "__main__":
    unittest.main()
