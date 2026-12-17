# Tutorial mode

The tutorial teaches new players the basics of CodJumper: a question on their
first spawn, tutorial mode, the [player guide](../ui/guide.md)'s lessons, "Your
helpers" and tasks to practise each lesson. Tutorial mode only guides: runs stay
normal runs and count like any other.

Status: CoD4.

## First-connect introduction

A new account is asked "Are you familiar with the gameplay mechanics of CoD4
CodJumper?" on its first spawn (`opencj_tutorial_intro` menu). "No" switches
tutorial mode on and shows the lessons, then "Your helpers". "Yes" goes on without
them. After either answer the guide shows its overview of OpenCJ to a new account.
Pending state is the saved `tutorialintro` setting: new accounts get it on,
answering switches it off, and closing the popup with Escape asks again on the
next connection (the overview waits until then). `!tutorialintro` shows the
introduction again on the next spawn. The popup dims the whole screen, also on
widescreen displays.

## Tutorial mode

The saved `tutorialmode` setting (`!tutorialmode [on/off]`, or the switch in the
tutorial menu). While it is on:

- Starting it (the introduction, the tutorial menu's switch or
  `!tutorialmode on`) turns the speedometer, the strafe trainer, jump stats and
  bounce hints on, as the player's own settings. The strafe trainer takes the FPS
  wheel's place, since they share the screen strip. A helper the player then turns
  off stays off, also after a reconnect, until tutorial mode is started again.
  Switching tutorial mode off leaves the helpers as they are.
- The task tracker takes the place of the checkpoint records (top right), see
  [Tasks](#tasks).
- The player wears the green graduation-cap tutorial badge after the run badges in
  the run HUD and on the scoreboard, so other players see a learner. It marks the
  player, not the run.
- The lessons end with "Your helpers".

## Tutorial menu

The green Tutorial button in the right column of the Escape menu opens
`opencj_tutorialmenu`. Left: the tutorial mode switch, the lessons and "Your
helpers". Right: the tasks (count, the current task with How to do it, which opens
the lessons on its page, and Skip task, and every task, done ones in green and the
current one in yellow), and Start tasks over, which asks once more before it forgets
every done and skipped task. The buttons that open the guide close the Escape menu
too. The
red Assists button under it opens the [assists](assists.md), which make runs TAS
runs and are not part of the tutorial.

## Lessons

`!tutorial` and the tutorial menu show the [player guide](../ui/guide.md)'s lessons.
Their last pages set up FPS keys, point to other players and demos, and say what
comes next.

The FPS keys page offers two ways to have every FPS one key press away without
passing through another FPS on the way:

| Way | Keys |
| --- | --- |
| Two binds (recommended, in green) | `toggle com_maxfps 125 333` and `toggle com_maxfps 250 333` |
| One key for each FPS | `com_maxfps 125`, `com_maxfps 250` and `com_maxfps 333` |

The game client's `toggle` with a list of values sets the next value after the
current one, or the first when the current value is not in the list (its usage
message: "'toggle' with no arguments makes no sense for dvar"); CoD4x's own server
`toggle` only flips 0 and 1. So from 333 the first key gives 125 and the second 250,
and from 125 or 250 either key returns to 333 or goes straight to its own FPS.
Not yet checked in game.

## Your helpers

`server-gsc/opencj/tutorialhelpers.gsc` and its own menu, `opencj_helpers`. One page
per helper: speedometer, strafe trainer, FPS wheel, jump stats, run badges and the
task tracker, with Back, Next and Escape to close. Bounce hints have a page too, but
it is left out of the list until they are finished. While the menu is open every HUD
element that hides in menus is hidden; each page shows only its own helper again,
the way the scoreboard keeps the bottom HUDs: the speedometer with a sample speed,
jump stats with a sample jump, the run badges also without a started run, and the
strafe trainer, FPS wheel, jump stats and task tracker through
`opencj_helpers_show`, which `hud.menu` checks. The strafe trainer and the FPS wheel
share the strip under the crosshair and show a sample strip whether or not they are
on: the trainer green under the aim with "GOOD" (its own updates pause and it moves
the compass north meanwhile, so the minimap hides), the wheel its W+D strip. Closing
the page puts both back as they were. The menu darkens the screen around the
helper's box and turns the client's FPS counter (`cg_drawfps`) off; it keeps the
value in the archived `opencj_helpers_drawfps` and restores it on close, or when the
main menu or the Escape menu opens after a disconnect or crash skipped the close.
The explanation sits at the top centre, where no helper is drawn. The end-of-map
vote closes it. It needs tutorial mode.

