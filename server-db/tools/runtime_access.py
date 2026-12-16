#!/usr/bin/env python3
"""Apply reviewed gameplay privileges; migrations continue using the admin account."""

import argparse
import re
from mysql_session import MySQL

WRITABLE_TABLES = {
    "checkpointAreas",
    "checkpointBrothers",
    "checkpointConnections",
    "checkpointRoutes",
    "checkpointSectionColors",
    "checkpointStatistics",
    "checkpoints",
    "routes",
    "mapids",
    "mapMappers",
    "mappers",
    "demoRuns",
    "demoChunks",
    "demoClipSessions",
    "demoClips",
    "demoClipChunks",
    "playerRuns",
    "playerSaves",
    "playerSettings",
    "playerIgnore",
    "playerNamePreferences",
    "runLabels",
    "challenges",
    "shopCatalog",
    "messages",
    "gameServers",
}
INSERT_ONLY_TABLES = {"challengeCompletions", "mapPlays"}
# Columns gameplay updates with its own SQL. Everything else in these tables,
# playerInformation.permissions above all, changes only through routines.
COLUMN_UPDATE_TABLES = {
    "playerInformation": ("lastIP", "lastClientID"),
}
# Tables gameplay reads only in part: the unlock reads an admin code's salt and
# lockout, never its hash (tryAdminUnlock compares that inside the database).
COLUMN_SELECT_TABLES = {
    "adminCodes": ("playerID", "clientID", "salt", "lockedUntil"),
}
# Tables gameplay never reads: login token hashes, which only the login
# routines (getPlayerID, createNewAccount) use.
NO_SELECT_TABLES = {"playerLogin"}
# Routines only the database owner runs. Both accept a NULL actor meaning the
# owner at the SQL console; gameplay calls issueAdminCodeByAdmin and
# revokeAdminCodesByAdmin (migration 041), which refuse a NULL actor.
OWNER_ONLY_ROUTINES = {"issueAdminCode", "revokeAdminCodes"}
DELETABLE_TABLES = {
    "checkpointAreas",
    "checkpointBrothers",
    "checkpointConnections",
    "checkpointRoutes",
    "demoRuns",
    "demoClips",
    "demoClipSessions",
    "playerSettings",
    "playerIgnore",
}



def quote_identifier(value):
    return chr(96) + value.replace(chr(96), chr(96) * 2) + chr(96)


def quote_literal(value):
    return "'" + value.replace("\\", "\\\\").replace("'", "''") + "'"


def validate_account_privileges(db, account, grantee):
    """Refuse accounts whose broader rights would bypass the reviewed table policy."""
    global_privileges = db.query(f"""
        SELECT PRIVILEGE_TYPE
        FROM information_schema.USER_PRIVILEGES
        WHERE GRANTEE = {grantee} AND PRIVILEGE_TYPE <> 'USAGE';
        """)
    if global_privileges:
        raise RuntimeError(
            "Runtime account has global permissions; review them before narrowing schema permissions"
        )
    unsafe_routines = db.query(f"""
        SELECT ROUTINE_NAME
        FROM information_schema.ROUTINES
        WHERE ROUTINE_SCHEMA = DATABASE()
          AND (SECURITY_TYPE <> 'DEFINER' OR DEFINER = {quote_literal(account + '@%')});
        """)
    if unsafe_routines:
        raise RuntimeError("Review routine definers before narrowing runtime permissions")


def revoke_existing_grants(db, databases, account, principal, grantee):
    """Remove old schema, table and routine grants before rebuilding the current policy."""
    schema_patterns = db.query(f"""
        SELECT DISTINCT TABLE_SCHEMA
        FROM information_schema.SCHEMA_PRIVILEGES
        WHERE GRANTEE = {grantee};
        """).splitlines()
    for pattern in schema_patterns:
        database_name = pattern.replace("\\_", "_").replace("\\%", "%")
        if database_name in databases:
            db.query(
                f"REVOKE ALL PRIVILEGES ON {quote_identifier(pattern)}.* FROM {principal};"
            )

    # Removing table/routine grants too prevents obsolete permissions from surviving a rerun.
    for database in databases:
        revoke_column_grants(db, database, principal, grantee)
        table_names = db.query(f"""
            SELECT DISTINCT TABLE_NAME
            FROM information_schema.TABLE_PRIVILEGES
            WHERE TABLE_SCHEMA = {quote_literal(database)} AND GRANTEE = {grantee};
            """).splitlines()
        for table_name in table_names:
            qualified_table = quote_identifier(database) + "." + quote_identifier(table_name)
            db.query(f"REVOKE ALL PRIVILEGES ON {qualified_table} FROM {principal};")

        routine_rows = db.query(f"""
            SELECT Routine_name, Routine_type
            FROM mysql.procs_priv
            WHERE Db = {quote_literal(database)}
              AND User = {quote_literal(account)} AND Host = '%';
            """).splitlines()
        for row in routine_rows:
            routine_name, routine_kind = row.split("\t")
            qualified_routine = quote_identifier(database) + "." + quote_identifier(routine_name)
            db.query(
                f"REVOKE ALL PRIVILEGES ON {routine_kind} {qualified_routine} FROM {principal};"
            )


