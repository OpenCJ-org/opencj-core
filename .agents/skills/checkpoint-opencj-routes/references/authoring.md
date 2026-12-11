# Geometry and authoring

## Evidence collection

Start with the installed map, not a walkthrough. Build a readable offline
view of collision-supported landings, connected floor pieces, obstructions,
room transitions, and built-in hints. Prefer solving coordinate alignment from
that map view over asking the user to visit the map. A user may be physically
away from the game. Use external walkthroughs only for genuinely unresolved
route or movement intent.

Inspect only the intended installation's database, using its configured
container/connection. The existing server-db/tools/mysql_session.py keeps
credentials inside the container; select the container explicitly and use a
read-only transaction for inventory. The relevant tables are mapids, routes,
checkpointRoutes, checkpoints, checkpointAreas, checkpointConnections, and
checkpointBrothers. Do not print player credentials or unrelated records.

Snapshot both alternating draft files and any referenced network/section files
before authorized replacement. A route's area ordinal is not necessarily a
complete playable order: inspect connections, alternative leaders, shared
memberships, and finishes too.

For an existing trusted fastfile extraction tool, inspect its supported asset
names. OAT Unlinker calls the entity asset type mapents, not map_ents. Its exit
code alone may not reflect an extraction error: inspect the warning/error
summary and expected output files. Extracted original assets stay private.

Map scripts, named finish triggers, spawn/teleport locations, and hintstrings
provide route evidence. A hint saying "next platform" does not identify its
coordinates without matching the actual next landing.

A public walkthrough can clarify intended motion. Keep reference media private
and preserve its URL/creator/timestamps in the evidence. Inspect short relevant
segments at sufficient frame spacing to distinguish a landing from bounce
contact. A sparse contact sheet can miss an entire intermediate step. Do not
infer a world coordinate from a video frame without matching map landmarks.

## Make route decisions before using a reference

A supported flat surface is not automatically a reachable landing. Reject wall
tops and roofs that the player cannot reach with the available movement. Do not
use a flat collision polygon as evidence that the route visits it. The Descent
pilot exposed this mistake: an unreachable wall top was incorrectly kept among
the candidates. Do not generalize that example into a rule forbidding every
landing above the current platform.

Trace the whole transition: current takeoff, reachable bounce, plausible
destination, and onward continuation. Compare the takeoff-to-bounce gap and
available drop before considering the outgoing landing. Track which intended landings have already been checkpointed and which remain.
If a farther unvisited intended platform cannot yet be reached, choose the
reachable intermediate landing that enables it; do not skip it or reinterpret
the geometry as a different route. Apply this across successive takeoff/bounce/
landing transitions. The Descent crossing-bounce example resolves as
A -> Z -> C -> Y -> B -> X -> D from reachability and the remaining landings.

Nearby destination platforms alone do not determine order. This rule applies to
intended route landings, not every flat collision surface: unreachable wall tops
and bounce supports have already been excluded. Use established movement limits and
actual obstructions; do not invent numerical reachability thresholds.

Check which side of each wall the takeoff, bounce and destination occupy.
Identify the actual opening or route around the wall before joining two stops.
A nearby landing across a barrier is not a continuation. Trace missing wall
detours through their higher platforms, far-side ledges and climbing steps.
A map that descends overall can climb through a local sequence; descending
height order and distance sorting do not establish route order. Keep each
transition's physical route separate from a straight line showing sequence.

A side wall or incidental foothold that only leads onto the original landing
does not establish another route or a separate required checkpoint. Follow the
continuation before declaring an ambiguity.

If a decision remains unclear, prefer an actual game-only picture when safely
available, or a clear measured geometry side view. A top-down plan is secondary
context for a jump whose height and bounce face matter. Show the
current takeoff, bounce face, destination, relevant heights/obstructions, and a concrete
proposed sequence or explicit alternatives. Ask for the reasoning rule as well
as the choice, then apply that rule to similar cases. A diagram followed by
"what is the route?" is not a sufficiently specific question.

For an offline review, retain the walls and openings needed to assess the
transition. Use top and side views at the same world scale, with close-ups for
narrow or multipart footprints. If faces are faded, preserve their outlines.
Do not crop out higher intermediate landings or hide a wall top and then infer
a jump is possible from the cropped view. Label clipping explicitly when it
conceals a relevant height.