## Tasks

`server-gsc/opencj/tutorialtasks.gsc`. Practice for the lessons, checked from what
the player does on any map. The current task is the first in the list not done; a
task done early (any order) counts too. Doing a level of a family counts for its
lower levels (strafe 75% counts for 60% and 40%).

| Task | Done when |
| --- | --- |
| Save and load | Three loads after a save |
| Load an earlier save | Use + Fire loads an earlier save, after two saves |
| Sprint into a jump | A takeoff within 200 ms of the last frame the engine reported sprinting (`isSprinting()`); jumping ends a sprint |
| Reach a checkpoint, 3 checkpoints | Checkpoints passed in the run |
| Strafe jump (40%), better (60%), strong (75%) | Jump stats efficiency of a jump |
| Bounce | A real bounce (not a weak hop or slide) |
| Switch strafes | Two or more strafes in one jump at 40% or more |
| Use 333 and 250 | The run's FPS mode becomes standard (or hax) |
| Switch FPS in the air | An FPS change between takeoff and landing |
| A quarter, half, three quarters of the route | Share of the route's checkpoints passed |
| RPG jump | An RPG from 500 ms before to 300 ms after the takeoff, and a peak at least 12 units above a plain jump at the takeoff FPS (46.4 at 333, 41.6 at 250, 41.3 at 125) |
| RPG bounce, quick RPG bounce | An RPG at most 200 ms (quick: 32 ms) after the bounce |
| High bounce | Jump stats show 80% or more of the possible bounce height |
| Finish the route | A finish |

Tips, at most one of a kind per minute, each with the hint sound: an RPG before the
bounce ("the bounce took its push away"), a late RPG bounce ("firing even sooner
pushes you higher"), an RPG jump not at 333 ("If you use 333 FPS, your RPG jumps
reach higher") and the 20th load of one save ("Stuck on this jump? Type !demo ...").

Progress is stored per account (`playerTutorialTasks`, migration 045) by task key;
the order lives only in the game, so a new task can go anywhere in the list.
Skipping a task stores it like a done one. Start tasks over deletes the player's
rows (`resetTutorialTasks`, migration 046).

The task tracker (`hud.menu` "OpenCJ task tracker", client dvar
`opencj_task_tracker`) shows "Task n of N", the title, the task's text and the best
attempt so far for measured tasks, where the checkpoint records are; the records
give way while it shows. With every task done the records return.

### Sounds

Synthesized by `client-mod/source/build_tutorial_sounds.py` (OpenCJ's own work, no
third-party audio), aliases in `client-mod/cod4/soundaliases/opencj_tutorial.csv`:

| Alias | When |
| --- | --- |
| `opencj_tutorial_hint` | A tip |
| `opencj_tutorial_task_new` | The next task, after one was done |
| `opencj_tutorial_task_done` | A task done (not when skipped) |
| `opencj_tutorial_best` | A new best attempt at the current task |
| `opencj_tutorial_complete` | Every task done |

## Tutorial runs (removed)

Until 2026-12-17 the assists made runs tutorial runs (`playerRuns.tutorial`, save
flag 512). Only the maintainer and testers had played them; migration 044 deleted
them, with their saves, checkpoint statistics and labels, and dropped the column.
Save flag 512 is free again.

## Tests

The `player-guide` group covers the introduction, tutorial mode showing the helpers
without changing their settings, the tutorial menu switch, the lessons and "Your
helpers" page flow (`guide.gsc`), and the tasks (`tutorial-tasks.gsc`): unique keys,
the family rule, the current task, each check through its event handler, the stuck
tip, the tracker and skipping. Neither draws the menus or the HUD, plays sounds or
drives real movement, so the layout, the FPS keys, the sounds and the takeoff and
RPG jump checks need a check in game.
