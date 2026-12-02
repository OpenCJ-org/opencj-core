# Where a run mode is wired

Built from the old school change (72 files) and the places that handle hard TAS
and tutorial today. Check every row for a new or changed mode. Search for an
existing mode's name (`oldSchool`, `hardTAS`, `tutorial`, `anyPct`) to find
places this list missed, and add them here.

## Mode state and lifecycle (server-gsc/opencj)

| Place | What to do |
| --- | --- |
| `<mode>.gsc` (model: `oldschool.gsc`, `tas.gsc`, `tutorial.gsc`) | Per-player state, `isXRun()`, command or setting, temporary versus marked logic, `storeFinishCategory` when `runFinished` does not write the column. |
| `events/init.gsc`, `playerconnected.gsc` | Register the module and reset per-player state. |
| `events/onruncreated.gsc`, `onrunstopped.gsc`, `onrunresumed.gsc`, `onrunrestored.gsc` | New runs start without a mark; stopping or resetting ends temporary state; resuming rechecks allowances. |
| `events/spawnplayer.gsc`, `spawnspectator.gsc` | Reapply engine state after spawn (the engine forgets per-player jump height on spawn); spectating ends temporary state. |
| `events/loadposition.gsc` | Apply the save flag first, recheck allowances after the load has moved the player (`beginLoad` / `onLoadPosition`). |
| `events/checkpointschanged.gsc`, `checkpointpublish.gsc` | Recheck allowances when the route changes under a player. |
| `events/runfinished.gsc`, `playerruns.gsc` (`onRunFinished`, `finishSettings`) | Capture the category at the finish, store it before `runFinished`, refuse the finish when the store fails. |
| `saveposition.gsc` | New save flag name and value (next free power of two), `createFlags`, getter. |
| `cheating.gsc`, `playerruns.gsc` `modeDetectionActive` | Assisted states that pause scoring. |
| `fps.gsc`, `fpsregistration.gsc` | FPS modes only: detection, no-downgrade rule, load-back. |

## Checkpoint allowance (only if sections can allow the mode)

| Place | What to do |
| --- | --- |
| `checkpoints.gsc` | Read the column with the checkpoint, add `nextAllowsX()` using the next-checkpoint rule. |
| `checkpointcreation.gsc` | Editor toggle (`!cp <name>`), property panel line, draft row field (append a new field; older drafts default to off). |
| `checkpointpublish.gsc`, `checkpointmigration.gsc`, `checkpointnetwork.gsc`, `checkpointreset.gsc` | Publish, migrate, network and reset the field with the other checkpoint properties. |
| `docs/reference/checkpoints/editor.md` | Document the toggle and draft field. |

## Rankings, records and comparisons

| Place | Rule |
| --- | --- |
| `menus/board_base.gsc`, `menus/leaderboard.gsc`, `menus/runsboard.gsc` | Filter setting (`lbfilter...`, `rnfilter...`), excluded by default for easier modes, query condition and a column. |
| `recordnotices.gsc` | `category()` label and every query: exact match on the new flag; `tutorial = 0`. |
| `finishsounds.gsc`, `showrecords.gsc` | Compare against runs that used the same or fewer modes (`<=`). |
| `statistics.gsc`, `checkpointPassed` | Decide whether per-checkpoint statistics need the flag (ele, any% and hard TAS are stored there; old school and tutorial are not). |
| `challenges.gsc` | New challenge mode bit (same numbers as demo bits), `allowedModes` / `requiredModes` checks, mode icons. |
| `web/opencj_web/database.py`, `web/opencj_web/templates/` | Website leaderboard shows the competitive default; exclude the mode there. |
| `discord.gsc` callers (`recordnotices.gsc`, `challenges.gsc`) | Discord is public: assisted and unranked results are never sent. See `opencj-discord`. |

## Demos

| Place | What to do |
| --- | --- |
| `demorecording.gsc` | Next `level.demoModes` bit (1 any%, 2 elevators, 4 halfbeat, 8 hard TAS, 16 old school). |
| `demos.gsc` | Include it in `modeMask`, candidate selection and `runModeLabel` (short label such as "OS"). |
| Tutorial-like modes | Do not record at all if the mode never ranks. |

## Display

| Place | What to do |
| --- | --- |
| `huds/hudruninfo.gsc` | Badge in the run HUD (only for a marked run). |
| `scoreboard.gsc`, `client-mod/cod4/ui_mp/opencj_scoreboard.menu` | Scoreboard badge value and drawing. |
| `client-mod/cod4/ui_mp/scriptmenus/opencj_board_filters.inc`, `opencj_leaderboard.menu`, `opencj_runsboard.menu` | Filter button and column. |
| `client-mod/assets/mode-icons/` (README, manifest, contact sheet), `client-mod/source/build_mode_icons.py`, `client-mod/source/cod4/source_data/opencj_icons.gdt`, texture source, `cod4/images`, `cod4/materials`, `cod4/mod.csv` | Badge material: easier modes use the shared amber colour. Needs a client build and a resource budget entry. |
| `docs/reference/client-resource-budgets.md` | Record the new material. |

## Database (see opencj-database)

- Migration adding `playerRuns.<mode>` (and `checkpoints.<mode>` for an
  allowance), `TINYINT NOT NULL DEFAULT 0`, `ALGORITHM=INSTANT`, with a comment
  that existing runs keep the default.
- Redefine `runFinished` or `checkpointPassed` only if the category must be
  written there; otherwise store it from the game before the finish.
- Save flags are also hard-coded in SQL functions; check them when adding one.

## Commands, settings and docs

- Command or setting registration and help text; the row in
  `server-gsc/settings_and_commands.csv`.
- `docs/reference/gameplay/<mode>.md`, `docs/reference/database/data-model.md`,
  `docs/reference/ui/notifications.md`, `docs/README.md` index.
- Engine changes for movement (old school needed the engine to start jumps with
  the player's own height): see `opencj-engine`, separate engine commit and
  gitlink update.

## Tests

- A focused fixture like `dev-tools/tests/old-school.gsc`, registered in
  `dev-tools/tests/catalogue.json` and `docs/development/testing.md`.
- Update the shared fixtures that build run rows: `sql_run_fixture.py`,
  `query_sql.py`, `query-equivalence.py`, `challenge-awards.py`,
  `record-notices-72.py`, `finish-sounds.py`, `notifications-72.gsc`,
  `boards.gsc`, `checkpoint-reset.gsc`, `query-capacity-menu.gsc`.
- Groups to run: the new focused group, `notification-sql`, `feature-sql`,
  `notifications-engine`, `focused-gsc`, `checkpoint-engine` for allowances,
  `web-unit` for the website.
