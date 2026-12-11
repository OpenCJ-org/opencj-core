# Map script cleanup

Step 5 of [adding a map](../SKILL.md), also used on its own for cleanup batches
of maps that are already installed. Apply the established OpenCJ cleanup rules
to the named maps. The objective is compatible, maintainable map behavior, with
the mapper's playable content preserved.

## Establish the source and behavior

- Load `opencj-coding-guidelines` and read the canonical repository policy and `AGENTS.md` before editing. Follow the current workspace's SSH/source authority instructions; do not create a local source mirror. Read the private operator notes before runtime work. Keep those policies and installation details authoritative rather than copying them into this skill.
- Confirm the exact map versions. Inventory the root GSC and its dependency closure in the installed fastfile/IWD, tracked overrides, and actual deployed script tree. A tracked script is not necessarily the deployed script or the complete original map.
- Preserve original script bytes, asset hashes, and comparison evidence in the server's ignored task directory. Do not rebuild or modify map binaries, checkpoints, records or drafts for an ordinary script cleanup.
- Retain author comments and credits. Extraction does not establish permission to relicense third-party scripts.
- If extraction is needed, prefer existing tooling. For the installed CoD4 fastfiles examined in this workflow, the zlib stream began at byte 12; raw GSC entries had a NUL-terminated path followed by text with a declared length. Validate headers, lengths and terminators for the actual file rather than blindly applying this layout to other formats.
- Avoid introducing generic override paths such as `maps/mp/_teleport.gsc` or `maps/mp/utility/*` for one map. They may shadow another map's bundled scripts. Put modified dependencies under the map's own path, or use an explicitly shared OpenCJ helper only for a stable common behavior.

## Decide what stays

Preserve normal and secret routes, scripted bounces/boosts, moving platforms and doors, keys and puzzles, teleport destinations and view angles, finish messages, map-specific effects, vehicles, props and jumpable models. Distance from checkpoints, lack of a script reference, or apparent decoration does not prove an entity is disposable.

Remove GUID-specific privileges/perks, private admin access, obsolete external-mod hooks, unnecessary weapon grants and unrelated mod controls. OpenCJ owns equipment, global game rules and player preferences. Remove map-owned player-to-player PM/whisper systems and other duplicate chat/admin services after tracing their callers; OpenCJ already provides PMs. A hint, route instruction or credit shown only to the activating player is map content, not a duplicate PM feature. Check shared map cleanup before adding another pickup or turret sweep. Remove repetitive advertising or intrusive welcome HUD spam while retaining meaningful mapper credits and route hints; printed messages follow [map messages](#map-messages). Do not confuse a map's lighting/vision settings with forced player graphics preferences.

Remove code that forces a player's FPS (`com_maxfps` through `setClientDvar` or
`setClientCvar`, once or in a zone loop), without asking. OpenCJ records the FPS
mode of every run, so a run at another FPS lands in its own leaderboard category
instead of being stopped by the map. Remove the trigger handler and its helpers,
not the trigger geometry.

Treat anti-half-beat, speed gates, damage launchers and unusual trigger geometry as possible intentional mechanics. Preserve them by default when intent is uncertain; ask a focused question while continuing independent work. Do not invent an approval gate for routine, already-authorized fixes.

## Map messages

Map scripts often print with `iPrintLn` or `iPrintLnBold`. Players should not be
interrupted at map start or while they play. Only the map's own scripts are in
scope: never change OpenCJ's messages (`opencj/*`, `maps/mp/_opencj_map*.gsc`).

Find every print in the map's dependency closure and where its trigger is. A
trigger's `origin` in the map entities is enough to tell the start area, the
route and the rooms after a finish apart: compare it with the `mp_dm_spawn`
points and the finish triggers.

Remove:

- prints at map start, on connect or spawn, and prints repeated on a timer;
- the map name, version or welcome lines;
- mapper, tester and thank-you credits shown at the start or along the route;
- adverts and contact details: websites, clan adverts, Xfire, Steam or other
  contacts, requests for feedback;
- taunts and jokes broadcast to every player.

Keep credits where the player finishes: in the finish trigger's message or in a
credit room after the finish. If a map credits its mapper only at the start,
move that credit into its finish message. OpenCJ also names the mappers on the
loading screen.

Show these to the one player who reached them, never to everyone: the map's
finish messages (`player iPrintLnBold`, not a bare `iPrintLnBold`, because
OpenCJ announces every finish itself), credits and end-room messages, and
secret-found messages. For touch messages use `messageTriggers` in
`maps/mp/_opencj_map_players.gsc`, which adds a per-player cooldown.

Keep what helps the player: route choice confirmations, route hints and
instructions, feedback from a map mechanic (timer reset, key collected, music
toggled, door opening), hints OpenCJ added during cleanup (such as
`!oldschool`), and a broadcast that explains a shared world effect every player
feels, such as an earthquake. Ask the user when a message might carry gameplay
information and its purpose or trigger location is unclear.

`dev-tools/tests/run-map-messages.py` records each print with its receiver.
Add the map and its message and finish triggers to `map-messages.gsc`.

## Assign cooldowns and locks to their owner

