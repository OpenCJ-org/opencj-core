#!/usr/bin/env python3
"""Tracked OpenCJ migrations. Stop gameplay writers and back up before apply/adopt."""

from pathlib import Path
import argparse
import hashlib
import json
import re
import subprocess
import sys
from mysql_session import MySQL

ROOT = Path(__file__).resolve().parents[1]
ADOPTION_BASELINE_VERSION = 20
LEDGER = """CREATE TABLE IF NOT EXISTS schemaMigrations(
 version INT NOT NULL PRIMARY KEY,
 filename VARCHAR(160) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
 sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
 state ENUM('adopted','applying','applied') NOT NULL,
 appliedAt TIMESTAMP NULL,
 schemaSha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL,
 CHECK(version>0)
) ENGINE=InnoDB;"""


def load_migrations():
    """Read migration names, exact-byte checksums and SQL in version order."""
    result = {}
    for migration_path in sorted((ROOT / "migrations").glob("[0-9][0-9][0-9]-*.sql")):
        version = int(migration_path.name[:3])
        if version in result:
            raise RuntimeError("Duplicate migration number")
        result[version] = (
            migration_path.name,
            hashlib.sha256(migration_path.read_bytes()).hexdigest(),
            migration_path.read_text(),
        )
    if list(result) != list(range(1, max(result) + 1)):
        raise RuntimeError("Migration sequence has a gap")
    return result


def lock_database(db, database):
    """Hold the maintenance lock for this MySQL session; closing it releases the lock."""
    if db.query("SELECT GET_LOCK('opencj:migrate:" + database + "',0);") != "1":
        raise RuntimeError("Another migration session is active")


def read_ledger(db):
    """Read recorded versions without creating a ledger in an untracked database."""
    exists = db.query("""
        SELECT COUNT(*)
        FROM information_schema.tables
        WHERE table_schema = DATABASE()
          AND table_name = 'schemaMigrations';
        """)
    if exists == "0":
        return {}
    recorded = {}
    ledger_rows = db.query("""
        SELECT version, filename, sha256, state
        FROM schemaMigrations
        ORDER BY version;
    """)
    for ledger_row in ledger_rows.splitlines():
        version, filename, checksum, state = ledger_row.split("\t")
        recorded[int(version)] = [filename, checksum, state]
    return recorded


def history_problems(rows, migrations):
    """List what is wrong with the recorded history, in version order, as
    (version or None, kind, message); kind is 'differs', 'interrupted' or 'gap'."""
    problems = []
    for version, (name, checksum, state) in rows.items():
        differs = version not in migrations or (name, checksum) != migrations[version][:2]
        if differs:
            problems.append(
                (version, "differs", "Applied migration differs from source: " + str(version))
            )
        elif state not in ("applied", "adopted"):
            problems.append(
                (
                    version,
                    "interrupted",
                    "Migration " + str(version) + " was interrupted; inspect/restore before continuing",
                )
            )
    if rows and sorted(rows) != list(range(1, max(rows) + 1)):
        problems.append((None, "gap", "Applied migration history has a gap"))
    return problems


def validate_history(rows, migrations):
    """Reject changed, interrupted or noncontiguous recorded migration history."""
    problems = history_problems(rows, migrations)
    if problems:
        raise RuntimeError(problems[0][2])


def normalised_sql(sql):
    """The SQL without comments and with whitespace outside quotes collapsed to
    single spaces, so revisions that differ only in comments or layout compare
    equal. Quoted text is kept exactly; MySQL's executable /*! ... */ comments
    are code and kept."""
    result = []
    index = 0
    length = len(sql)
    pending_space = False
    while index < length:
        char = sql[index]
        if char in "'\"`":
            end = index + 1
            while end < length and sql[end] != char:
                # A backslash escapes the next character inside '...' and "...".
                if sql[end] == "\\" and char != "`":
                    end += 1
                end += 1
            if pending_space and result:
                result.append(" ")
            pending_space = False
            result.append(sql[index:end + 1])
            index = end + 1
            continue
        starts_line_comment = sql.startswith("--", index) and (
            index + 2 >= length or sql[index + 2] in " \t\r\n"
        )
        if starts_line_comment or char == "#":
            newline = sql.find("\n", index)
            index = length if newline < 0 else newline
            pending_space = True
            continue
        if sql.startswith("/*", index) and not sql.startswith("/*!", index):
            end = sql.find("*/", index + 2)
            index = length if end < 0 else end + 2
            pending_space = True
            continue
        if char.isspace():
            pending_space = True
            index += 1
            continue
        if pending_space and result:
            result.append(" ")
        pending_space = False
        result.append(char)
        index += 1
    return "".join(result)


