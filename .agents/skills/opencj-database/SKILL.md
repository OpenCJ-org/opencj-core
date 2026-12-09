---
name: opencj-database
description: Read, query, change or reason about the OpenCJ MySQL database (openCJ_cod4) - what every table and column means, the stored functions, procedures and triggers, how GSC reaches SQL through the asynchronous pool, safe read-only inspection, migrations, gameplay and website grants, historical-data protections, and the data behind runs, checkpoints, routes, saves, demos, clips, challenges, the shop, accounts, permissions, bans, mutes and chat. Use for schema questions, writing or reviewing SQL in GSC or tools, adding columns or tables, data investigations and SQL tests. Also use opencj-coding-guidelines for code.
---

# OpenCJ database

One MySQL schema, `openCJ_cod4` (`openCJ_cod2` for CoD2), shared by every game
server of an installation and read by the website. The game reaches it only
through the native asynchronous pool; the database enforces most rules itself
with stored functions, triggers and limited grants.

Read `opencj-coding-guidelines` and the current core instructions first. SQL is
first-party code: R1 (one clause per line in embedded SQL), R7 (decode rows into
named values at the boundary), R11/R12 (uncertain writes, stale replies) and R14
(anything that ranks or rewards) all apply.

## Hard rules

- **Never print or copy credentials, login tokens, admin codes, IP addresses,
  installation IDs, chat lines or other player records** into chat, files,
  commits or tests. Query counts and schema, not people. Use synthetic data in
  fixtures; keep any real query output private and out of the checkout.
- **Inspect read-only.** Only `SELECT`, `SHOW` and `information_schema` queries
  on an installation's database. Writes, migrations and grants are operations
  for a disposable test database or an explicit, user-approved maintenance step
  (see `docs/operations/database.md`).
- **Never touch a live gameplay database for tests.** Integration runners pick a
  separate Compose project and volume; see the test guide.
- **Never edit an applied migration.** Every change is a new numbered migration.

## References

- [references/tables.md](references/tables.md): every table and view, grouped
  by area, with what each column means, keys, links and who writes it.
- [references/routines.md](references/routines.md): stored functions,
  procedures and triggers, their result codes and which GSC calls them.
- [references/access-and-change.md](references/access-and-change.md):
  read-only inspection, SQL from GSC (pool lanes, keys, escaping, outcomes),
  migrations, grants, website access, tests and pitfalls.

Maintained human docs (read the relevant one, keep it current):
`docs/reference/database/` (data model, route identity, save integrity, SQL
adapter, demo publication, query performance), `docs/operations/database.md`
(backups, migrations, grants, protections), `docs/reference/permissions.md`,
`docs/reference/gameplay/rewards.md`.

## Source map

- Migrations: `server-db/migrations/NNN-name.sql` (applied in order by
  `server-db/tools/migrate.py`, recorded in `schemaMigrations`).
- Bootstrap export: `server-db/exports/openCJ_cod4.sql`. It is the starting
  point for an empty database, not the current schema; migrations come after it.
- Tools: `server-db/tools/mysql_session.py` (persistent client, credentials stay
  in the container), `migrate.py`, `runtime_access.py` (gameplay grants),
  `manage-name-rules.py` (private name policy), `geoip/`.
- Website grants: `web/tools/grant_web_access.py`; website queries:
  `web/opencj_web/database.py`.
- Game side: `server-gsc/opencj/mysql.gsc` (wrappers), feature files that build
  queries; native pool `server-ext/mysql_async_pool.cpp`, GSC bridge
  `server-ext/gsc_custom_mysql.cpp`.
- Tests: catalogue groups `database-bootstrap`, `feature-sql`,
  `notification-sql`, `permissions-sql`, `admin-codes-sql`, `login-tokens-sql`,
  `chat-retention-sql`, `demo-view-sql`, `sql-adapter`, `capacity`,
  `query-extraction-unit`, `database-client-unit` (`python3 -B
  dev-tools/scripts/test.py list <group>`).

## Workflow for a schema change

1. Read the tables and routines it touches here and in the live schema
   (`information_schema`, read-only). The export and old migrations show
   history, not the present.
2. Write the next numbered migration. Start with comments that say why, what
   existing rows get, and what can no longer be undone. Prefer additive changes
   (`ADD COLUMN ... DEFAULT ..., ALGORITHM=INSTANT`); redefine a routine with
   `DROP ... IF EXISTS` + `CREATE` in the new migration rather than editing the
   old one. Never rewrite historical values to fit a new meaning.
3. Keep grants consistent: a table the game must write goes into
   `runtime_access.py` (`WRITABLE_TABLES`, `INSERT_ONLY_TABLES`,
   `DELETABLE_TABLES`); a table the website reads goes into
   `WEB_READABLE_TABLES`. Deletions of history stay impossible for gameplay.
4. Update the GSC readers and writers, the website query if it ranks or lists
   runs, the data-model docs and the tests that build synthetic rows
   (`dev-tools/tests/sql_run_fixture.py`, `query_sql.py`).
5. Run `database-bootstrap` (fresh schema plus repeat run) and the feature
   groups the change touches, in a disposable installation. Report what ran.
6. Deployment applies migrations with `migrate.py apply` after a verified
   backup, with gameplay stopped; that is an operator step, not part of a code
   change.

## Easy to get wrong

- A finished run's time, RPG count and load count shown on boards come from the
  `checkpointStatistics` row of its finish checkpoint, not from `playerRuns`.
- Rankings must exclude `tutorial = 1`; competitive defaults also exclude any%,
  elevators, halfbeat, TAS (column `hardTAS`) and old school. See `opencj-run-modes`.
- `dbStr()` only adds quotes. Escape text first:
  `dbStr(openCJ\mySQL::escapeString(value))`; wrap numbers in `int()`.
- A lost reply to a write is outcome 3 (uncertain): it may have committed. Do
  not retry blindly; check state or use the existing receipts.
- `playerRuns.instanceNumber` is the run's ownership generation; a reply for an
  older instance must be ignored (`runStorage::isCurrent`).
- Save flags are a bitmask shared with stored functions; never renumber them.
- Permission bits are permanent; never renumber or reuse one (see
  `opencj-chat-commands`).
- Awarded challenges and purchased shop items are deactivated, never deleted.
