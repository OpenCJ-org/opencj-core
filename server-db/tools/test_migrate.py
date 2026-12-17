"""Migration history checks and comment-only reconciliation, without a database."""

import hashlib
import importlib.util
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location("migrate", TOOLS / "migrate.py")
migrate = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(migrate)

APPLIED_SQL = """-- Limits for the gameplay account.
-- The old wording of this comment.
REVOKE EXECUTE ON FUNCTION issueAdminCode FROM 'game'@'%';
"""
COMMENT_ONLY_REVISION = """-- Limits for the gameplay account.
-- Reworded after it was applied on a development database.
REVOKE EXECUTE  ON FUNCTION issueAdminCode
    FROM 'game'@'%';
"""
CHANGED_SQL_REVISION = """-- Limits for the gameplay account.
REVOKE EXECUTE ON FUNCTION revokeAdminCodes FROM 'game'@'%';
"""


def checksum(text):
    return hashlib.sha256(text.encode()).hexdigest()


class FakeLedgerDatabase:
    """Answers read_ledger's two queries from rows and records every other query."""

    def __init__(self, rows):
        self.rows = rows
        self.writes = []

    def query(self, sql):
        if "information_schema.tables" in sql:
            return "1"
        if "FROM schemaMigrations" in sql:
            return "\n".join(
                "\t".join([str(version), name, digest, state])
                for version, (name, digest, state) in sorted(self.rows.items())
            )
        self.writes.append(sql)
        return ""


class NormalisedSqlTests(unittest.TestCase):
    def test_comments_and_layout_do_not_count(self):
        self.assertEqual(
            migrate.normalised_sql(APPLIED_SQL), migrate.normalised_sql(COMMENT_ONLY_REVISION)
        )

    def test_a_changed_statement_counts(self):
        self.assertNotEqual(
            migrate.normalised_sql(APPLIED_SQL), migrate.normalised_sql(CHANGED_SQL_REVISION)
        )

    def test_quoted_text_is_kept_exactly(self):
        sql = "UPDATE t SET a = 'two  spaces -- not a comment', b = \"/* kept */\";"
        self.assertEqual(migrate.normalised_sql(sql), sql)
        self.assertNotEqual(
            migrate.normalised_sql("SELECT 'a  b';"), migrate.normalised_sql("SELECT 'a b';")
        )

    def test_block_hash_and_line_comments_go_but_executable_comments_stay(self):
        sql = "/* note */ SELECT 1; # hash note\n/*!40101 SET NAMES utf8mb4 */;\nSELECT 2; -- end"
        self.assertEqual(
            migrate.normalised_sql(sql), "SELECT 1; /*!40101 SET NAMES utf8mb4 */; SELECT 2;"
        )

    def test_double_dash_without_space_is_an_operator(self):
        self.assertEqual(migrate.normalised_sql("SELECT 1--1;"), "SELECT 1--1;")


class HistoryProblemTests(unittest.TestCase):
    def setUp(self):
        self.migrations = {
            1: ("001-a.sql", checksum("A"), "A"),
            2: ("002-b.sql", checksum("B"), "B"),
            3: ("003-c.sql", checksum("C"), "C"),
        }

    def test_every_problem_is_listed_and_validation_raises_the_first(self):
        rows = {
            1: ["001-a.sql", checksum("old A"), "applied"],
            3: ["003-c.sql", checksum("C"), "applying"],
        }
        problems = migrate.history_problems(rows, self.migrations)
        self.assertEqual([kind for _, kind, _ in problems], ["differs", "interrupted", "gap"])
        with self.assertRaisesRegex(RuntimeError, "Applied migration differs from source: 1"):
            migrate.validate_history(rows, self.migrations)

    def test_matching_history_has_no_problems(self):
        rows = {}
        for version, (name, digest, _) in self.migrations.items():
            rows[version] = [name, digest, "applied"]
        self.assertEqual(migrate.history_problems(rows, self.migrations), [])


class ReconcileTests(unittest.TestCase):
    def test_decision_follows_the_sql_not_the_bytes(self):
        recorded = checksum(APPLIED_SQL)
        self.assertEqual(
            migrate.reconcile_decision(recorded, APPLIED_SQL, COMMENT_ONLY_REVISION)[0], "reconcile"
        )
        self.assertEqual(
            migrate.reconcile_decision(recorded, APPLIED_SQL, CHANGED_SQL_REVISION)[0], "refuse"
        )
        self.assertEqual(
            migrate.reconcile_decision(recorded, COMMENT_ONLY_REVISION, COMMENT_ONLY_REVISION)[0],
            "refuse",
        )
        self.assertEqual(
            migrate.reconcile_decision(recorded, None, COMMENT_ONLY_REVISION)[0], "refuse"
        )

    def test_comment_only_revision_updates_only_that_row(self):
        migrations = {1: ("001-limits.sql", checksum(COMMENT_ONLY_REVISION), COMMENT_ONLY_REVISION)}
        database = FakeLedgerDatabase({1: ("001-limits.sql", checksum(APPLIED_SQL), "applied")})
        with tempfile.TemporaryDirectory() as directory:
            applied_file = Path(directory) / "applied.sql"
            applied_file.write_text(APPLIED_SQL)
            message = migrate.reconcile_migration(database, migrations, 1, applied_file)
        self.assertIn("Reconciled migration 1", message)
        self.assertEqual(len(database.writes), 1)
        new_values = "SET filename = '001-limits.sql', sha256 = '" + checksum(COMMENT_ONLY_REVISION)
        self.assertIn(new_values, database.writes[0])
        self.assertIn("WHERE version = 1", database.writes[0])
        self.assertIn("AND sha256 = '" + checksum(APPLIED_SQL) + "'", database.writes[0])

    def test_changed_sql_is_refused_without_writing(self):
        migrations = {1: ("001-limits.sql", checksum(CHANGED_SQL_REVISION), CHANGED_SQL_REVISION)}
        database = FakeLedgerDatabase({1: ("001-limits.sql", checksum(APPLIED_SQL), "applied")})
        with tempfile.TemporaryDirectory() as directory:
            applied_file = Path(directory) / "applied.sql"
            applied_file.write_text(APPLIED_SQL)
            with self.assertRaisesRegex(RuntimeError, "write a new migration"):
                migrate.reconcile_migration(database, migrations, 1, applied_file)
        self.assertEqual(database.writes, [])

    def test_applied_revision_is_found_in_git_history(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "migrations").mkdir()
            migration = root / "migrations/041-limits.sql"

            def git(*args):
                identity = ["-c", "user.name=test", "-c", "user.email=test@invalid"]
                subprocess.run(
                    ["git", "-C", str(root), *identity, *args], check=True, capture_output=True
                )

            git("init", "-q")
            migration.write_text(APPLIED_SQL)
            git("add", ".")
            git("commit", "-q", "-m", "applied revision")
            migration.write_text(COMMENT_ONLY_REVISION)
            git("commit", "-q", "-am", "reworded comment")
            with mock.patch.object(migrate, "ROOT", root):
                found = migrate.find_applied_revision(41, checksum(APPLIED_SQL))
                missing = migrate.find_applied_revision(41, checksum("never committed"))
        self.assertEqual(found, APPLIED_SQL)
        self.assertIsNone(missing)


if __name__ == "__main__":
    unittest.main()
