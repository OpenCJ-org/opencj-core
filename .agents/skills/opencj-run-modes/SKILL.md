---
name: opencj-run-modes
description: Add, change, review or explain OpenCJ run modes and run categories - FPS modes (125, standard/mix, hax), elevators, any%, halfbeat, TAS, old school, tutorial and any new easier or assisted mode - and how a mode is wired through settings and commands, checkpoint allowances, saves and loads, finishes, leaderboards and the runs board, record notices, finish sounds, challenges, demos, the run HUD and scoreboard, Discord and the website, with the competitive-integrity (R14) rules that keep easier modes out of normal rankings. Use before touching anything that decides or shows a run's category. Also use opencj-coding-guidelines for code.
---

# OpenCJ run modes

A run's **category** is its FPS mode plus a set of mode flags. Leaderboards,
records, challenges and demos compare runs only within a category, and the
competitive defaults hide every easier mode. A mode that is missed in one
place lets an easier run count as a normal run, or splits a category so a
record is announced twice. That is an R14 failure, so a mode change is
complete only when every place in [references/wiring.md](references/wiring.md)
has been checked.

Read `opencj-coding-guidelines` (R14 in particular) and the core
instructions first. For SQL use `opencj-database`; for the commands and
settings that switch a mode use `opencj-chat-commands`; for movement effects
of a mode use `cj-movement-mechanics`; for its badge use `opencj-menus` and
the client build reference.

## Current modes

| Mode | Stored as | How it is set | Kind |
| --- | --- | --- | --- |
| FPS 125 / standard / hax | `FPSMode` `125`, `mix`, `hax` (runs, saves, statistics, demos) | Detected from reported FPS, average frame time and fast frames; only moves up; `!standard` / `!hax` off loads back instead, or restarts the run when there is no save | Category axis |
| Elevators | `ele`; save flag 32; demo bit 2 | `!ele` setting; checkpoint `elevate` allows it without marking | Easier |
| Any% | `anyPct`; save flag 64; demo bit 1 | Set by skipping a checkpoint or changing route | Easier |
| Halfbeat | `hb`; save flag 128; demo bit 4 | `!allowhalfbeat` setting; correction otherwise | Easier |
| TAS | `hardTAS` column (one TAS category; the old name stays); save flag 256; demo bit 8 | `!tas` (alias `!hardtas`) marks the run until an earlier save is loaded; `!tas auto` (stored setting `tasauto`) marks every new, loaded and restored run until `!tas off`, which never unmarks | Assisted (never on Discord) |
| Old school | `oldschool`; save flag 1024; demo bit 16 | `!oldschool`/`!os`; temporary where the next checkpoint allows it, otherwise marks the run | Easier |
| Tutorial | `tutorial`; save flag 512 | Any of five assist settings on (`!tutorial` menu: autofps, autostrafe, rpgboost, bounceboost, easierbounce), fixed when a run is created; each assist works in tutorial runs while its setting is on | Never ranks, no demos, no challenges |
| Cheating / paused | save flags 1, 2, 4 | noclip, speed mode, teleport, paused run, blocking platforms | Not a category: such play cannot finish |

The reference pages are `docs/reference/gameplay/fps-modes.md`,
`old-school.md`, `tas.md`, `tutorial-mode.md` and `docs/reference/ui/fps-history.md`.

## Rules that hold for every mode

1. **Server decides.** The mode state lives on the server; client commands
   only request it. Check eligibility (playing, not spectating, not in a demo
   or the editor, allowed by the next checkpoint) on the server.
2. **Marks stick.** Once a run is marked it stays marked for the rest of that
   run; only loading a save made before the mark removes it (the save flag
   carries the state). New runs start unmarked unless the mode is a run-level
   choice like tutorial.
3. **Saves carry it.** Every flag that changes a category has a save flag;
   loading applies the save's flags before anything rechecks allowances.
4. **Store before the finish ranks.** A category column that `runFinished`
   does not write is stored by the game just before the finish, and a failed
   store refuses the finish (`playerruns.gsc` `onRunFinished`). A finish that
   was already recorded keeps its category.
5. **Exact match for records, "no more modes" for comparisons.** Record
   notices and checkpoint comparisons match every flag exactly; finish sounds
   and show-records compare against runs that used the same or fewer modes;
   competitive defaults require every easier flag to be 0 and `tutorial = 0`.
6. **Allowances are per section.** A checkpoint allowance (`elevate`,
   `oldschool`, double RPG) applies to the section leading to that checkpoint;
   alternative areas share it. Every allowed use stays pending
   (`splitexceptions.gsc`, save flags 2048/4096/8192) until the next checkpoint
   contact; a checkpoint other than an allowing next one (another split branch, a
   skip, another route) applies the normal consequence before any finish is stored.
   At a split one branch's allowance may be used on these terms.
7. **Never renumber** a save flag, demo mode bit or challenge mode bit; they
   are stored and repeated in SQL.
8. **Display-only helpers are normal play.** A HUD that only shows
   information (speedometer, FPS wheel, RPG angle) never marks a run: injected
   visual tools cannot be detected either (agreed 2026-12-09). Anything that
   changes inputs, FPS or movement is a mode and follows these rules.

## Workflow for a new mode

1. Write the rules first: what turns it on and off, whether it is temporary or
   marks the run, which checkpoints may allow it, how loads, resets, new runs,
   spectating, the editor, demos and paused runs affect it, and whether it is
   easier, assisted or unranked. Agree them with the user before coding.
2. Add a module like `server-gsc/opencj/oldschool.gsc`: state per player,
   command or setting, event hooks (`events/*.gsc`), `storeFinishCategory` if
   the column is not written by `runFinished`.
3. Walk [references/wiring.md](references/wiring.md) top to bottom and change
   or consciously skip each place; list skipped places in the handoff.
4. Add a migration for the run column (and checkpoint allowance if any), the
   save flag, the demo/challenge bit, the board filter setting, the badge
   material and the docs page.
5. Test with a focused fixture modelled on `dev-tools/tests/old-school.gsc`,
   plus the SQL groups for records and challenges. Include abuse cases: turn
   the mode off after marking, load across the mark, reconnect, switch runs,
   finish while a store fails.
