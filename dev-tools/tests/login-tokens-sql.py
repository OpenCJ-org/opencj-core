#!/usr/bin/env python3
"""Exercise hashed login tokens and the installation log in a disposable MySQL.

Bootstraps an empty schema with every migration. It then rebuilds the layout from
before migrations 034 and 035 with synthetic rows and runs those two migration files
again, to prove that existing accounts keep logging in and existing installations
count as known. Finally it uses the gameplay account as the game does. Does not
run the engine or the GSC login code.
"""

from pathlib import Path
import hashlib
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
MIGRATIONS = ROOT / "server-db/migrations"

LEGACY_ACCOUNT = 101
OTHER_LEGACY_ACCOUNT = 102
# Includes the signed 32-bit limits, which the game can produce.
LEGACY_TOKEN = (1, -2, 2147483647, -2147483648)
OTHER_LEGACY_TOKEN = (5, 6, 7, 8)
LEGACY_INSTALLATION = "1111111111"
NEW_TOKEN = (11, 22, 33, 44)
UNKNOWN_TOKEN = (9, 9, 9, 9)
MISSING_PLAYER = 999


class Checks:
    def __init__(self):
        self.count = 0
        self.failures = 0

    def expect(self, actual, expected, scenario):
        self.count += 1
        passed = actual == expected
        if not passed:
            self.failures += 1
        print(f"LOGIN TOKENS SQL {int(passed)}: {scenario} (expected {expected!r}, got {actual!r})",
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


def token_hash(token):
    """The stored form documented in migration 034, computed outside the database."""
    return hashlib.sha256(":".join(str(part) for part in token).encode()).hexdigest()


def token_arguments(token):
    return ", ".join(str(part) for part in token)


def rebuild_legacy_layout(admin):
    """Undo migrations 034 and 035 on the empty schema and add rows as they were stored before."""
    first, second = LEGACY_TOKEN, OTHER_LEGACY_TOKEN
    admin.query(f"""
        DROP TABLE playerInstallations;
        DELETE FROM playerLogin;
        ALTER TABLE playerLogin
            DROP INDEX login_token_hash,
            DROP COLUMN tokenHash,
            ADD COLUMN uid1 INT NOT NULL,
            ADD COLUMN uid2 INT NOT NULL,
            ADD COLUMN uid3 INT NOT NULL,
            ADD COLUMN uid4 INT NOT NULL,
            ADD UNIQUE KEY uid1_uid2_uid3_uid4 (uid1, uid2, uid3, uid4);
        INSERT INTO playerInformation (playerID, playerName, lastClientID)
        VALUES ({LEGACY_ACCOUNT}, 'LegacyOne', '{LEGACY_INSTALLATION}'),
               ({OTHER_LEGACY_ACCOUNT}, 'LegacyTwo', NULL);
        INSERT INTO playerLogin (playerID, uid1, uid2, uid3, uid4)
        VALUES ({LEGACY_ACCOUNT}, {token_arguments(first)}),
               ({OTHER_LEGACY_ACCOUNT}, {token_arguments(second)});
    """)


def convert_legacy_layout(admin, container):
    """Run the two migration files on the legacy layout, then restore gameplay's access.

    Replacing a routine drops the grants on it, as in a real upgrade, where the
    runtime permissions are reapplied after migrating.
    """
    rebuild_legacy_layout(admin)
    admin.query((MIGRATIONS / "034-login-token-hashes.sql").read_text())
    admin.query((MIGRATIONS / "035-player-installations.sql").read_text())
    subprocess.run(
        [sys.executable, str(ROOT / "server-db/tools/runtime_access.py"),
         "--container", container, "--confirm-database", "openCJ_cod4"],
        check=True, capture_output=True,
    )


def verify_conversion(admin, game, checks):
    checks.expect(admin.query(
        "SELECT GROUP_CONCAT(COLUMN_NAME ORDER BY ORDINAL_POSITION) FROM information_schema.COLUMNS"
        " WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'playerLogin';"),
        "playerID,tokenHash", "the token numbers themselves are no longer stored")
    checks.expect(admin.query(f"SELECT tokenHash FROM playerLogin WHERE playerID = {LEGACY_ACCOUNT};"),
                  token_hash(LEGACY_TOKEN), "an existing token is stored as its documented hash")
    checks.expect(game.query(f"SELECT getPlayerID({token_arguments(LEGACY_TOKEN)});"),
                  str(LEGACY_ACCOUNT), "an existing account still logs in with its token")
    checks.expect(game.query(f"SELECT getPlayerID({token_arguments(OTHER_LEGACY_TOKEN)});"),
                  str(OTHER_LEGACY_ACCOUNT), "a second existing account keeps its own token")
    checks.expect(game.query(
        f"SELECT recordPlayerInstallation({LEGACY_ACCOUNT}, '{LEGACY_INSTALLATION}');"), "0",
        "an installation in use before the migration counts as known")


def verify_accounts(game, admin, checks):
    accounts_before = int(game.query("SELECT COUNT(*) FROM playerInformation;"))
    new_account = game.query(f"SELECT createNewAccount({token_arguments(NEW_TOKEN)}, 'NewPlayer');")
    checks.expect(new_account.isdigit(), True, "a new token creates an account")
    checks.expect(game.query(f"SELECT getPlayerID({token_arguments(NEW_TOKEN)});"), new_account,
                  "the new account logs in with its token")
    checks.expect(admin.query(f"SELECT tokenHash FROM playerLogin WHERE playerID = {new_account};"),
                  token_hash(NEW_TOKEN), "a new token is stored as its documented hash")
    checks.expect(game.query(f"SELECT getPlayerID({token_arguments(UNKNOWN_TOKEN)});"), "NULL",
                  "an unknown token belongs to no account")
    checks.expect(game.query(f"SELECT createNewAccount({token_arguments(NEW_TOKEN)}, 'Copy');"),
                  "NULL", "a token already in use creates no second account")
    checks.expect(int(game.query("SELECT COUNT(*) FROM playerInformation;")), accounts_before + 1,
                  "the refused account leaves nothing behind")
    return new_account


def verify_installations(game, checks, account):
    def record(player_id, installation_sql):
        return int(game.query(f"SELECT recordPlayerInstallation({player_id}, {installation_sql});"))

    checks.expect(record(account, "'2222222222'"), 1, "an account's first installation is recorded")
    checks.expect(record(account, "'2222222222'"), 0, "the same installation is known afterwards")
    checks.expect(record(account, "'3333333333'"), 2,
                  "a further installation is reported as new")
    checks.expect(record(account, "'3333333333'"), 0, "and is known from then on")
    checks.expect(record(account, "''"), 0, "a login without an installation ID records nothing")
    checks.expect(record(account, "NULL"), 0, "a missing installation ID records nothing")
    checks.expect(record(MISSING_PLAYER, "'2222222222'"), -4, "a missing account is reported")
    checks.expect(int(game.query(
        f"SELECT COUNT(*) FROM playerInstallations WHERE playerID = {account};")), 2,
        "each installation is stored once")


def verify_token_hashes_hidden(game, checks):
    try:
        game.query("SELECT tokenHash FROM playerLogin;")
    except RuntimeError as error:
        checks.expect("denied" in str(error).lower(), True,
                      "gameplay cannot read login token hashes; only the login functions do")
    else:
        checks.expect(False, True,
                      "gameplay cannot read login token hashes; only the login functions do")


def verify_direct_writes_denied(game, checks):
    try:
        game.query("DELETE FROM playerInstallations;")
    except RuntimeError as error:
        checks.expect("denied" in str(error).lower(), True,
                      "gameplay cannot change the installation log except through the function")
    else:
        checks.expect(False, True,
                      "gameplay cannot change the installation log except through the function")


def main():
    os.umask(0o077)
    name = "opencj-login-tokens-sql-" + uuid.uuid4().hex[:8]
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
            convert_legacy_layout(admin, name)
        with MySQL(name, "openCJ_cod4") as admin:
            with MySQL(name, "openCJ_cod4", runtime=True) as game:
                verify_conversion(admin, game, checks)
        with MySQL(name, "openCJ_cod4") as admin:
            with MySQL(name, "openCJ_cod4", runtime=True) as game:
                new_account = verify_accounts(game, admin, checks)
                verify_installations(game, checks, new_account)
        with MySQL(name, "openCJ_cod4", runtime=True) as game:
            verify_direct_writes_denied(game, checks)
        with MySQL(name, "openCJ_cod4", runtime=True) as game:
            verify_token_hashes_hidden(game, checks)
    finally:
        if started:
            subprocess.run(["docker", "rm", "-f", "-v", name], check=True, capture_output=True)
        credentials.unlink(missing_ok=True)
    print(f"LOGIN TOKENS SQL COMPLETE: {checks.count} checks, {checks.failures} failures",
          flush=True)
    return 1 if checks.failures else 0


if __name__ == "__main__":
    sys.exit(main())