def find_applied_revision(version, recorded_checksum):
    """The text of the migration file revision with the recorded exact-byte
    checksum, searched in every Git ref of this checkout; None when no revision
    has it (or this is not a Git checkout)."""
    prefix = "%03d-" % version
    try:
        commits = subprocess.run(
            ["git", "-C", str(ROOT), "log", "--all", "--format=%H", "--", "migrations"],
            check=True,
            capture_output=True,
            text=True,
        ).stdout.split()
    except (OSError, subprocess.CalledProcessError):
        return None
    seen_blobs = set()
    for commit in commits:
        listing = subprocess.run(
            ["git", "-C", str(ROOT), "ls-tree", commit, "migrations/"],
            check=True,
            capture_output=True,
            text=True,
        ).stdout
        for entry in listing.splitlines():
            meta, _, path = entry.partition("\t")
            blob = meta.split()[2]
            if not path.split("/")[-1].startswith(prefix) or blob in seen_blobs:
                continue
            seen_blobs.add(blob)
            content = subprocess.run(
                ["git", "-C", str(ROOT), "cat-file", "blob", blob], check=True, capture_output=True
            ).stdout
            if hashlib.sha256(content).hexdigest() == recorded_checksum:
                return content.decode()
    return None


def reconcile_decision(recorded_checksum, applied_text, current_sql):
    """Whether a recorded migration may take the current file's name and checksum:
    'reconcile' when the applied revision (its text, checksum-verified) differs
    from the current file only in comments or layout, else 'refuse' with why."""
    if applied_text is None:
        return "refuse", "the applied revision was not found; pass it with --applied-file"
    if hashlib.sha256(applied_text.encode()).hexdigest() != recorded_checksum:
        return "refuse", "the given applied revision does not have the recorded checksum"
    if normalised_sql(applied_text) != normalised_sql(current_sql):
        return "refuse", "the SQL itself changed; write a new migration instead"
    return "reconcile", "only comments or layout differ"


def reconcile_migration(db, migrations, version, applied_file=None):
    """Point a recorded migration at the current file when only its comments or
    layout changed since it was applied (see reconcile_decision). Other rows are
    left alone. Returns a message; raises when it refuses."""
    rows = read_ledger(db)
    if version not in rows or version not in migrations:
        raise RuntimeError("Migration " + str(version) + " is not both recorded and in source")
    recorded_name, recorded_checksum, state = rows[version]
    name, checksum, sql = migrations[version]
    if (recorded_name, recorded_checksum) == (name, checksum):
        return "Migration " + str(version) + " already matches its source"
    if state not in ("applied", "adopted"):
        raise RuntimeError("Migration " + str(version) + " was interrupted; inspect/restore first")
    if applied_file is not None:
        applied_text = Path(applied_file).read_text()
    else:
        applied_text = find_applied_revision(version, recorded_checksum)
    decision, reason = reconcile_decision(recorded_checksum, applied_text, sql)
    if decision != "reconcile":
        raise RuntimeError("Reconcile of migration " + str(version) + " refused: " + reason)
    db.query(f"""
        UPDATE schemaMigrations
        SET filename = '{name}', sha256 = '{checksum}'
        WHERE version = {version}
          AND sha256 = '{recorded_checksum}';
        """)
    return "Reconciled migration " + str(version) + " to " + name + ": " + reason


def fingerprint_schema(db):
    """Hash table definitions without row-dependent AUTO_INCREMENT counters."""
    statements = []
    for table in db.query("""
        SELECT table_name
        FROM information_schema.tables
        WHERE table_schema = DATABASE()
          AND table_type = 'BASE TABLE'
          AND table_name <> 'schemaMigrations'
        ORDER BY table_name;
        """).splitlines():
        create = db.query("SHOW CREATE TABLE " + chr(96) + table + chr(96) + ";")
        statements.append(re.sub(r" AUTO_INCREMENT=\d+", "", create))
    return hashlib.sha256("\n".join(statements).encode()).hexdigest()


