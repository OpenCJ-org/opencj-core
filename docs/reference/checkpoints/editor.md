# Checkpoint editor

The editor supports published routes, alternative landing areas, moving-platform
references and saved drafts. Inspect detected geometry before confirming it.
Checkpoint data and earned player history must survive editor changes.

## Access

Use the [fresh setup or upgrade procedure](../../setup/development.md) to bring the
database to the complete recorded migration set before using the editor.
Restarting a database does not apply migrations.

A logged-in account needs the `cpedit` [permission](../permissions.md) for
checkpoint editing. Grant it in game with `!permissions grant <player> cpedit`.
CPC is disabled for every account on `mp_ocj_builder`. That map uses its own shared
jump editor. On other maps the same account permission applies on development and
installed servers alike.
Use matching native code, scripts and compiled client assets; the current
property panel uses client UI assets.
See [native/script deployment](../../development/native-scripts.md).

## Checkpoint actions and draft actions

`!cp` operates on checkpoints inside the open draft: select, detect, confirm,
geometry and properties. `!cpc` manages the draft: open, list, save, stop, test,
finalize, reset, rename, split and merge. Both retain the same `cpedit` access.

Use `!cpc open <route> [#RRGGBB]` to create or continue a draft. A route name by
itself is no longer a command. Bare `!cp`, bare `!cpc`, and either command followed
by `help` show guidance without closing the editor. Unknown actions and the wrong
prefix report the correct syntax without changing the draft. Existing `!cp next`
and `!cp previous` bindings still work; `!checkpoint` remains an alias of `!cp`.
`!cpc publish` remains an alias of `!cpc finalize`.

For custom navigation binds, use `say !cp select next` and `say !cp select prev`
(`previous` is also accepted). Num 4/6 use these same commands automatically.
Use `say !cp area next` and `say !cp area prev` for alternatives within the
selected checkpoint; `previous` also works. Plain `!cp area` and Num `*` cycle
forward. These commands do not change your normal arrow-key bindings.
Like numbered selection, these commands change the preview and retain Undo;
confirm the current changes first if you want to keep them in the route.

## Create a route

`!cpc open <route> [#RRGGBB]` chooses the selected area's editor color. Route names
are normalized to lowercase and may include `+`. With no explicit hex color,
reopening uses the saved draft color, then the published route color, then the name-based palette below. An explicit color overrides it
and is retained in the draft and stored on finalization. The route heading uses this exact color. Gameplay waypoints use a stock neutral waypoint icon tinted with the saved route color.

| Route | Default |
| --- | --- |
| easy | Green `#00ff00` |
| inter | Yellow `#ffff00` |
| inter+ | Orange `#ff8800` |
| hard | Light red `#ff7777` |
| hard+ | Dark red `#aa0000` |
| adv / advanced | Purple `#aa55ff` |
| adv+ / advanced+ | Pink `#ff77cc` |
| Other names | Cyan `#00ccff` |

For example, `!cpc open EASY #ffffff` edits `easy` with a white route heading.
Unconfirmed geometry (a new area, an insertion or an unapplied edit) is green.
A confirmed selection is light gray until you change it, and invalid areas are
orange. Previous areas remain gray, connections yellow, and alternatives magenta.
Checkpoint connections run from center to center.

1. Spawn and enter `!cpc open easy` in chat. This reopens your saved draft when
   one exists for this account, map, and route.
