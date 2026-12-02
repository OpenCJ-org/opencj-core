# Access, SQL from GSC, migrations and tests

## Read-only inspection

Resolve the database container of the intended installation first; do not
assume a name. From that installation's `dev-tools` directory with its Compose
variables set:

```sh
docker compose ps --status running --quiet db
```

It must resolve exactly one container. The private operator notes name the
development installation. Then use the existing client, which keeps the
password inside the container:

```python
import sys
sys.path.insert(0, "server-db/tools")
from mysql_session import MySQL

database = MySQL(container_name, "openCJ_cod4")
try:
    text = database.query("SELECT COUNT(*) FROM playerRuns WHERE finishcpID IS NOT NULL;")
finally:
    database.close()
```

- `query()` returns raw text: one line per row, tab-separated columns, `NULL`
  for nulls. Iterate `text.splitlines()`, not the string.
- End every statement with `;`. The client waits for a marker after the
  statement; without the terminator the next marker is parsed as SQL.
- The default identity is the database administrator inside the container
  (`runtime=True` selects the gameplay account). Stay read-only by discipline:
  `SELECT`, `SHOW`, `information_schema`.
- Pipe a script file to `python3 -B -` over SSH instead of inlining Python in
  shell quotes; quoting mistakes silently change SQL.
- Never print credential, token, address, installation or chat columns. Count,
  aggregate or select IDs and schema instead.

Useful schema queries: `information_schema.COLUMNS`, `KEY_COLUMN_USAGE`
(foreign keys), `STATISTICS` (indexes), `ROUTINES`, `PARAMETERS`, `TRIGGERS`,
and `SHOW CREATE FUNCTION name`.

## SQL from GSC

All game SQL goes through the native pool (four worker connections; details in
`docs/reference/database/sql-adapter.md`). Wrappers in
`server-gsc/opencj/mysql.gsc`:

| Wrapper | Use for |
| --- | --- |
| `mysqlAsyncRead(query)` | Required reads (2 s SELECT limit). |
| `mysqlAsyncWrite(query, key)` | Progress writes: saves, checkpoints, run create/resume/finish/archive. |
| `mysqlAsyncBackground(query, key)` | Uploads and maintenance. |
| `beginMenuRead`, `menuReadCurrent`, `mysqlAsyncMenuQuery` | Menu reads with request generations; stop rendering when the result is undefined or stale. |
| `beginTransaction`, `transactionBatch`, `transactionQuery`, `commitTransaction`, `rollbackTransaction`, `abandonTransaction` | Checkpoint-editor publication only: one connection, one editor transaction at a time. |
| `mysqlAsyncLongQuery*` | Statements assembled in parts (the pool's limit is 10 KiB per query). |

- **Ordering keys.** Writes with the same non-empty key run in acceptance order.
  Use the existing forms (`"run:" + runID`, player keys, per-upload keys) where
  order matters.
- **Ownership after waiting.** A wait returns after the player may have changed
  run, map or menu. Recheck (`runStorage::isCurrent(runID, instanceNumber)`,
  menu request tokens) before using the result; ignore obsolete replies.
- **Outcomes.** 0 success, 1 SQL error, 2 connection unavailable, 3 uncertain
  write (may have committed), 4 expired before running, 5 cancelled, 6 busy,
  7 invalid request. Do not retry writes blindly; report uncertain storage to
  the player honestly ("Could not confirm ...").
- **Values.** Results are strings: decode each row once into named fields with
  `int()`/`float()`. Text goes in as
  `dbStr(openCJ\mySQL::escapeString(value))`; numbers as `int(value)`.
  `dbStr` itself only adds quotes.
- **Layout.** Build embedded SQL so `SELECT`, `FROM`, `JOIN`, `WHERE`,
  `GROUP BY` and `ORDER BY` start their own string lines (R1). The SQL
  extraction tests (`query-extraction-unit`) parse GSC queries, so keep literals
  simple: no SQL hidden in variables built far away.
- **Capacity.** 512 jobs in total, 64 menu reads; GSC collects 64 results per
  50 ms. Do not issue per-frame queries or unbounded loops of queries.
- `!sqlstats` (uber) shows pool health while testing.

## Migrations

- File: `server-db/migrations/NNN-short-name.sql`, the next number, never
  reused. Start with `--` comments explaining the change, its effect on
  existing rows and anything irreversible.
- Use `DELIMITER //` around routines and triggers, as the existing migrations
  do. Keep DDL additive where possible; MySQL DDL commits implicitly, so a
  failure halfway leaves the ledger at `applying` for manual reconciliation.
- Tooling: `python3 tools/migrate.py status|apply --container "$DB_CONTAINER"
  --confirm-database openCJ_cod4` from `server-db`. `adopt-020` is only for a
  verified legacy database without a ledger. Changed checksums of applied files
  are refused: do not edit them.
- Empty development database: `dev-tools/scripts/bootstrap-db.py` (see
  `docs/setup/development.md`); it refuses non-empty databases.
- New tables: decide gameplay grants in `server-db/tools/runtime_access.py`
  (`WRITABLE_TABLES`, `INSERT_ONLY_TABLES`, `DELETABLE_TABLES`) and website
  reads in `web/tools/grant_web_access.py` (`WEB_READABLE_TABLES`). Gameplay
  never gets DDL, migration-ledger writes or deletes of history.
- Historical values stay as they were (checkpoint times, save state, paid
  prices, awarded points). Do not "backfill" them from current values.

## Website

`web/opencj_web/database.py` reads with its own account and table allowlist. It
shows the default competitive leaderboard: any FPS, `tutorial = 0` and no
any%, hard TAS or old school runs, only active finish checkpoints. A new run
category or a ranking rule must be mirrored there and in its `web-unit` tests.

## Tests

| Change | Groups |
| --- | --- |
| Schema, grants, bootstrap, backup | `database-bootstrap`, `database-volume` |
| Routes, challenges, shop, finish ranking | `feature-sql`, `notification-sql` |
| Permissions, bans, mutes, admin codes, logins | `permissions-sql`, `admin-codes-sql`, `login-tokens-sql`, `permissions-unit` |
| Chat retention | `chat-retention-sql` |
| Saves, pool, demo and clip transfer, editor transactions | `sql-adapter`, `checkpoint-publication` |
| Clip views | `demo-view-sql` |
| Query cost and growth | `capacity`; query comparison fixtures in `query_sql.py` / `query-equivalence.py` |
| SQL text in GSC | `query-extraction-unit` (portable) |

`python3 -B dev-tools/scripts/test.py list <group>` prints the command,
prerequisites and effects. Integration groups need a separate Compose project
and volume, synthetic data, and clean up what they create. Report exactly which
groups ran; a portable pass is not a database pass.
