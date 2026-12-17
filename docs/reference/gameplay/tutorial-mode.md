# Tutorial mode

The tutorial teaches new players the basics of CodJumper: a question on their
first spawn, the [player guide](../ui/guide.md)'s lessons, and the
[assists](assists.md) offered at their end. `!tutorial` shows the lessons and
then the assists menu again.

Status: CoD4.

## First-connect introduction

A new account is asked "Are you familiar with the gameplay mechanics of CoD4
CodJumper?" on its first spawn (`opencj_tutorial_intro` menu). "No" shows the
lessons, which end with the assists menu, every assist as the player left it
(off for a new account), so the player sees what is on offer without anything
being switched on for them. "Yes" goes on without them. After either answer the
guide shows its overview of OpenCJ to a new account.
Pending state is the saved `tutorialintro` setting: new accounts get it on,
answering switches it off, and closing the popup with Escape asks again on the
next connection (the overview waits until then). `!tutorialintro` shows the
introduction again on the next spawn.
The popup dims the whole screen, also on widescreen displays.

Until 2026-12-17 "No" led to a second popup that offered tutorial mode and
switched every assist on; assisted runs are TAS runs now.

## Tutorial runs

Until 2026-12-17 the assists made runs tutorial runs, stored with
`playerRuns.tutorial = 1` (migration 027) and save flag 512. No new run becomes
one, but a run continued from such a save stays one:

- It never counts for leaderboards, record notices, finish sounds or challenges:
  before a finish is recorded the run is marked in the database, and if that
  cannot be confirmed the finish is not recorded. Ranking queries require
  `tutorial = 0`.
- It is never recorded as a demo or clip, and the standard and hax settings
  never load it back.
- It shows a green graduation-cap "Tutorial" badge (`opencj_icon_fps_tutorial`,
  built by `client-mod/source/build_mode_icons.py`) in place of the FPS badge in
  the run HUD, the scoreboard and the runs board, and the runs board prefixes
  its name with a cyan `[Tutorial]`. Only the Any FPS filter lists it.
- Loading a save into a run takes the run's mode from the save; new runs are
  never tutorial runs.

## Tests

The `player-guide` group covers the introduction and the lessons; the
`assists` group covers old tutorial saves (see [assists](assists.md#tests)).
