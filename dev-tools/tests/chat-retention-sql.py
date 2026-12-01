#!/usr/bin/env python3
"""Exercise chat retention and the relay read in a disposable, network-isolated MySQL.

Bootstraps an empty schema with every migration, seeds synthetic accounts and chat
rows, then uses the gameplay account as the game does. Proves that rows are
timestamped, that pruneChatMessages() deletes only expired rows in bounded batches,
that the relay's read returns a bounded newest batch oldest first, and that gameplay
cannot delete chat rows directly. Does not run the engine or the GSC chat code.
"""

from pathlib import Path
import os
import secrets
import subprocess
import sys
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "server-db/tools"))
from mysql_session import MySQL

READY_TIMEOUT_SECONDS = 90

SENDER = 1
RETENTION_DAYS = 14
PRUNE_BATCH_ROWS = 5000
RELAY_LINES_PER_POLL = 8
EXPIRED_ROWS = PRUNE_BATCH_ROWS + 3
RECENT_ROWS = 12


class Checks:
    def __init__(self):
        self.count = 0
        self.failures = 0

    def expect(self, actual, expected, scenario):
        self.count += 1
        passed = actual == expected
        if not passed:
            self.failures += 1
        print(f"CHAT RETENTION SQL {int(passed)}: {scenario} (expected {expected!r}, got {actual!r})",
              flush=True)


def start_database(name, credentials):
    subprocess.run(
        ["docker", "run", "-d", "--name", name, "--network", "none", "--memory", "768m",
         "--env-file", str(credentials), "mysql:8.0", "--log-bin-trust-function-creators=1"],
        check=True, capture_output=True,
    )
    ping = ["docker", "exec", name, "sh", "-c",
            'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql --protocol=TCP -h127.0.0.1 -u root -e "SELECT 1"']
    deadline = time.monotonic() + READY_TIMEOUT_SECONDS
    while subprocess.run(ping, capture_output=True).returncode != 0:
        if time.monotonic() > deadline:
            raise RuntimeError("Disposable database did not become ready")
        time.sleep(1)


def seed_rows(admin):
    """One account, a batch-and-a-bit of expired rows and a few rows inside retention."""
    admin.query(f"""
        INSERT INTO playerInformation (playerID, playerName, permissions)
        VALUES ({SENDER}, 'Sender', 0);
        SET SESSION cte_max_recursion_depth = {EXPIRED_ROWS + RECENT_ROWS};
        INSERT INTO messages (playerID, message, server, sentAt)
        WITH RECURSIVE numbers (n) AS (
            SELECT 1 UNION ALL SELECT n + 1 FROM numbers WHERE n < {EXPIRED_ROWS}
        )
        SELECT {SENDER}, CONCAT('expired ', n), 'other-server',
               NOW() - INTERVAL {RETENTION_DAYS} DAY - INTERVAL n MINUTE
        FROM numbers;
        INSERT INTO messages (playerID, message, server, sentAt)
        WITH RECURSIVE numbers (n) AS (
            SELECT 1 UNION ALL SELECT n + 1 FROM numbers WHERE n < {RECENT_ROWS}
        )
        SELECT {SENDER}, CONCAT('recent ', n), 'other-server',
               NOW() - INTERVAL {RETENTION_DAYS} DAY + INTERVAL n HOUR
        FROM numbers;
    """)


def verify_timestamps(game, checks):
    game.query(f"INSERT INTO messages (playerID, message, server)"
               f" VALUES ({SENDER}, 'written by the game', 'this-server');")
    age_seconds = int(game.query(
        "SELECT TIMESTAMPDIFF(SECOND, sentAt, NOW()) FROM messages"
        " WHERE message = 'written by the game';"))
    checks.expect(0 <= age_seconds < 60, True,
                  "a row written without a time is stamped with the current time")


