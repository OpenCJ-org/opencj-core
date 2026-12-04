"""Private-topics check: research and listed topics stay out of core commits and pushes.

Each scenario builds a throwaway repository with a synthetic topic list and runs
the real check script in it, as the hooks do. It proves which changes are
refused or accepted and that reports never repeat a listed phrase; it does not
exercise the installed hooks themselves.
"""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

CHECK_SCRIPT = Path(__file__).resolve().parent / "check_private_topics.py"
SYNTHETIC_PHRASE = "zebra telemetry plan"
TOPIC_LIST = (
    "# synthetic private topics\n"
    "path */secret-tool/*\n"
    f"text {SYNTHETIC_PHRASE}\n"
    "allow policy/*.md\n"
)


class PrivateTopicsTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary.name) / "core"
        self.root.mkdir()
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "user.name", "Test")
        topic_list = Path(self.git("rev-parse", "--git-path", "info/private-topics").strip())
        if not topic_list.is_absolute():
            topic_list = self.root / topic_list
        topic_list.parent.mkdir(parents=True, exist_ok=True)
        topic_list.write_text(TOPIC_LIST, encoding="utf-8")
        self.commit_file("README.md", "Public readme.\n")

    def tearDown(self):
        self.temporary.cleanup()

    def git(self, *arguments):
        return subprocess.run(["git", *arguments], cwd=self.root, check=True, capture_output=True,
                              text=True).stdout

    def write(self, relative_path, content):
        path = self.root / relative_path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")

    def commit_file(self, relative_path, content):
        self.write(relative_path, content)
        self.git("add", relative_path)
        self.git("commit", "-q", "-m", f"Add {relative_path}")
        return self.git("rev-parse", "HEAD").strip()

    def run_check(self, *arguments, stdin_text=""):
        return subprocess.run([sys.executable, "-B", str(CHECK_SCRIPT), *arguments], cwd=self.root,
                              input=stdin_text, capture_output=True, text=True)

    def assert_refused(self, result, expected_fragment):
        self.assertEqual(result.returncode, 1, f"expected a refusal, got:\n{result.stdout}{result.stderr}")
        self.assertIn(expected_fragment, result.stdout)
        self.assertNotIn(SYNTHETIC_PHRASE, result.stdout.lower(), "the report repeated the private phrase")

    def test_staged_research_file_is_refused_without_a_topic_list_entry(self):
        self.write("docs/research/notes.md", "Findings.\n")
        self.git("add", "docs/research/notes.md")
        self.assert_refused(self.run_check("--staged"), "docs/research/notes.md: private topic path (path rule 1)")

    def test_staged_listed_path_is_refused(self):
        self.write("tools/secret-tool/run.py", "print('x')\n")
        self.git("add", "tools/secret-tool/run.py")
        self.assert_refused(self.run_check("--staged"), "tools/secret-tool/run.py: private topic path (path rule 2)")

    def test_staged_line_with_listed_phrase_is_refused_by_line(self):
        self.commit_file("docs/guide.md", "line one\nline two\n")
        self.write("docs/guide.md", "line one\nline two\nOur Zebra Telemetry Plan starts here.\n")
        self.git("add", "docs/guide.md")
        self.assert_refused(self.run_check("--staged"), "docs/guide.md:3: private topic phrase (text rule 1)")

    def test_allowed_file_may_mention_a_listed_phrase(self):
        self.write("policy/rules.md", f"Do not add a {SYNTHETIC_PHRASE} to core.\n")
        self.git("add", "policy/rules.md")
        result = self.run_check("--staged")
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_clean_staged_change_passes(self):
        self.write("docs/guide.md", "Ordinary documentation.\n")
        self.git("add", "docs/guide.md")
        result = self.run_check("--staged")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("No private topics in the staged change.", result.stdout)

    def test_tracked_tree_reports_existing_material(self):
        self.commit_file("notes.md", f"{SYNTHETIC_PHRASE}\n")
        self.assert_refused(self.run_check(), "notes.md:1: private topic phrase (text rule 1)")

    def test_push_checks_only_commits_the_remote_lacks(self):
        published = self.commit_file("old.md", f"{SYNTHETIC_PHRASE} already published\n")
        new_commit = self.commit_file("new.md", "Ordinary text.\n")
        update = f"refs/heads/main {new_commit} refs/heads/main {published}\n"
        result = self.run_check("--push", "origin", stdin_text=update)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("1 commits to push", result.stdout)

    def test_push_refuses_a_commit_that_adds_private_material(self):
        published = self.git("rev-parse", "HEAD").strip()
        self.commit_file("docs/research/plan.md", "Findings.\n")
        clean_tip = self.commit_file("later.md", "Ordinary text.\n")
        update = f"refs/heads/main {clean_tip} refs/heads/main {published}\n"
        self.assert_refused(self.run_check("--push", "origin", stdin_text=update), "docs/research/plan.md")

    def test_push_of_a_branch_deletion_checks_nothing(self):
        zero_sha = "0" * 40
        tip = self.git("rev-parse", "HEAD").strip()
        result = self.run_check("--push", "origin", stdin_text=f"(delete) {zero_sha} refs/heads/old {tip}\n")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("0 commits to push", result.stdout)


if __name__ == "__main__":
    unittest.main()
