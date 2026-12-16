#!/usr/bin/env python3
"""Exercise the admin code functions in a disposable, network-isolated MySQL.

Bootstraps an empty schema with every migration, seeds synthetic accounts, then
calls issueAdminCodeByAdmin, revokeAdminCodesByAdmin and tryAdminUnlock through the
gameplay account, as the game does, and issueAdminCode(NULL, ...) as the database
owner. Proves who may issue a code, the code's shape and stored hash, that a code
belongs to one account on one game installation, and that wrong codes cause
lockouts that double, and who may revoke codes. Also proves the gameplay account
cannot act as the owner, call the owner's functions or read the stored hashes.
Does not run the engine or the GSC unlock code.
"""

from pathlib import Path
import hashlib
import os
import re
import secrets
import subprocess
import sys
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "server-db/tools"))
from mysql_session import MySQL

READY_TIMEOUT_SECONDS = 90

# Permission bits from docs/reference/permissions.md.
UBER = 1 << 0
KICK = 1 << 7

UBER_ADMIN = 1
MODERATOR = 2
PLAIN_PLAYER = 3
NEVER_LOGGED_IN = 4
MISSING_PLAYER = 999
UBER_INSTALLATION = "1111111111"
MODERATOR_INSTALLATION = "2222222222"
OTHER_INSTALLATION = "3333333333"

CODE_PATTERN = re.compile(r"[2-9][a-hjkmnp-z2-9]{7}")
WRONG_HASH = "0" * 64
FIRST_LOCKOUT_SECONDS = 2 * 60
SECOND_LOCKOUT_SECONDS = 4 * 60
# Allowance for the time between the database's clock readings in one check.
CLOCK_TOLERANCE_SECONDS = 5