2. Stand on a platform and use `!cp detect` (Num 0), or point at its top and
   tap Use to select the aimed platform. Firing and Aim do not select areas.
   Crosshair detection also works while flying in noclip/UFO.
   Tap Frag to detect an alternative landing for the same checkpoint. Use selects
   at the next 50 ms update; double Use does not load while editing (use your
   load key or `!load`). Frag waits 300 ms for its double tap, which cancels the
   alternative and performs the normal teleport. Selection uses the eye position
   and aim captured at the tap.
   Inspect the proposed boundary before pressing Num Enter to confirm.
   Crosshair detection uses the first collision surface: static walls and undersides
   are rejected, so target the walkable top. Moving platforms retain their whole-platform
   references. A miss leaves the selection unchanged. Hold does not repeat either action.
   Detection follows flat or sloped rectangular tops (including rotated slopes).
   Detection uses collision normals to orient the rectangle, accepts both drops
   and adjoining walls as boundaries, and checks corners and edge midpoints.
   If a wall overlaps part of an edge, detection trims the rectangle to that
   wall face and verifies it again. This can exclude a narrow usable strip
   elsewhere on the same edge; inspect the proposed boundary before confirming.
   A landing level with, and touching, other faces at the same height (for
   example the tops of maze walls) joins them where they support it. If that
   combined floor is too fragmented to solve, detection uses the face under
   you on its own.
   It rejects surfaces it cannot verify. `!cp corner` adds the surface
   point under your crosshair instead; select corners around the perimeter.
3. Use `!cp confirm` (Num Enter) to keep the checkpoint. It stays selected for
   further property edits, including after `!cp insert` or `!cp presert`.
   While browsing a confirmed checkpoint, Use on an unassigned platform, standing
   Detect or `!cp corner` (Num +) starts the next checkpoint after the route's last
   confirmed one. A Use
   trace hitting a unique area already in this draft selects its checkpoint and
   alternative, including from an empty new slot. It does not create a duplicate.
   Use `!cp edit <number>` or `!cp replace`
   to edit an existing area; Detect then changes that checkpoint instead. Unapplied
   property/geometry edits also keep Detect on the current checkpoint. Cycling
   alternatives only browses them. Frag still adds an alternative to the
   selected checkpoint. A missed detection never changes the selection.
   Pending changes or insertions block automatic crosshair navigation; confirm or undo
   them first. Explicit Edit and clearing all areas keep crosshair detection in replacement
   mode. Overlapping areas require explicit selection. Crosshair selection never opens
   another route; existing overlap warnings remain available.
