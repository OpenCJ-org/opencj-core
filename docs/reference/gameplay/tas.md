# TAS mode

TAS (tool-assisted) is the run category for runs made with a bot, a TAS
launcher or any other tool that plays inputs for the player, including the
server's own [assists](assists.md) (Auto FPS and autostrafe). There is one TAS
category; the older name "hard TAS" means the same thing, and a planned
"soft TAS" was never built. Visual-only helpers that do not play inputs, such
as an FPS wheel HUD, do not make a run TAS.

TAS is an assisted mode with a violet badge. It never ranks among normal runs
and its results never reach Discord.

## The command

`!tas [on/auto/off]`, alias `!hardtas`.

| Command | Result |
| --- | --- |
| `!tas`, `!tas on` | Marks the current run as TAS. |
| `!tas auto` | Turns TAS auto on and marks the current run. |
| `!tas off` | Turns TAS auto off. It never removes a mark. |

`!tas` and `!tas on` only mark a run that is being played and scored: not
from spectator, in a paused or finished run, in the checkpoint editor or while
watching a demo. TAS launchers repeat these commands, so a command that changes
nothing (already marked, auto already on, auto already off on an unmarked run)
answers nothing. An unknown option is answered with the usage.

A marked run is TAS from that moment on: saves made afterwards carry save flag
256, and the run shows the TAS badge in the run HUD and scoreboard. No command
removes the mark. Without auto, loading a save from before the mark (one
without the flag) removes it, and a new run starts without it.

## TAS auto

TAS auto is the stored player setting `tasauto` (default off; `!tasauto on/off`
sets it directly). It stays on across maps and reconnects until `!tas off`.
While it is on:

- every new run starts as TAS;
- every load marks the run, whatever the save's flags, including the load that
  restores a run (`!rp`, `!runs <runID>`, the runs board) and the load that
  resumes a paused run;
- a restored run is marked even when its save could not be loaded;
- turning it on marks the current run, also a paused one or one watched from
  spectator. A finished run keeps the category it was stored with.

Turning auto off leaves the current run's mark. New runs then start without
TAS, and loads take the mark from the save again.

## Run category

`runFinished` stores the mark with the finish in `playerRuns.hardTAS`, and
`checkpointPassed` stores it per checkpoint in `checkpointStatistics.hardTAS`.
The columns keep the name they had when the mode was called hard TAS; existing
rows already hold the single TAS category, so the merge changed no stored data.

TAS runs are a separate category everywhere the easier modes are:

- Leaderboard and runs board: a **TAS** filter, excluded by default, and a TAS
  column. The website shows the default leaderboard, so it excludes TAS runs.
- Record announcements and checkpoint comparisons match the TAS flag exactly;
  finish sounds and shown records only compare against runs that used no more
  modes. Server records and first route finishes by TAS runs are announced in
  game but never on Discord.
- Challenges: mode bit 8. A challenge counts a TAS finish only when it allows
  that bit; a level reached that way is not announced on Discord.
- Demos: mode bit 8 in `demoRuns.modeMask`, shown as "TAS" in demo labels.

## Verification

`dev-tools/tests/tas-mode.gsc` covers the command and its alias through the
command registry, marks that no command removes, auto for new, loaded and
restored runs, auto from spectator, finished runs, `!tas off` and a stored auto
applied at login. Run it with:

```sh
python3 -B dev-tools/tests/run-demo-viewing-24.py mp_killhouse \
    --fixture dev-tools/tests/tas-mode.gsc --completion-marker "TAS MODE COMPLETE"
```