- Classify the affected state, not merely the trigger type. Teleports, hints, menus and player-local boosts normally need independent player/trigger cooldowns. Doors, platforms, shared screens and shared puzzle state need one serialized world operation. Keep global timing where it protects shared state; do not mechanically convert every wait to a player cooldown.
- Separate mixed effects: admit each eligible player independently while retaining a shared throttle for expensive world effects. Removing a listener-wide delay must not multiply temporary entities or effect bursts without accounting for their peak lifetime and count.
- Use bounded player-owned timestamp state for cooldowns, keyed by trigger identity and lifetime. Entity slots can be reused; do not treat a bare entity number as a permanent identity. Rejected actors, missing destinations and ineligible touches must not consume a cooldown. Keep the listener available to other players; avoid a waiting thread per touch or delayed relocation. Check expiry and disconnect/reconnect behavior.
- Treat control freezing as shared state belonging to an operation. Use an existing ownership/token or reference-count mechanism when multiple systems can lock controls. A delayed `freezeControls(false)` is not safe merely because the player still exists: it may release a newer or unrelated lock. Release only the operation's own lock on completion and cancellation; do not add a freeze/unfreeze pair to an action that does not require it. Audit load/history restore, teleports, death, respawn, spectator, disconnect, noclip and demo boundaries.
- Respect explicitly excluded maps through their dependency closure. A shared-helper edit must not silently change excluded content. Use an opt-in path when necessary, and verify preserved files and behavior.

## Fix behavior without changing routes

- Validate actors before reading player fields or calling player methods. Resolve required entities before entering a handler; reject absent targets without a runtime exception or tight retry loop.
- Teleport while the player is currently touching the trigger, without a pre-teleport wait. Use the existing OpenCJ placement boundary that clears carried velocity, jump/sprint state and old links. Preserve maps that intentionally retain the player's view angles. A later load must always win over a prior trigger event; cooldowns must not perform delayed relocation or unfreezing.
- Initialize per-player state before use. Make key collection and finish announcements idempotent. A deleted one-shot trigger must end its listener instead of waiting on a deleted entity. These map announcements must not bypass OpenCJ's authoritative run/reward eligibility.
- Give temporary work explicit ownership. Re-entry must not stack music listeners, HUD messages, boost workers or movers. Bound retained state and destroy owned HUDs/entities after completion. After a wait, do not act on a stale player or clear a newer operation's state.
- For linked rides, preserve the original waypoint sequence and timing. Let the mover own cleanup; position loads may already detach its rider. Never blindly unlink an old player after waiting. If fixing premature final detachment, wait for the final move and the linked transform to settle, then delete only the owned mover. Document this behavioral correction.
- For damage boosts, preserve pulse count, impulse direction, cadence and activation requirements. Avoid permanent health rewards. Compare actual native impulses/trajectories against the original rather than assuming a multiplier is equivalent.
- For sustained ground boosts, preserve sampling and takeoff timing. The Moon precedent uses a narrow activation strip: leaving the trigger alone must not cancel an otherwise valid launch. Airborne touches must not consume its cooldown. Cancel stale workers before load/history/run restore, teleport, spectator, respawn, death, disconnect, noclip or demo travel; normal checkpoint-editor movement is not itself a reason to disable a boost. Do not copy Moon's numeric settings to unrelated maps.
- Reset map-local movement history when leaving its zone or crossing a travel/session boundary. Exclude noclip, demos and inactive players where appropriate. Preserve intentional thresholds, penalties and ordinary sampling; compare against the current uninterrupted visit rather than a previous load. Use the authoritative travel cancellation boundary where polling could miss an out-and-back transition.
- Before reducing repeated rotation/movement commands, compare actual native trajectories against the original across completion and wraparound. The same nominal speed does not prove parity: command replacement and frame timing can change motion. Preserve global ownership of shared movers.
- For shared effects, account for multiple viewers and overlapping rooms. One player's exit or disconnect must not hide another player's effects or leave an unbounded player-owned listener.

Use focused edits and preserve existing line endings where practical. Remove dead machinery only after tracing its callers; do not broadly reformat unrelated files or remove playable content to simplify testing.

## Validate and apply

Use the existing isolated GSC/native-engine harness (`dev-tools/tests/gsc_fixture.py`) and register lasting tests in `dev-tools/tests/catalogue.json`. Exercise actual map initialization and affected handlers: invalid actors, missing targets, stale contact, repeated finishes/keys, movement parity and cancellation/cleanup where relevant. Include two-client activations within one cooldown, repeated activation by one player, independent triggers, invalid touches, expiry and entity reuse. For shared machinery, verify that concurrent requests produce one complete cycle. Where control locks change, test an older operation finishing after a newer owner locks controls. Exercise real engine contact/placement and document any isolated observation/input hooks. Avoid source-string tests that merely restate the implementation. Do not simulate checkpoint completion; checkpoint review uses stored-data sanity when requested, and gameplay acceptance belongs to playtesting.

Build the candidate from the actual deployed script release and overlay only task-owned files, preserving unrelated release pins. Test that exact script/engine pair with gameplay database callbacks disabled. Confirm all requested maps load without script errors and verify compiled asset hashes remain unchanged. Distinguish these checks from human playthrough of every secret or route.

Follow current operator instructions for deployment: retain rollback evidence, inspect authoritative console status immediately before maintenance, apply the connected-player rule only to rented servers (no player check or occupancy gate on development servers), restore the captured active map, and verify startup afterward. Where the user has already authorized automatic restart after validated changes, carry it out without asking again. Do not push, alter other services or control the user's game as an incidental part of cleanup.

Report the maps covered, material behavior changes, validation evidence, actual deployment state, and any unresolved gameplay decision. Keep raw installation evidence private; record reusable lessons in this skill only when they change future decisions.
