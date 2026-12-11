---
name: checkpoint-opencj-routes
description: Author and validate OpenCJ checkpoint routes from exact map geometry, original map hints, and existing checkpoint conventions. Use for checkpointing installed maps, reviewing route drafts, or extending a confirmed single-route workflow to shared routes.
---

# Checkpoint OpenCJ routes

Use a geometry-first workflow: establish the route from exact collision
surfaces, supported-platform connectivity, room layout, and original map
instructions. Consult walkthroughs only when those leave a decision genuinely
unclear, such as which continuation belongs to the intended route. Do not make
frame-by-frame walkthrough matching the normal authoring method.

Produce an evidence-backed route that preserves intended movement and existing
player history. A collision surface is only a candidate; it is not proof of an
intended landing. Ask the user when route intent, a movement requirement, or a
landing boundary remains unclear. Continue unrelated preparation while waiting.

This skill is shared by Codex and Claude. Maintain one authoritative server-side
copy. Installed client skills should load that copy rather than fork its rules.

**Status: developing workflow.** Pilot geometry and draft-reader checks do not
establish a published or playtested route. Resolve current tools and per-map
progress from the installation's private notes; do not assume a pilot is complete.

## Read before work

Read the current repository's AGENTS.md, shared instructions, active coding
policy, and private operator notes. Keep source, Git, scripts, builds, tests,
draft evidence, and map analysis on the authoritative source host. Preserve
other chats' changes. Use an isolated branch/worktree for tracked changes.

Read these maintained references from the current core checkout:

- docs/reference/checkpoints/editor.md
- docs/reference/checkpoints/ground-contact.md
- docs/reference/database/route-identity.md
- docs/reference/checkpoints/shared-sections.md when routes overlap or branch
- docs/development/testing.md before running an engine or database fixture

Read [checkpoint conventions](references/conventions.md) before choosing
requirements or boundaries. Read [geometry and authoring](references/authoring.md)
when preparing an offline draft or using engine probes.

Before game observation/control or deployment, read the installation's current
private runbooks. Only use proven game-only observation. Process permission
does not establish capture isolation. Never capture the desktop, terminate the
user's game, or leave control held during analysis/build work. If isolated
observation is unavailable, ask for a brief user capture and continue file work.

## Establish the exact route

1. Resolve the exact installed map name and version; hash the fastfile and IWD.
   A related version is not evidence about this version.
2. Inspect published routes, existing drafts, and shared-section manifests
   read-only. A database with one published route does not prove that the map
   has only one route. Preserve incomplete drafts.
3. Inspect original map entities/scripts and route signs, then an appropriate
   walkthrough when needed. Record the source URL, timestamps, and what was
   actually observed. A search description establishes only what it says;
   never claim to have watched video that was not inspected.
4. Confirm the requested scope. A single route on a multi-route map is a valid
   pilot when the user chooses it. Do not add the other routes implicitly.
5. Locate the entry, ordered intended landings, map-hinted bunnyhop transitions,
   and actual finish. Distinguish bounce contact surfaces from places where the
   player is meant to land. Treat speedrun cuts as evidence requiring interpretation. Enable bunnyhop
   settings only when an explicit original map hint identifies that requirement;
   neither geometry nor a walkthrough performing a hop establishes it.

Keep a private route manifest with exact map hashes, route/color, ordered
checkpoint groups and areas, movement flags, source evidence for each decision,
and unresolved questions. Label measured geometry, inferred route order, and
user-confirmed intent separately. Never fill a missing decision with a plausible
coordinate or guessed flag.

## Author and verify

Open or continue a route with `!cpc open <route>`. `!cpc` owns draft lifecycle
(open/list/save/close/test/finalize/reset/rename/split/merge); `!cp` owns checkpoint
operations. Bare commands show help, and a bare route name never opens a draft.
Use `!cp select next` or `!cp select prev` (`previous` also works) to cycle the
selection without teleporting. `!cp area next|prev|previous` cycles alternatives
within that checkpoint; plain `!cp area` cycles forward. Existing `!cp next`/`!cp previous` binds still work.

