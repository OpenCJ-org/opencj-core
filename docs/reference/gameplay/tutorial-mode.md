# Tutorial mode

The tutorial teaches new players the basics of CodJumper: a question on their
first spawn, tutorial mode, the [player guide](../ui/guide.md)'s lessons and a tour
of the screen. Tutorial mode only guides: runs stay normal runs and count like any
other.

Status: CoD4.

## First-connect introduction

A new account is asked "Are you familiar with the gameplay mechanics of CoD4
CodJumper?" on its first spawn (`opencj_tutorial_intro` menu). "No" switches
tutorial mode on and shows the lessons, then the tour. "Yes" goes on without them.
After either answer the guide shows its overview of OpenCJ to a new account.
Pending state is the saved `tutorialintro` setting: new accounts get it on,
answering switches it off, and closing the popup with Escape asks again on the
next connection (the overview waits until then). `!tutorialintro` shows the
introduction again on the next spawn. The popup dims the whole screen, also on
widescreen displays.

## Tutorial mode

The saved `tutorialmode` setting (`!tutorialmode [on/off]`, or the switch in the
tutorial menu). While it is on:

- The speedometer, the FPS wheel, jump stats and bounce hints are shown, whatever
  their own settings say. Their own settings are never changed: switching tutorial
  mode off shows them as the player set them.
- The player wears the green graduation-cap tutorial badge after the run badges in
  the run HUD and on the scoreboard, so other players see a learner. It marks the
  player, not the run.
- The lessons end with the tour.

## Tutorial menu

The green Tutorial button in the right column of the Escape menu opens
`opencj_tutorialmenu`: the tutorial mode switch, the lessons and the tour. The red
Assists button under it opens the [assists](assists.md), which make runs TAS runs
and are not part of the tutorial.

## Lessons

`!tutorial` and the tutorial menu show the [player guide](../ui/guide.md)'s lessons.
Their last pages set up FPS keys, point to other players and demos, and say what
tutorial mode does.

The FPS keys page offers two ways to have every FPS one key press away without
passing through another FPS on the way:

| Way | Keys |
| --- | --- |
| Two keys (most players) | `toggle com_maxfps 125 333` and `toggle com_maxfps 250 333` |
| One key for each FPS | `com_maxfps 125`, `com_maxfps 250` and `com_maxfps 333` |

The game client's `toggle` with a list of values sets the next value after the
current one, or the first when the current value is not in the list (its usage
message: "'toggle' with no arguments makes no sense for dvar"); CoD4x's own server
`toggle` only flips 0 and 1. So from 333 the first key gives 125 and the second 250,
and from 125 or 250 either key returns to 333 or goes straight to its own FPS.
Not yet checked in game.

## Tour of the screen

`server-gsc/opencj/tutorialtour.gsc`, the second view of the tutorial menu (one
precached menu name instead of two, see the
[client resource budgets](../client-resource-budgets.md)). One page per helper:
speedometer, FPS wheel, jump stats, run badges and bounce hints, with Back, Next and
Escape to skip. While the menu is open every HUD element that hides in menus is
hidden; each page shows only its own helper again, the way the scoreboard keeps the
bottom HUDs: the speedometer with a sample speed, jump stats with a sample jump, the
run badges also without a started run, and the FPS wheel and jump stats through
`opencj_tour_show`, which `hud.menu` checks. Bounce hints stay visible in menus
anyway. The explanation sits at the top centre, where no helper is drawn. The
end-of-map vote closes the tour. The tour needs tutorial mode, which shows every
helper it explains.

## Tutorial runs (removed)

Until 2026-12-17 the assists made runs tutorial runs (`playerRuns.tutorial`, save
flag 512). Only the maintainer and testers had played them; migration 043 deleted
them, with their saves, checkpoint statistics and labels, and dropped the column.
Save flag 512 is free again.

## Tests

The `player-guide` group covers the introduction, tutorial mode showing the helpers
without changing their settings, the tutorial menu switch, the lessons and the
tour's page flow; it does not draw the menus or the HUD, so the tour's layout and
the FPS keys need a check in game.
