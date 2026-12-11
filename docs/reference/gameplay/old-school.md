# Old school mode

Old school raises a player's jump height from the server's `jump_height`
(39 by default) to 64, the value stock CoD4 old school mode uses. OpenCJ already
turns jump slowdown and fall damage off for everyone, so the height is the only
difference. It is an easier mode, like elevators, any% and halfbeat, and uses the
same amber badge color.

## The command

`!oldschool [on/off]`, alias `!os`, while playing (not as a spectator or while
watching a demo). Without an argument it toggles.

| Situation when turned on | Result |
| --- | --- |
| The next checkpoint allows old school | Temporary old school |
| No scored run: no run, paused (noclip, speed mode), finished, or in the checkpoint editor | Temporary old school |
| Anywhere else | The run is marked old school |

**Temporary** old school does not mark the run and shows no badge. The player can
turn it off again. It ends when:

- a checkpoint is reached whose next checkpoint does not allow it;
- a paused run resumes in a section that does not allow it;
- a save is loaded whose section does not allow it (a load into an allowing
  section keeps it);
- a new run starts, the run is reset or stopped, or the player goes to spectator.

A **marked** run is old school from that moment on: saves made afterwards carry
save flag 1024, and the run shows the old school badge in the run HUD and
scoreboard. Like [TAS](tas.md), `!os off` cannot remove it; loading a save from before
the mark (one without the flag) or resetting the run does. New runs always start
without old school, even when the previous run had it.

The next-checkpoint rule matches the elevator allowance: alternative areas of
one checkpoint share the allowance. At a route split where one branch allows it,
temporary old school is allowed but pending: reaching another branch than the
allowing one marks the run old school (see the
[checkpoint editor](../checkpoints/editor.md) for the shared split rule).

## Checkpoint allowance

Each checkpoint has an old school allowance, off by default, stored in
`checkpoints.oldschool`. In the [checkpoint editor](../checkpoints/editor.md),
`!cp allow os` (or `!cp allow oldschool`) toggles it for the selected checkpoint,
like the other allowances, which have no keypad keys either. The property panel shows
"Allow old school to here": it covers the jump that lands on that checkpoint. A draft row writes the allowance as a ninth field after the
platform and height fields; older drafts without it keep the allowance off.

## Run category

The game stores `playerRuns.oldschool` just before it records a finish, from the
run's state at that moment, and refuses the finish if that write fails. A finish
that was already recorded keeps its category.

Old school runs are a separate category everywhere the other easier modes are:

- Leaderboard and runs board: an **Oldschool** filter, excluded by default, and an
  old school column. The website shows the default leaderboard, so it excludes
  old school runs too.
- Record announcements and checkpoint comparisons match the old school flag
  exactly; finish sounds only compare against runs that used no more modes.
- Challenges: mode bit 16. A challenge counts an old school finish only when it
  allows that bit; no challenge does yet.
- Demos: mode bit 16 in `demoRuns.modeMask`, shown as "OS" in demo labels.

## Movement and the engine

The engine method `setJumpHeight` sets the player's own height on the server and
sends it to the client, which predicts jumps with the height it was last sent.
The game sends the normal height explicitly when old school ends, because
`setJumpHeight(0)` would restore the server value but send the client 0.
The engine clears a player's own height on every spawn, so the game sends it
again after each spawn. The engine must start jumps with the player's own height
(cod4x-server commit "Start jumps with the player's own jump height"); before
that change only the height limits used it and an old school jump still peaked
at 39 units.

## Verification

`dev-tools/tests/old-school.gsc` covers draft storage, the next-checkpoint rule,
the command's temporary and marked outcomes, loads, run changes, spectating and
a real client's jump peak (39 normally, 64 in old school, back to 39 in a new
run). Run it with:

```sh
python3 -B dev-tools/tests/run-demo-viewing-24.py mp_killhouse \
    --fixture dev-tools/tests/old-school.gsc --completion-marker "OLD SCHOOL COMPLETE"
```