CPC supports both standing detection (Num 0 / `!cp detect`) and crosshair
selection while flying: single Use selects a platform top; single Frag adds the
aimed alternative. Use waits 500 ms and Frag 300 ms (plus the next 50 ms update)
to preserve double-tap load/teleport. Travel/save gestures cancel pending selection;
the trace uses the first tap's aim. Fire/Aim no longer select. Num Enter confirms. Static walls/undersides are rejected;
moving platforms retain their whole-platform references. Inspect the outline and
edit the usual properties before confirming. A miss does not change the selection.
Confirm keeps that checkpoint selected, including inserted checkpoints. Use/Detect
from an unchanged confirmed selection appends a new checkpoint for unassigned
platforms; browsing alternatives also preserves this behavior. Use traces hitting
a unique existing area in the open draft select its checkpoint and active alternative.
Pending changes/insertions block that navigation, explicit Edit and clear-all keep
replacement intent, and ambiguous overlaps require explicit selection. Crosshair selection never
open another route. Explicit `!cp edit <number>`, `!cp replace`, or pending
property/geometry changes instead keep detection on the edited checkpoint. Frag still
adds an alternative to the selection. Deletion selects the predecessor, or the new
first checkpoint when deleting the first. Deleting the only checkpoint leaves an empty slot.
`!cp delete area` removes the active area; `!cp delete areas` clears all geometry
while keeping this checkpoint and its properties ready for replacement detection.
Both retain Undo and leave confirmed geometry intact until Apply. Preview drawing
must use independent geometry because its line batches yield to these edits.

Reopening preserves and announces pending edits from previous sessions. One Undo
restores the confirmed selection or cancels pending new/insertion work; confirmed
alternative cycling alone is not a pending change. Never apply or discard recovered
geometry automatically.

Use the existing editor/draft format and publisher. Do not insert checkpoint
SQL directly, fabricate competitive runs, or impersonate a real player's editor
session to publish through an untested path.

Prepare a new private draft first. Never overwrite an active or newer player
draft. If a route already exists, preserve its permanent route/checkpoint IDs
and use the supported migration path; inspect its restrictions before editing.

Verify three separate things:

- Geometry: exact collision-supported footprints, meaningful edge coverage,
  a justified continuation strip where used, no void/wall inclusion, correct
  height, and no ambiguous overlap between
  distinct sequential checkpoints.
- Route behavior: every intended step in order, including wall detours and local
  climbs; transitions respect wall sides and openings; alternatives count once; bounce
  surfaces do not become unintended stops; required bunnyhops accept airborne
  contact and reject saving; ordinary landings require ground contact.
- Persistence and activation: native draft parsing and validation succeed;
  publication uses the normal guarded transaction; inspect the resulting route
  identity, membership, flags, and finish. After an uncertain write, inspect its
  durable outcome before retrying.

Use isolated engine fixtures with gameplay database callbacks disabled for
geometry/draft tests. Keep any publication test on synthetic disposable data.
An engine geometry pass is not a completed playthrough or proof of route intent.

Resolve all open route decisions before publishing. The user's checkpointing
request normally authorizes the necessary draft and publication work; do not
add a redundant approval step once the concrete route is verified and no
uncertainty remains. If publication requires a capability that is unavailable,
stage the validated draft and explain the exact remaining step.

Apply runtime changes through the installation's existing workflow. For a
required restart, capture and restore the current map. Check connected players
and defer for anyone except the permitted owner only on rented servers.
Development servers may restart without a player check, regardless of occupancy.
A documentation-only skill update needs no restart.

## Learn from the pilot

Keep statuses distinct: inventoried, geometry measured, route confirmed, draft
validated, published, and playtested. Report counts and limitations accurately;
do not call a partial prefix or a surface inventory a completed route.

Use the first accepted route to refine the conventions and maintain a private
per-map progress ledger before batching the catalogue. Process a bounded map
or route at a time, reuse verified tools, and retain a resumable draft plus its
evidence. Group only related uncertainties into short questions with a timestamp
or identifiable platform. Do not generalize an unexplained old exception or
claim that one pilot validates unattended processing of every map.