4. At the last landing, use `!cp finish` **before** confirming it.
5. Use `!cpc check` to list problems by checkpoint number with their fixes, and
   `!cpc dryrun` to play the confirmed route unscored and see each landing count
   (see [checking and dry runs](#checking-and-dry-runs)).
6. `!cpc finalize` stores the route in the database and activates it immediately. It exits CPC,
   confirms completion in chat, and returns you to spawn with a fresh run. Marking Finish alone only saves a draft.
7. Continue with `!cpc open hard`. Switching directly from another route saves that draft and warns that it still needs `!cpc finalize` to become playable. `!cpc close` saves and closes the editor without publishing.

The panel sits lower on the left to leave room for chat. Status and actions are separate from compact checkpoint properties using the regular crisp font (Finish, On ground, Allow save, then the three allowances "Allow ele to here", "Allow old school to here" and "Allow double RPG to here"). It identifies new versus confirmed
checkpoints, and guides detection, review, and confirmation. Gameplay
save/load binds retain their normal meaning during CPC, including Use + Fire.
Single Use selects the aimed landing at once; single Frag adds the aimed landing as
an alternative after its 300 ms double-tap window. Double Use does not load while
editing, only in a dry run. Double Frag teleports, double Melee saves, and Use + Fire
loads the secondary position (Use has selected first); these deliberate
travel/save gestures cancel pending selections. Holding a key does not
repeat selection. These inputs never confirm a checkpoint, and all property
controls still apply normally.
During noclip/UFO, hold Crouch for 10% of the configured speed or Sprint for 8x
speed. Crouch takes priority when both are held. Releasing the modifier restores
normal speed; Aim/right-click has no speed effect. These use the existing game
inputs without rebinding keys. A toggle-crouch binding remains toggled; use the
game's hold-crouch action for hold-to-slow behavior.
Double Frag and double Melee remain available. Crosshair selection is disabled during a dry run,
spectating, suspended, publishing or lacking editor access. Its temporary travel saves carry no run IDs
or scoring, and travel requests use the regular scheduled update rather than
teleporting inside the client-command callback.

Additional commands:

| Command | Behavior |
| --- | --- |
| `!cp select 3` | Select checkpoint 3 for browsing and properties; Standing Detect or Use on an unassigned platform starts a new checkpoint while it is unchanged. Use on an existing area selects it. A nonexistent checkpoint reports an error without changing the selection |
| `!cp edit 3` | Explicitly edit checkpoint 3; Use/Detect replaces its selected area. Confirm applies the edit and returns to browsing. Editing the already selected checkpoint keeps its active alternative |
| `!cp new` | Start a new checkpoint after the last confirmed one |
| `!cp select next` / `!cp select prev` | Cycle forward/backward through confirmed checkpoints; `previous` also works. From the empty next slot, Next selects the first and Prev the last. Selection changes the preview, not your position |
| `!cp undo` | Undo the last draft edit; up to 32 edits in this session |
| `!cp replace` | Clear all areas in the selection while retaining this checkpoint's route position and requirements; Detect then Confirm applies the replacement |
| `!cp delete area` | Remove only the currently selected/cycled area; Confirm applies it. Removing the last area leaves this checkpoint selected for replacement |
| `!cp delete areas` | Clear every area while keeping the checkpoint selected and preserving its properties and route position. Detect replacement geometry, then Confirm; Undo restores all cleared areas |
| `!cp delete` | Delete the selected checkpoint and select its predecessor; deleting the first selects the new first, and deleting the only checkpoint leaves an empty first slot. Later checkpoints reconnect sequentially |
| `!cp allow rpg` | Toggle double-RPG permission **while approaching this checkpoint** (also `!cp allow doublerpg`); Confirm applies it |
| `!cp allow ele` | Toggle elevator permission **while approaching this checkpoint** |
| `!cp allow os` | Toggle [old school](../gameplay/old-school.md) permission **while approaching this checkpoint** (also `!cp allow oldschool`) |
| `!cp bounce` | Add a [bounce spot](../gameplay/bounce-hints.md) **for the jump to this checkpoint**: the bounce face under the crosshair (at most four per checkpoint); Confirm applies it |
| `!cp bounce last` | Add the bounce face of your own latest real bounce, at the middle of that face; bounce on another face and repeat to add more |
| `!cp bounce clear` | Remove this checkpoint's bounce spots |
| `!cp link [name]` | Link the selected checkpoint to the touch or use trigger that covers its area, preferring teleports, or to the named trigger or platform ([checkpoints in map triggers](#checkpoints-in-map-triggers)); Confirm applies it |
| `!cp unlink` | Remove the checkpoint's trigger link and keep its area, or turn a whole moving platform into a plain area where the platform is now |
| `!cp teleport <number>` | Go to the middle of a confirmed checkpoint to inspect it, and select it unless an edit is pending, you are inserting or testing |
| `!cp ground` | Toggle required ground contact |
| `!cp allowsave` | Toggle saving permission at the checkpoint |
| `!cp height [units]` | Edit the volume's added height; no value enters interactive height editing |
| `!cp postsert` / `!cp presert` | Begin a new checkpoint after / before the selection; Confirm inserts it and keeps it selected (`!cp insert` also inserts after) |
| `!cp discard` | Delete the selected confirmed checkpoint, or discard the new selection while appending |
| `!cpc save` | Explicitly save the current draft, including unfinished corner placement |
| `!cpc close` | Save and leave the editor |

Drafts autosave after edits under the server's writable game directory:
`checkpoints/drafts/<playerID>_<map>_<route>.a` and `.b`.
In this Compose setup that is
`dev-tools/local/runtime/mods/opencj/checkpoints/drafts/`.

Reopening restores unconfirmed edits from earlier sessions as well as confirmed
checkpoints. CPC announces any recovered pending selection and seeds one Undo:
Num Enter applies it; Num - restores the last confirmed selection (or cancels a
pending new checkpoint/insertion). Merely cycling confirmed alternatives is not
an unapplied edit. Opening never silently applies or discards recovered changes.

Two alternating snapshots retain the previous complete save if a write is
interrupted. Reopening validates the map, route, format and confirmed geometry.
CPC4 snapshots store the route color and alternative areas, and still read existing CPC2/CPC3 drafts.
The optional `EDIT 1` trailer retains explicit editing intent across reopen; older
snapshots without it infer pending edits from their selected geometry and properties. They intentionally do not claim compatibility with the old
native branch's `.cpc` format. Legacy branches use CPC6 and retain CPC5
compatibility. [Shared section networks](shared-sections.md) additionally require
their CPN1 manifests and every referenced section draft. Publishing clears none
of these recovery files.

## Runtime and publication

The `routes` table uses permanent `routeID` keys, with a unique map/name pair
and optional start-checkpoint metadata. Route names and colors are editable
metadata, not identity. Shared section colors are stored in
`checkpointSectionColors`. See [route identity](../database/route-identity.md)
and [shared sections](shared-sections.md).

Finalizing requires valid confirmed areas and at least one finish. Multiple finish checkpoints must follow all ordinary checkpoints; each is connected to the last ordinary checkpoint and can complete the route. `!cpc publish` remains an alias for finalizing. Finalizing creates
normal checkpoint IDs and connections plus `checkpointAreas` geometry. The
editor and gameplay share the same convex-footprint and height test. The player's
feet must be inside the perimeter, no lower than 2 units below its plane, and
no higher than 4 units plus the slope support offset and configured added height.
The drawn volume uses the same bounds. Grounded checkpoints also apply the
[contact speed/duration rules](ground-contact.md); `!cp ground` can disable that
ground requirement while preserving containment.

`!cp height <units>` accepts an added height from 0 through 16384. Without a
value, it enters height editing; Numpad Plus/Minus adjust the height rather than
placing a corner or undoing an edit, in 4-unit steps. Select at least three valid
corners first. A nonplanar manual selection can be flattened to its lowest corner,
with height extended to cover the selected corner elevations. Whole moving
platforms do not use height offsets. Height increases and Confirm check overlap
before applying the volume. Inspect the resulting footprint and height.

Double-RPG allowance comes from the next checkpoint and does not require being
inside its area. Equivalent next landing areas share that permission; an ambiguous
next checkpoint at a distinct route choice does not grant it. `!cp allow ele` and
`!cp allowsave` edit elevator and saving permissions; `!cp allow os` edits the old school
allowance, which follows the same next-checkpoint rule. The allowances have no keypad
keys, so a stray key press cannot change one; entering the editor unbinds the keypad
1 and 8 keys that older versions bound to them. FPS exceptions have no
editor command.

All three allowances therefore go on the checkpoint a jump **lands on**, never on
the checkpoint it starts from. The panel says so: "Allow ele to here".

During a scored run the statistics HUD (bottom left) shows the allowances of the
section the player is in under Route and Progress, for example
`Allowed: ele, OS, 2x rpg`, and hides the line when there are none. At a route
split it names each allowing branch, for example `Allowed (hard): ele`, and passing
the checkpoint before the split (or starting a run at one) prints once, in the middle
of the screen, which branch's next checkpoint allows what.

Every allowed use stays pending until the next checkpoint contact: reaching the
allowing checkpoint keeps the run clean, while ending up anywhere else (another branch
of a route split, a skipped checkpoint, another route's checkpoint) gives the usual
consequence, an ele run, an old school run, or cheating for a double RPG. At a route
split an exception that one branch allows may be used on these terms. Saves carry pending uses
in save flags 2048 (ele), 4096 (old school) and 8192 (double RPG).

For branches that share landings, use [split/merge editing](shared-sections.md)
instead of confirming overlapping copies. The restrictions below concern small
standalone route edits; network publication has its own recorded-geometry guards.

Finalizing an edited standalone CPC route automatically replaces its layout while
retaining completed times and low-RPG results. Start and finish must remain unchanged.
Supported changes are one checkpoint's geometry/alternatives, or insertion/deletion
of up to three consecutive ordinary checkpoints. Reorders, multiple independent
edits, changed requirements, and shared route connections are refused; the draft remains.

Publication, rename, reset and `!cpc list` wait for the database without stalling
the server. Publication and rename each run as one transaction on a dedicated
pool connection ([editor transactions](../database/sql-adapter.md#editor-transactions));
only one runs at a time, and another editor's publication waits up to 5 seconds
for it. While the editor waits, its commands, inputs and travel are refused with
"Checkpoint database work is still running". Disconnecting during publication
rolls back an unfinished transaction and saves the draft; if COMMIT was already
requested, it still settles and gameplay is refreshed afterwards. The final
reload of the published graph stays synchronous, like map start, so every player
switches to the new layout in the same frame.

Publication and gameplay refresh have separate outcomes. If publication commits
but a database read fails or an alternative references an invalid group leader,
the current playable graph stays active
and the editor retains the draft. Its message confirms that publication succeeded;
retry `!cpc finalize` after database access or the invalid group link is repaired. Repeating an unchanged
publication retains the published checkpoint IDs. A successful refresh closes the
editor and starts a fresh run.

Checkpoints keep their IDs when they stay in the route, so statistics, saves and
records stay attached. Changing a checkpoint's height, onGround, save, RPG,
elevator or old school setting keeps its ID, and so does moving or reshaping it in
place, for any number of checkpoints at once. Inserted checkpoints get new IDs. On
a route with recorded runs the finish must keep its ID, because completed runs
refer to it: edit it in place rather than removing it or inserting a checkpoint
after it. The start may change like any other checkpoint, including insertions
before it and its removal; the route's stored start moves to the new first
checkpoint. Removed IDs and historical statistics remain
stored with the checkpoint marked retired. Before migration the old geometry is
saved beside the draft as `.before-migration-<time>.b`. The layout replacement and
history changes share the publication transaction, so failures roll everything back.
Finalizing works while people play the route, so checkpoints can be fixed live.
Every player sees `Checkpoints for route <name> were updated`. Runs, saves and
demos stay: finished runs stay ranked and their demos playable, and unfinished runs
continue on the new layout. A player online, or a save, on a retired checkpoint
continues from the checkpoint that stands for that progress: the same checkpoint
when only an alternative area went away, otherwise the last new checkpoint before
the next published checkpoint that stays, or the start when there is none.
Checkpoints before the player's position count as passed, as after a load, so a
checkpoint inserted behind them does not hold up their run. Saves move in the
publication transaction; a save taken while it commits finds the replacement
when loaded on this map. In-flight demo saves briefly block migration; retry
finalizing after they finish. That check is repeated right before COMMIT, because
the database work takes several server frames. Routes
with more than about 300 areas are refused for automatic migration, because one
migration statement lists every checkpoint ID of the route.

Use the full [migration procedure](../../development/database.md) before
deploying matching scripts. Migration 012 introduced retirement; later
migrations add route identity and data-safety requirements. Restarting alone
does not apply any of them.

Editing and preview testing suppress normal checkpoint scoring. Starting or
loading a run while the editor is active does not re-enable checkpoint scoring.
Entering the editor stops the run and suppresses normal run statistics and HUD updates.
The progress bar is cyan. On leaving the editor, reset your run to start normal play.

## Checkpoints in map triggers

A map teleport moves a player in the same frame that they enter its trigger, before
the checkpoint check can see them on a landing inside it. Such a checkpoint is
linked to the trigger: it counts when the map's trigger fires for the player, in
the air or not, without the ground contact and settling rules. Its landing area
stays for the outline, the marker, the no-save rule and overlap checks. The link
is stored in the same field as a moving platform's reference (`platformRef`); the
entity's class decides what counts: a script brush or model when you stand on or
touch it, a trigger when it fires.

Only touch and use triggers can be linked (`trigger_multiple`, `trigger_radius`,
`trigger_disk`, `trigger_use` and `trigger_use_touch`). Damage and look-at triggers
fire from a distance and are never linked. A trigger-linked checkpoint has no
alternative areas.

- Detecting an area, or completing three corners, links it automatically to a
  trigger that covers it and moves players. A trigger moves players when it
  targets a bare destination entity, as teleports do, or when the server has seen
  it move a player on this map since an editor was first opened. The status line
  names the trigger.
- The property panel shows `Linked trigger: <name> [!cp unlink]`, or
  `Linked platform:` for a whole moving platform, under the bounce spots. The name
  is the map's targetname, or else the entity's class.
- `!cp unlink` removes the link and keeps the area; automatic linking then leaves
  that area alone. `!cp link` links the selected checkpoint again, or links a
  trigger that the editor did not recognize, such as a `trigger_multiple` whose
  script moves players without a target. Confirm applies either change.
- `!cp link <name>` links the trigger or platform with that targetname, or else of
  that class, when the covering one is not the right one. It must exist and be a
  touch or use trigger, a script brush or a script model. When several share the
  name, the one covering the area wins; when none covers it, a single match is
  still linked with a warning, and several are refused. A platform becomes a whole
  moving platform checkpoint, as with Detect.
- A `!cp corner` on a script brush or model selects the whole platform, as Detect
  does.

`!cpc check` reports checkpoints inside teleports that are not linked; see
[checking and dry runs](#checking-and-dry-runs).

OpenCJ listens to a linked trigger with one script thread per trigger, shared by
all players; an open editor makes it listen to every touch and use trigger on the
map, once per map. Each player keeps when each trigger last fired for them, at most
one entry per trigger. A position load or a spawn forgets those times, so a fire
before a load never counts after it.

## Checking and dry runs

`!cpc check` finds problems and reports them in chat with the commands that fix them;
it changes nothing. In an open draft it checks the checkpoints as the editor shows
them, numbered as in the editor, including an unconfirmed selection, which it marks
`(not confirmed)`. Without one it checks every published route on the map,
numbering checkpoints by their step from the route's start, and says which draft to
open. Each route gets "no problems found" or its problems, up to eight, then a count.
A checkpoint linked to a trigger or platform is checked only for that entity. Otherwise
it reports:

- a checkpoint inside a teleport trigger it is not linked to (fix: `!cp select <n>`,
  `!cp link`);
- a link to a trigger or platform the map no longer has (fix: `!cp unlink`, or
  `!cp link <name>`);
- an area drawn on a script brush or model without a link, so it does not move with the
  platform (fix: `!cp link <platform>`);
- an area inside a damage trigger (`trigger_hurt`), where lethal damage loads the
  player's last save; there is no editor fix;
- for checkpoints that need ground contact: no floor within the area's contact height,
  which runs from 2 units below its plane to 4 units plus the slope allowance and the
  added height above it. The report gives how far the area floats above a floor (fix:
  `!cp edit <n>`, then Detect), or how far a floor lies above it with the
  `!cp height` value that reaches it.

Floor checks trace the map at the area's centre and near its corners, sixteen
checkpoints per server frame, so a large map takes a few frames. One check runs per
player at a time.

`!cpc dryrun` plays the open draft's route without scoring, to prove that every area
registers a landing before you finalize. The panel shows the next confirmed checkpoint;
landing in it reports `DRY RUN: passed 3 / 12`, and `DRY RUN: FINISH` at the end, while
an area out of order is named. Map teleports move you as they move a running player:
when one moves you out of a trigger that covers the next checkpoint and that checkpoint
is not linked, the status names the trigger and the fix. Editing is refused until
`!cpc dryrun` again returns to editing. `!cpc test`, the old name, points to both.

## HUD and geometry visuals

The CoD4x server copies at most 31 current and 31 archived HUD elements per
player. Alpha-zero elements still consume slots. The editor uses three text
blocks plus the client property panel and leaves the spectator list enabled.
It does not change protocol limits. Each text block is capped at 240 characters: the
client HUD formatter silently rejects strings longer than 255 characters even
though the server accepts them. World outlines and corner labels use CoD4x debug
drawing commands sent only to the editor. The previous checkpoint is gray and
the connection is yellow; the selected area is green while unconfirmed, light gray
while it matches its confirmed version, route-colored in a dry run, and orange when
invalid. Alternative areas and the links joining their centers are magenta: either landing counts as the same checkpoint.
CPC sets client `developer` to `1` when it starts and to `0` when it stops,
because the client renderer requires it for debug shapes.
Spectators following an editor receive the same world shapes and property panel,
and get `developer` `1` while they follow. Switching to another player, free
spectating, spawning, or the editor stopping, suspending or leaving clears their
view and sets `developer` back to `0` (a spectator who is a suspended editor keeps
it for their own editor). The editor's text blocks are archived HUD elements, which
followers already see.

World drawing yields after every 12 commands so the server can send and
acknowledge them. Sending a large group in one frame can hit CoD4x's 64-command
threshold and discard unsent disposable outlines. Shape lifetimes allow for
the paced refresh of larger groups.

## Automatic numpad shortcuts

Starting CPC (`!cpc open <route>`) applies the numpad bindings through the existing
OpenCJ client-command menu. No separate client cfg installation or manual exec
is needed. These replace the listed numpad bindings and remain set after leaving
CPC, just as with the old cfg. Normal save/load bindings are untouched.
`client-mod/cod4/opencj_cpc_keys.cfg` remains available as a manual fallback:
copy it into the game's `mods/opencj` folder and run `/exec opencj_cpc_keys.cfg`
in the console. The client build does not package it.

| Numpad key | Action |
| --- | --- |
| 0 / Insert (also 5) | Detect platform |
| Enter | Confirm selection |
| + / - | Add aimed corner / undo; adjust height while height editing |
| 2 / Down | Toggle ground requirement |
| 3 / Page Down | Toggle saving permission |
| 9 / Page Up | Toggle finish |
| 4 / 6 | Previous / next confirmed checkpoint |
| 7 / Home | Edit height |
| Delete | Delete selected / discard new / delete last, as labeled by the HUD |
| / | Add an alternative area |
| * | Cycle the selected area |

Use `!cp new` to prepare a new checkpoint. Publishing has no default shortcut;
`!cpc close` leaves the editor. The bindings above come from
[`checkpointcreation.gsc`](../../../server-gsc/opencj/checkpointcreation.gsc).

## Alternative landing areas

For a single-jump split that immediately merges, confirm the left landing,
point at the right landing's top and tap Frag, then confirm with
Num Enter. Alternatively, press Numpad `/` (`!cp alternative`), stand on the right
landing, detect it, and confirm. Then create the shared next landing normally. The panel stays on
the same checkpoint number while adding an alternative; either area counts.
Double RPG and finish settings belong to the whole checkpoint.

An alternative may also be added before confirming the first area, or after
selecting an earlier checkpoint. Undo reverses the addition. Numpad `*`
(`!cp area`, also `!cp area next`) cycles existing areas forward for editing;
`!cp area prev` or `!cp area previous` cycles backward. Both wrap around within
the selected checkpoint; detect replaces only the active area. Confirm applies the group edit. `!cp delete` deletes the entire step.

Publication uses the existing `checkpointBrothers` relationship. Each landing
has its own geometry and physical location; records use the canonical checkpoint.
All previous areas connect to all areas of the next step. No schema change is
needed. Republishing preserves checkpoint identity and recorded history.
Changes outside the supported standalone-layout migration rules are rejected;
shared networks retain their stricter recorded-geometry guards.
Restoring a draft announces it in chat and queues a teleport to the center of
the active landing. An unfinished alternative falls back to an existing sibling;
an empty next selection falls back to the last confirmed checkpoint. Empty drafts
do not teleport. The queued move runs during the regular game update, never
inside the command callback. The panel presents one primary NEXT action, with
optional alternatives explicitly labeled.

## Playing published routes

A fresh run shows the first checkpoint areas for all routes. During a run,
markers follow the current checkpoint's outgoing connections, including named
branches. Displaying another route does not change the scoring rules: taking a
different route after selecting one still enables any%. In any% mode, markers
point to routes' finishes. The display uses the first 16
eligible areas; additional areas still count for gameplay. Areas that are
alternatives share one step.

CoD4 route markers use their exact RGB tint. Location-only mode uses world
sprites; all-markers mode also shows screen-edge markers and compass arrows.
Compass arrows use the nearest available palette color because the compass
cannot apply arbitrary RGB tint. Legacy checkpoints retain their fixed-color
materials.

When the next checkpoints lead to different named routes, the statistics text in
the bottom left lists them on its route line in marker order, for example
`Route: Advanced / Easy`, colored with the nearest text color of each route.
This includes a selected route's own continuation. A merge does not count as a
choice, and any% finish pointers and demo playback do not list choices. When the
names need a second line, it takes the progress line's place until the choice is
made. The list is guidance only; checkpoint scoring still decides the route.

Finishing saves checkpoint statistics before marking the run complete. The
leaderboard uses the finish snapshot of FPS mode, elevator use, any%, halfbeat
allowance, TAS use and old school. Paused/cheated runs are not recorded as valid finishes.
Migration 003 introduced the finish snapshot. Historical halfbeat use predating
it cannot be recovered and is treated conservatively as allowed. Installations
must use the complete migration set, not just that feature migration.

## Replace a multi-area checkpoint in the middle of a route

Use `!cp edit <number>` (or `!cp edit` while standing in either area), then
`!cp replace`. Move to the replacement landing, use `!cp detect`, and
`!cp confirm`. This replaces all alternatives with one area in the same route
position, preserving the preceding/following checkpoints and checkpoint
properties. Until Confirm, the old confirmed geometry is retained. Undo
restores the previous selection. Autosave also retains an unconfirmed replacement.

`!cp area` only changes which alternative is selected. `!cp delete area` removes
that area from the pending edit; bare `!cp delete` removes the entire checkpoint
and returns to append mode. Do not use bare Delete to replace a middle checkpoint.

## Reset a draft to the finalized route

`!cpc reset hard` replaces your current-map Hard draft
with the active finalized CPC route and opens it for editing. It restores all
confirmed checkpoints, alternative areas, finish markers, requirements and route
color. The previous draft snapshots are backed up beside the draft as
`.before-reset-<revision>-<number>.a/.b`. It does not publish or change records.

Missing routes, invalid geometry, legacy non-area routes, shared branch/network
drafts, or failed backups are refused. This version supports standalone CPC
routes; shared networks need a separate network-aware restore.

## Empty drafts

A draft is kept on the server only once it has a confirmed checkpoint or
unconfirmed geometry. Opening a route and leaving without building anything
(`!cpc close`, opening another route, disconnecting or a map change) leaves no
draft file behind. Network sections and drafts another draft depends on are kept.

## Discard a draft

`!cpc discard hard` deletes your current-map Hard draft. If it is open, it is
saved for the backup and then closed. Its snapshots are first copied beside
the draft as `.bak-<number>.a/.b`, so an operator can recover it. Published
checkpoints, records and your other drafts are not changed. Only your own
account's drafts on the current map can be discarded. Drafts that are part of
a shared network, or that a legacy branch draft uses as its shared opening,
are refused. `!cp discard` (Num Del) is different: it only removes checkpoint
geometry inside the open draft.

### Num Del follows the selection

While editing a confirmed checkpoint, Num Del / `!cp discard` acts like
`!cp delete`: it deletes the selected checkpoint and reconnects its neighbors.
While appending, it discards unconfirmed new geometry first; only an empty new
slot offers **Delete last**. The HUD labels these targets explicitly. Use
`!cp replace` to change geometry without removing the checkpoint slot.

### Listing current-map checkpoint work

Use `!cpc list` without entering the editor. Red entries are your
private drafts or unpublished changes; green entries are finalized playable
routes. A finalized route with pending changes appears in both states. Retained
drafts matching the published checkpoints are not listed as unfinished. Shared
network sections are grouped under their route names. The command is read-only.