class Checks:
    def __init__(self):
        self.count = 0
        self.failures = 0

    def expect(self, actual, expected, scenario):
        self.count += 1
        passed = actual == expected
        if not passed:
            self.failures += 1
        print(f"ADMIN CODES SQL {int(passed)}: {scenario} (expected {expected!r}, got {actual!r})",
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


def seed_accounts(admin):
    admin.query(f"""
        INSERT INTO playerInformation (playerID, playerName, permissions, lastIP, lastClientID)
        VALUES
            ({UBER_ADMIN}, 'UberAdmin', {UBER}, '203.0.113.1', '{UBER_INSTALLATION}'),
            ({MODERATOR}, 'Moderator', {KICK}, '203.0.113.2', '{MODERATOR_INSTALLATION}'),
            ({PLAIN_PLAYER}, 'PlainPlayer', 0, '203.0.113.3', '4444444444'),
            ({NEVER_LOGGED_IN}, 'NeverLoggedIn', {KICK}, NULL, NULL);
    """)


def code_hash(salt, code):
    """The stored hash as documented in migration 033, computed outside the database."""
    return hashlib.sha256(f"{salt}:{code}".encode()).hexdigest()


def stored_code(session, player_id, installation):
    row = session.query(
        f"SELECT CONCAT(salt, ' ', codeHash) FROM adminCodes"
        f" WHERE playerID = {player_id} AND clientID = '{installation}';")
    salt, stored_hash = row.split(" ")
    return salt, stored_hash


def lock_seconds(session, player_id, installation):
    return int(session.query(
        f"SELECT COALESCE(TIMESTAMPDIFF(SECOND, UTC_TIMESTAMP(), lockedUntil), 0)"
        f" FROM adminCodes WHERE playerID = {player_id} AND clientID = '{installation}';"))


def is_denied(container, query):
    """True when MySQL refuses the query to the gameplay account for lack of a privilege.

    A failed query closes its session, so each check uses a session of its own.
    """
    with MySQL(container, "openCJ_cod4", runtime=True) as game:
        try:
            game.query(query)
        except RuntimeError as error:
            return "denied" in str(error).lower()
    return False


def verify_issuing(game, admin, checks):
    def issue(actor, target):
        return game.query(f"SELECT issueAdminCodeByAdmin({actor}, {target});")

    owner_code = admin.query(f"SELECT issueAdminCode(NULL, {UBER_ADMIN});")
    checks.expect(bool(CODE_PATTERN.fullmatch(owner_code)), True,
                  "the database owner issues a code of eight unambiguous characters, digit first")
    salt, stored_hash = stored_code(admin, UBER_ADMIN, UBER_INSTALLATION)
    checks.expect(stored_hash, code_hash(salt, owner_code),
                  "only the documented salted hash of the code is stored")
    checks.expect(admin.query(f"SELECT COUNT(*) FROM adminCodes WHERE codeHash = '{owner_code}'"
                              f" OR salt = '{owner_code}';"), "0",
                  "the code itself is not stored")
    checks.expect(issue("NULL", UBER_ADMIN), "-1",
                  "the gameplay account cannot issue a code as the database owner")
    checks.expect(game.query(f"SELECT salt FROM adminCodes WHERE playerID = {UBER_ADMIN};"), salt,
                  "the gameplay account reads the salt the unlock needs")

    moderator_code = issue(UBER_ADMIN, MODERATOR)
    checks.expect(bool(CODE_PATTERN.fullmatch(moderator_code)), True,
                  "an uber-admin issues a code for a player who holds permissions")
    checks.expect(issue(MODERATOR, MODERATOR), "-1", "a moderator cannot issue codes")
    checks.expect(issue(UBER_ADMIN, MISSING_PLAYER), "-4", "a missing account is reported")
    checks.expect(issue(UBER_ADMIN, PLAIN_PLAYER), "-9",
                  "no code is issued for an account without permissions")
    checks.expect(issue(UBER_ADMIN, NEVER_LOGGED_IN), "-10",
                  "no code is issued before the account's game installation is known")
    return owner_code, moderator_code


def verify_unlocking(game, admin, checks, moderator_code):
    def attempt(player_id, installation, submitted_hash):
        return int(game.query(
            f"SELECT tryAdminUnlock({player_id}, '{installation}', '{submitted_hash}');"))

    salt, _ = stored_code(admin, MODERATOR, MODERATOR_INSTALLATION)
    right_hash = code_hash(salt, moderator_code)

    checks.expect(attempt(MODERATOR, OTHER_INSTALLATION, right_hash), -1,
                  "the right code from another game installation is refused")
    checks.expect(attempt(UBER_ADMIN, UBER_INSTALLATION, right_hash), 0,
                  "one account's code does not unlock another account")
    admin.query(f"UPDATE adminCodes SET failedAttempts = 0 WHERE playerID = {UBER_ADMIN};")

    checks.expect(attempt(MODERATOR, MODERATOR_INSTALLATION, WRONG_HASH), 0,
                  "a wrong code is refused")
    checks.expect(attempt(MODERATOR, MODERATOR_INSTALLATION, WRONG_HASH), 0,
                  "a second wrong code is refused")
    checks.expect(lock_seconds(game, MODERATOR, MODERATOR_INSTALLATION), 0,
                  "two wrong codes do not start a lockout")
    checks.expect(attempt(MODERATOR, MODERATOR_INSTALLATION, WRONG_HASH), 0,
                  "a third wrong code is refused")
    first_lockout = lock_seconds(game, MODERATOR, MODERATOR_INSTALLATION)
    checks.expect(FIRST_LOCKOUT_SECONDS - CLOCK_TOLERANCE_SECONDS <= first_lockout
                  <= FIRST_LOCKOUT_SECONDS, True,
                  "the third wrong code starts a two-minute lockout")
    checks.expect(attempt(MODERATOR, MODERATOR_INSTALLATION, right_hash), -2,
                  "during a lockout even the right code is refused")

    # Let the lockout pass without waiting for it.
    admin.query(f"UPDATE adminCodes SET lockedUntil = UTC_TIMESTAMP() - INTERVAL 1 SECOND"
                f" WHERE playerID = {MODERATOR};")
    for _ in range(3):
        attempt(MODERATOR, MODERATOR_INSTALLATION, WRONG_HASH)
    second_lockout = lock_seconds(game, MODERATOR, MODERATOR_INSTALLATION)
    checks.expect(SECOND_LOCKOUT_SECONDS - CLOCK_TOLERANCE_SECONDS <= second_lockout
                  <= SECOND_LOCKOUT_SECONDS, True,
                  "three more wrong codes double the lockout to four minutes")

    admin.query(f"UPDATE adminCodes SET lockedUntil = UTC_TIMESTAMP() - INTERVAL 1 SECOND"
                f" WHERE playerID = {MODERATOR};")
    checks.expect(attempt(MODERATOR, MODERATOR_INSTALLATION, right_hash.upper()), 1,
                  "after the lockout the right code unlocks, whatever the hash's letter case")
    checks.expect(admin.query(f"SELECT CONCAT(failedAttempts, ' ', lockedUntil IS NULL)"
                              f" FROM adminCodes WHERE playerID = {MODERATOR};"), "0 1",
                  "a correct code forgets the wrong attempts")


def verify_replacement(game, admin, checks, moderator_code):
    for _ in range(3):
        game.query(f"SELECT tryAdminUnlock({MODERATOR}, '{MODERATOR_INSTALLATION}', '{WRONG_HASH}');")
    new_code = game.query(f"SELECT issueAdminCodeByAdmin({UBER_ADMIN}, {MODERATOR});")
    salt, stored_hash = stored_code(admin, MODERATOR, MODERATOR_INSTALLATION)
    checks.expect(stored_hash, code_hash(salt, new_code), "a new code replaces the previous one")
    checks.expect(lock_seconds(game, MODERATOR, MODERATOR_INSTALLATION), 0,
                  "a new code clears the lockout")
    checks.expect(int(game.query(
        f"SELECT tryAdminUnlock({MODERATOR}, '{MODERATOR_INSTALLATION}',"
        f" '{code_hash(salt, moderator_code)}');")), 0, "the replaced code no longer unlocks")

    # A second installation gets its own code and leaves the first one valid.
    admin.query(f"UPDATE playerInformation SET lastClientID = '{OTHER_INSTALLATION}'"
                f" WHERE playerID = {MODERATOR};")
    other_code = game.query(f"SELECT issueAdminCodeByAdmin({UBER_ADMIN}, {MODERATOR});")
    other_salt, _ = stored_code(admin, MODERATOR, OTHER_INSTALLATION)
    checks.expect(int(game.query(
        f"SELECT tryAdminUnlock({MODERATOR}, '{OTHER_INSTALLATION}',"
        f" '{code_hash(other_salt, other_code)}');")), 1,
        "a code issued after logging in from a second installation unlocks there")
    checks.expect(int(game.query(
        f"SELECT tryAdminUnlock({MODERATOR}, '{MODERATOR_INSTALLATION}',"
        f" '{code_hash(salt, new_code)}');")), 1,
        "the first installation's code keeps working")


def verify_revoking(game, admin, checks):
    def revoke(actor, target):
        return int(game.query(f"SELECT revokeAdminCodesByAdmin({actor}, {target});"))

    def codes_of(player_id):
        return int(admin.query(f"SELECT COUNT(*) FROM adminCodes WHERE playerID = {player_id};"))

    checks.expect(revoke(MODERATOR, UBER_ADMIN), -1, "a moderator cannot revoke codes")
    checks.expect(revoke(UBER_ADMIN, UBER_ADMIN), -6, "nobody revokes their own codes")
    checks.expect(revoke(UBER_ADMIN, MISSING_PLAYER), -4, "a missing account is reported")
    checks.expect(codes_of(MODERATOR), 2, "the moderator has a code for each installation")
    checks.expect(revoke(UBER_ADMIN, MODERATOR), 2,
                  "an uber-admin revokes a player's codes for every installation")
    checks.expect(codes_of(MODERATOR), 0, "revoked codes are gone")
    checks.expect(int(game.query(
        f"SELECT tryAdminUnlock({MODERATOR}, '{MODERATOR_INSTALLATION}', '{WRONG_HASH}');")), -1,
        "after revoking, no code can be tried")
    checks.expect(revoke(UBER_ADMIN, MODERATOR), 0, "revoking again finds nothing")
    checks.expect(game.query(f"SELECT permissions FROM playerInformation"
                             f" WHERE playerID = {MODERATOR};"), str(KICK),
                  "revoking codes leaves the stored permissions untouched")
    checks.expect(revoke("NULL", UBER_ADMIN), -1,
                  "the gameplay account cannot revoke codes as the database owner")
    checks.expect(int(admin.query(f"SELECT revokeAdminCodes(NULL, {UBER_ADMIN});")), 1,
                  "the database owner can revoke an uber-admin's code")


def verify_direct_access_denied(container, checks):
    checks.expect(is_denied(container, "UPDATE adminCodes SET failedAttempts = 0, lockedUntil = NULL;"),
                  True, "gameplay cannot change admin codes except through the functions")
    checks.expect(is_denied(container, f"SELECT issueAdminCode(NULL, {UBER_ADMIN});"), True,
                  "the gameplay account cannot call the owner's issueAdminCode")
    checks.expect(is_denied(container, f"SELECT revokeAdminCodes(NULL, {UBER_ADMIN});"), True,
                  "the gameplay account cannot call the owner's revokeAdminCodes")
    checks.expect(is_denied(container, "SELECT codeHash FROM adminCodes;"), True,
                  "the gameplay account cannot read stored code hashes")


def main():
    os.umask(0o077)
    name = "opencj-admin-codes-sql-" + uuid.uuid4().hex[:8]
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
            seed_accounts(admin)
            with MySQL(name, "openCJ_cod4", runtime=True) as game:
                _, moderator_code = verify_issuing(game, admin, checks)
                verify_unlocking(game, admin, checks, moderator_code)
                verify_replacement(game, admin, checks, moderator_code)
                verify_revoking(game, admin, checks)
        verify_direct_access_denied(name, checks)
    finally:
        if started:
            subprocess.run(["docker", "rm", "-f", "-v", name], check=True, capture_output=True)
        credentials.unlink(missing_ok=True)
    print(f"ADMIN CODES SQL COMPLETE: {checks.count} checks, {checks.failures} failures",
          flush=True)
    return 1 if checks.failures else 0


if __name__ == "__main__":
    sys.exit(main())