def verify_relay_read(game, checks):
    """The same read as chat.gsc's relay: newest lines of other servers, oldest first."""
    newest_before = int(game.query("SELECT MAX(messageID) FROM messages WHERE server = 'other-server';"))
    rows = game.query(f"""
        SELECT a.messageID
        FROM (SELECT messageID, playerID, message, getIgnoredBy(playerID) ignoredBy, server
              FROM messages
              WHERE server != 'this-server' AND messageID > 0
              ORDER BY messageID DESC
              LIMIT {RELAY_LINES_PER_POLL}) a
        INNER JOIN playerInformation b ON a.playerID = b.playerID
        ORDER BY a.messageID;
    """).splitlines()
    relayed_ids = [int(row) for row in rows]
    expected_ids = list(range(newest_before - RELAY_LINES_PER_POLL + 1, newest_before + 1))
    checks.expect(relayed_ids, expected_ids,
                  "the relay read returns the eight newest lines of other servers, oldest first")


def verify_pruning(game, checks):
    def remaining(prefix):
        return int(game.query(f"SELECT COUNT(*) FROM messages WHERE message LIKE '{prefix}%';"))

    checks.expect(int(game.query("SELECT pruneChatMessages();")), PRUNE_BATCH_ROWS,
                  "one call deletes one bounded batch of expired rows")
    checks.expect(remaining("expired"), EXPIRED_ROWS - PRUNE_BATCH_ROWS,
                  "expired rows beyond the batch wait for the next call")
    checks.expect(int(game.query("SELECT pruneChatMessages();")), EXPIRED_ROWS - PRUNE_BATCH_ROWS,
                  "the next call deletes the remaining expired rows")
    checks.expect(int(game.query("SELECT pruneChatMessages();")), 0,
                  "a call with nothing expired deletes nothing")
    checks.expect(remaining("recent"), RECENT_ROWS, "rows inside the 14 days are kept")
    checks.expect(remaining("written by the game"), 1, "the newly written row is kept")


def verify_direct_delete_denied(game, checks):
    try:
        game.query("DELETE FROM messages;")
    except RuntimeError as error:
        checks.expect("denied" in str(error).lower(), True,
                      "gameplay cannot delete chat rows except through pruneChatMessages")
    else:
        checks.expect(False, True,
                      "gameplay cannot delete chat rows except through pruneChatMessages")


def main():
    os.umask(0o077)
    name = "opencj-chat-retention-sql-" + uuid.uuid4().hex[:8]
    evidence = ROOT / "dev-tools/local" / name
    evidence.mkdir(parents=True)
    credentials = evidence / "mysql.env"
    credentials.write_text(
        "MYSQL_ROOT_PASSWORD=" + secrets.token_hex(24) + "\n"
        "MYSQL_DATABASE=openCJ_cod4\nMYSQL_USER=opencj\n"
        "MYSQL_PASSWORD=" + secrets.token_hex(24) + "\n"
    )
    checks = Checks()
    started = False
    try:
        start_database(name, credentials)
        started = True
        bootstrap = subprocess.run(
            [sys.executable, str(ROOT / "dev-tools/scripts/bootstrap-db.py"),
             "--container", name, "--confirm-empty"],
            capture_output=True, text=True,
        )
        (evidence / "bootstrap.log").write_text(bootstrap.stdout + bootstrap.stderr)
        if bootstrap.returncode:
            raise RuntimeError("Bootstrap failed; inspect " + str(evidence / "bootstrap.log"))
        with MySQL(name, "openCJ_cod4") as admin:
            seed_rows(admin)
        with MySQL(name, "openCJ_cod4", runtime=True) as game:
            verify_timestamps(game, checks)
            verify_relay_read(game, checks)
            verify_pruning(game, checks)
        with MySQL(name, "openCJ_cod4", runtime=True) as game:
            verify_direct_delete_denied(game, checks)
    finally:
        if started:
            subprocess.run(["docker", "rm", "-f", "-v", name], check=True, capture_output=True)
        credentials.unlink(missing_ok=True)
    print(f"CHAT RETENTION SQL COMPLETE: {checks.count} checks, {checks.failures} failures",
          flush=True)
    return 1 if checks.failures else 0


if __name__ == "__main__":
    sys.exit(main())