def adopt_post020(db, migrations):
    """Record the supported legacy baseline without replaying its schema changes."""
    # Deliberately adopt the known, manually migrated development schema.
    required = {
        "routes": ["routeID", "mapID", "colorRGB"],
        "checkpoints": ["retired", "finishRouteID"],
        "checkpointAreas": ["draftName", "platformRef", "heightAbove"],
        "checkpointRoutes": ["cpID", "routeID"],
        "challenges": ["mapID", "routeID", "routeHint"],
        "demoPublications": ["runID"],
        "playerNamePreferences": ["preferredName"],
        "shopEquipped": ["slot"],
        "runLabels": ["runLabel"],
    }
    for table, columns in required.items():
        found = db.query(f"""
            SELECT column_name
            FROM information_schema.columns
            WHERE table_schema = DATABASE()
              AND table_name = '{table}';
            """).splitlines()
        if not set(columns).issubset(found):
            raise RuntimeError("Database is not the expected post-020 schema: " + table)
    legacy_table_count = db.query("""
            SELECT COUNT(*)
            FROM information_schema.tables
            WHERE table_schema = DATABASE()
              AND table_name IN ('playerRecordings', 'playerSaves_test', 'demoEvents');
            """)
    if legacy_table_count != "0":
        raise RuntimeError("Legacy tables still exist; this is not post-020")
    legacy_column_count = db.query("""
            SELECT COUNT(*)
            FROM information_schema.columns
            WHERE table_schema = DATABASE()
              AND (
                  (table_name = 'playerRuns' AND column_name = 'runLabel')
                  OR (table_name = 'challenges' AND column_name = 'mapName')
                  OR (table_name = 'shopEquipped' AND column_name = 'category')
              );
            """)
    if legacy_column_count != "0":
        raise RuntimeError("Legacy duplicate fields still exist; this is not post-020")
    required_constraint_count = db.query("""
            SELECT COUNT(*)
            FROM information_schema.referential_constraints
            WHERE constraint_schema = DATABASE()
              AND constraint_name IN (
                  'area_checkpoint_map_fk',
                  'winner_demo_category_fk',
                  'equipped_catalog_slot_fk'
              );
            """)
    if required_constraint_count != "3":
        raise RuntimeError("Post-020 constraints are missing")
    fingerprint = fingerprint_schema(db)
    db.query(LEDGER)
    if read_ledger(db):
        raise RuntimeError("Migration history already exists; adoption refused")
    values = []
    for version in range(1, ADOPTION_BASELINE_VERSION + 1):
        name, checksum, _ = migrations[version]
        values.append(f"({version},'{name}','{checksum}','adopted',NOW(),'{fingerprint}')")
    db.query("INSERT INTO schemaMigrations VALUES " + ",".join(values) + ";")
    return fingerprint


def apply_migrations(db, migrations, *, allow_empty=False):
    """Apply pending versions in order, leaving a failed version marked for recovery."""
    rows = read_ledger(db)
    validate_history(rows, migrations)
    if not rows and not allow_empty:
        raise RuntimeError(
            "Untracked database: explicitly adopt the verified post-020 baseline first"
        )
    done = []
    for version, (name, checksum, sql) in migrations.items():
        if version in rows:
            continue
        db.query(f"""
            INSERT INTO schemaMigrations(version, filename, sha256, state)
            VALUES({version}, '{name}', '{checksum}', 'applying');
            """)
        # DDL commits implicitly. Failure leaves 'applying', refusing replay.
        db.query(sql)
        db.query(f"""
            UPDATE schemaMigrations
            SET state = 'applied', appliedAt = NOW()
            WHERE version = {version};
            """)
        done.append(version)
    return done


def main():
    """Run the selected maintenance action only after validating its recorded history."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["status", "adopt-020", "apply", "reconcile"])
    parser.add_argument("--container", default="opencj-dev-db-1")
    parser.add_argument("--database", default="openCJ_cod4")
    parser.add_argument(
        "--confirm-database", help="Required for writes; must exactly match --database"
    )
    parser.add_argument("--version", type=int, help="reconcile: the recorded migration version")
    parser.add_argument(
        "--applied-file",
        help="reconcile: the applied revision's file, when Git history does not have it",
    )
    args = parser.parse_args()
    if args.action != "status" and args.confirm_database != args.database:
        parser.error("Write actions require --confirm-database matching --database")
    if args.action == "reconcile" and args.version is None:
        parser.error("reconcile requires --version")
    with MySQL(args.container, args.database) as db:
        migrations = load_migrations()
        lock_database(db, args.database)
        rows = read_ledger(db)
        if args.action == "status":
            # Status reports every problem instead of stopping at the first one.
            problems = history_problems(rows, migrations)
            print(
                json.dumps(
                    {
                        "recorded": rows,
                        "pending": [v for v in migrations if v not in rows],
                        "problems": [message for _, _, message in problems],
                    },
                    indent=2,
                )
            )
            if problems:
                sys.exit(1)
            return
        if args.action == "reconcile":
            print(reconcile_migration(db, migrations, args.version, args.applied_file))
            return
        validate_history(rows, migrations)
        if args.action == "adopt-020":
            print("Adopted verified post-020 schema: " + adopt_post020(db, migrations))
        else:
            print("Applied migrations: " + ", ".join(map(str, apply_migrations(db, migrations))))


if __name__ == "__main__":
    main()