def revoke_column_grants(db, database, principal, grantee):
    """Remove column grants one by one, so a rerun does not rely on how REVOKE ALL treats them."""
    rows = db.query(f"""
        SELECT TABLE_NAME, PRIVILEGE_TYPE, GROUP_CONCAT(COLUMN_NAME)
        FROM information_schema.COLUMN_PRIVILEGES
        WHERE TABLE_SCHEMA = {quote_literal(database)} AND GRANTEE = {grantee}
        GROUP BY TABLE_NAME, PRIVILEGE_TYPE;
        """).splitlines()
    for row in rows:
        table_name, privilege, column_list = row.split("\t")
        qualified_table = quote_identifier(database) + "." + quote_identifier(table_name)
        columns = ", ".join(quote_identifier(column) for column in column_list.split(","))
        db.query(f"REVOKE {privilege} ({columns}) ON {qualified_table} FROM {principal};")


def column_privilege(privilege, columns):
    """A column grant as SQL, columns sorted so the same policy always reads the same."""
    column_list = ", ".join(quote_identifier(column) for column in sorted(columns))
    return privilege + " (" + column_list + ")"


def table_names(db):
    return db.query("""
        SELECT TABLE_NAME
        FROM information_schema.TABLES
        WHERE TABLE_SCHEMA = DATABASE();
        """).splitlines()


def gameplay_privileges(db, database):
    """Every privilege the gameplay account gets, by grant scope.

    Scopes are `database`.`table` or FUNCTION/PROCEDURE `database`.`routine`;
    privileges are SQL text such as "SELECT" or "UPDATE (`lastClientID`, `lastIP`)".
    Gameplay reads every table and view except login tokens and admin code hashes,
    so reads are granted per table instead of on the schema. A table added by a
    later migration is readable once the policy is applied again; setup does that
    after migrating. Setup's grant check compares the account with this result.
    """
    privileges_by_scope = {}

    def add(scope, privilege):
        privileges_by_scope.setdefault(scope, set()).add(privilege)

    def table_scope(table_name):
        return quote_identifier(database) + "." + quote_identifier(table_name)

    for table_name in table_names(db):
        if table_name in NO_SELECT_TABLES:
            continue
        if table_name in COLUMN_SELECT_TABLES:
            readable_columns = COLUMN_SELECT_TABLES[table_name]
            add(table_scope(table_name), column_privilege("SELECT", readable_columns))
        else:
            add(table_scope(table_name), "SELECT")
    for table_name, columns in COLUMN_UPDATE_TABLES.items():
        add(table_scope(table_name), column_privilege("UPDATE", columns))
    for table_name in WRITABLE_TABLES | INSERT_ONLY_TABLES:
        add(table_scope(table_name), "INSERT")
        if table_name in WRITABLE_TABLES:
            add(table_scope(table_name), "UPDATE")
    for table_name in DELETABLE_TABLES:
        add(table_scope(table_name), "DELETE")

    routine_rows = db.query("""
        SELECT ROUTINE_NAME, ROUTINE_TYPE
        FROM information_schema.ROUTINES
        WHERE ROUTINE_SCHEMA = DATABASE();
        """).splitlines()
    for row in routine_rows:
        routine_name, routine_kind = row.split("\t")
        if routine_name in OWNER_ONLY_ROUTINES:
            continue
        add(routine_kind + " " + table_scope(routine_name), "EXECUTE")
    return privileges_by_scope


def grant_gameplay_permissions(db, database, principal):
    """Give gameplay its reviewed read and write rights and the routines it may call."""
    for scope, privileges in sorted(gameplay_privileges(db, database).items()):
        db.query(f"GRANT {', '.join(sorted(privileges))} ON {scope} TO {principal};")


def apply_policy(db, database, account="opencj", readonly_database=None):
    """Replace runtime grants while holding the maintenance lock until this session closes.

    Grant statements do not roll back together. A failure stops this operation;
    correct its cause and reapply the complete policy before resuming gameplay.
    """
    if not re.fullmatch(r"[A-Za-z0-9_]+", account):
        raise ValueError("Invalid runtime account")
    principal = quote_literal(account) + "@'%'"
    grantee = quote_literal("'" + account + "'@'%'")
    validate_account_privileges(db, account, grantee)
    if db.query("SELECT GET_LOCK('opencj:migrate:" + database + "',0);") != "1":
        raise RuntimeError("Another database maintenance session is active")

    databases = {database}
    if readonly_database:
        databases.add(readonly_database)
    revoke_existing_grants(db, databases, account, principal, grantee)
    grant_gameplay_permissions(db, database, principal)
    if readonly_database:
        schema_pattern = quote_identifier(readonly_database.replace("_", "\\_"))
        db.query(f"GRANT SELECT ON {schema_pattern}.* TO {principal};")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--container", default="opencj-dev-db-1")
    parser.add_argument("--database", default="openCJ_cod4")
    parser.add_argument("--readonly-database")
    parser.add_argument("--confirm-database", required=True)
    args = parser.parse_args()
    if args.confirm_database != args.database:
        parser.error("Confirmation must match database")
    with MySQL(args.container, args.database) as db:
        apply_policy(db, args.database, readonly_database=args.readonly_database)
    print("Runtime permissions applied; no credentials changed.")


if __name__ == "__main__":
    main()