When the user rejects a transition, mark the affected draft as needing route
correction. Keep original checkpoint labels during the discussion and give
insertions separate temporary labels; renumber after the sequence is resolved.
Treat the later unreviewed section as unverified even if its individual polygons
passed collision and serialization checks.

Bunnyhop classification is not a geometry inference task for this workflow.
Use an explicit original map hint; otherwise retain ordinary landing flags.

## Collision probes

The current production entry point is:
server-gsc/opencj/checkpointplatform.gsc, detectLandingAt(origin).

It returns supported convex landing geometry or undefined. Validation and
serialization live in checkpointarea.gsc. Use these production functions
inside the maintained dev-tools/tests/gsc_fixture.py harness. The platform
runner supports an explicit --fixture, --completion-marker, --binary, and
--scripts; check current safe help/parser behavior first.

The harness copies scripts to its own ignored directory, empties production
gameplay callbacks, uses a container-only port, bounds waiting, records engine
and script hashes, and removes its owned container. Verify those properties
against the current harness before adapting it. Never run a probe as a gameplay
client that can create records.

Rendered triangle centers can seed probes, but neither their normals nor
surface IDs establish route membership. One seed per rendered surface can miss
disconnected pieces. After detection, audit the landing's usable floor around
blocking walls: the returned rectangle can omit a connected wing. A shared
floor brush does not prove connectivity, since walls may split it. Probe the
relevant centers, edges and openings; judge narrow strips using actual player
collision and clearance, not plan-view width alone. When the connected pieces
around a wall belong to one landing, represent them as supported convex
alternatives of the same checkpoint; never span walls or void with a convex
hull. Keep geometric candidate IDs separate from route checkpoint numbers.

Record failures and ambiguous coverage rather than widening a rejected
rectangle. Check encode/decode and the actual draft reader in the engine.
Report route intent separately from a successful surface probe.

## Draft contract

Use the current checkpointcreation.gsc _empty, _encode, _decode, _save, and
_read/_readFile as the format authority. Do not hand-maintain a competing format.

Standalone drafts currently use CPC4:

- Header: format, exact map, route, revision, confirmed row count, selected
  index, route color.
- One encoded row per confirmed checkpoint, followed by the current selection.
- Supported optional insertion/travel metadata and the matching END revision.
- Alternating .a/.b snapshots; the complete newer valid snapshot wins.

The compact row begins with finish and approach-double flags, then its polygon
and optional alternative polygons. Later fields carry ground/save/elevator
flags, moving-platform references, and height. Omitted fields have production
defaults. Use the engine writer or verify generated rows through the engine
reader; decimal coordinate precision matters.

Do not replace a file under an actively editing player's session. Keep an
offline candidate outside live drafts until its geometry/order/flags are
settled. If installing a new draft, verify owner, exact map/route, absence of
conflicting files/session, and preserve before-state evidence. Do not overwrite
a newer draft or increment its revision blindly.

Open or resume a draft with !cpc open <route> (for example !cpc open hard). Use
!cp select <number> or !cp edit <number> to select a confirmed checkpoint
(!cp teleport <number> also takes you there);
a number outside this draft reports an error without changing the selection.
Selection and `!cp select prev` / `!cp select next` change the preview, not the player's
position.

Normal finalization is !cpc finalize after route review/test in CPC. It may
commit even if graph refresh fails; distinguish these outcomes and inspect the
durable route before retrying. Existing history and permanent IDs must survive.
No direct SQL shortcut or synthetic competitive run is part of this skill.

## Private progress record

For each route retain: exact map/version and hashes; source references;
checkpoint groups and ordered alternatives; start/finish decisions; movement
flags and reasons; unresolved questions; draft revision/checksum; native
geometry/reader results; publication receipt and IDs when applicable; playtest
status; and the next concrete action. Keep the ledger outside public Git.

A useful batch boundary is one verified route. Stop its dependent work at an
unresolved decision, ask a small concrete question, and continue only independent
inventory or tooling work. Never convert an unanswered question into approval.
