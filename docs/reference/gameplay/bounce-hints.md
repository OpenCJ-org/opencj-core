# Bounce hints

Route editors can mark the bounce a jump should use. Players then see a small
floating icon at that spot while the checkpoint the jump lands on is their next
checkpoint, in the route's color. It is guidance only: nothing checks that a run
used the bounce, and no run, record or ranking depends on it.

A checkpoint without bounce spots asks for nothing. If the bounce ever becomes
a requirement, it must keep that rule: only a jump into a checkpoint with spots
must end in a real bounce on one of their faces (any of them); jumps into
checkpoints without spots stay free, so a route can be marked bit by bit.

## For players

- `!bouncehints [on/off]` shows or hides the icons (on by default).
- The icon is a world-space sprite at the bounce spot, not an edge marker: it is
  only drawn while the spot is in view. Up close it has a world size (16 units)
  and shrinks with distance; beyond 1000 units it keeps that apparent size. At a route split every next checkpoint's
  spots are shown (at most four icons).
- Icons are hidden while not in a run, after finishing, in any%, in the
  checkpoint editor, while spectating and during demo playback.

## For route editors

Bounce spots belong to the checkpoint the bounce leads to, like the
[allowances](../checkpoints/editor.md) ("to here"):

| Command | Effect |
| --- | --- |
| `!cp bounce` | Add the bounce face under the crosshair |
| `!cp bounce last` | Add the face of your own latest real bounce, at the middle of that face; repeat it after bouncing on another face to add more |
| `!cp bounce clear` | Remove all spots of the checkpoint |

Confirm applies the change, Undo reverts it, and the panel shows
"Bounce spots to here". A spot must be on a bounce face of the map itself
(steeper than walkable ground, normal z from 0.3 to 0.7); moving parts are not
supported. At most four spots per checkpoint. The editor draws each spot as an
orange cross with a line to the checkpoint.

A spot stores a point on the face and the face's normal. The face's extent is
not stored: it follows from the map's geometry at that point. "Your latest real
bounce" is the latest bounce that `CodeCallback_PlayerBounced` reported (not a
weak hop or a slide); the engine keeps it per player as `getLastBounce()`.

## Storage

- Drafts: one `b` entry per spot after the checkpoint's areas in the area field,
  `bx,y,z;nx,ny,nz`. Rows without spots are unchanged.
- Database: `checkpointAreas.bounceSpots` (migration 040), copied onto every area
  of the checkpoint like `allowDoubleRPG`; NULL means no spots. Publishing,
  migration, reset and shared-route comparison treat spots as a checkpoint
  requirement; migration still matches checkpoints by place, so adding spots
  keeps checkpoint IDs.
- Client: the icon is `client-mod/assets/bounce-hint`
  (`client-mod/source/build_bounce_hint.py`).
