# Stored functions, procedures and triggers

The database repeats the important rules itself, under row locks, so a stale or
crafted request from a game server cannot bypass them. The game calls these
through `SELECT fn(...)` or `CALL proc(...)`; it does not write the protected
tables directly. Signatures below are current after migration 037; the latest
definition of a routine is in the highest-numbered migration that recreates it.

## Accounts and login

| Routine | Returns / effect |
| --- | --- |
| `getPlayerID(uid1, uid2, uid3, uid4)` | Account of a login token (hashed inside), or NULL. |
| `createNewAccount(uid1..uid4, playerName)` | New playerID, or NULL (leaving nothing behind) when the token is taken. |
| `loginTokenHash(uid1..uid4)` | The stored SHA-256 form of a token. |
| `recordPlayerInstallation(player, clientID)` | 0 known (or none given), 1 first installation, 2 new extra installation, -4 no account. |
| `setName(player, name)` (procedure) | Store the last in-game name. |
| `setPreferredName(player, raw)` | 0 changed, -1 unchanged, -2 invalid, -3 taken, -4 unknown player, -5 blocked by policy, positive = cooldown seconds left. |
| `normalizeModeratedName(name)`, `blockedNameRule(name)` | Name-policy normalization and the matching rule ID (private rules). |
| `setPlayerSetting(player, setting, value)` (procedure) | Upsert a setting value, creating the setting name if needed. |
| `getIgnoredBy(player)` | Comma list of accounts that ignore this player (relay filtering). |
| `getCountry(ip)`, `geoIPLookupCode(ip)` | Country of an IPv4 address from the active GeoIP release. |

## Permissions and moderation

Result codes are listed in the migration that defines each function
(029, 030, 033, 036); `docs/reference/permissions.md` describes the rules.

| Routine | Purpose |
| --- | --- |
| `playerHasPermission(player, bit)` | True for the bit or for uber (bit 0). |
| `setPlayerPermissions(actor, target, mask, grant)` | Grant or revoke bits 1-30 all-or-nothing, record each changed bit in `permissionChanges`; new mask or a negative code (-1 to -8). |
| `banPlayer(actor, target, seconds or NULL, reason)` | Temporary or permanent ban of account, last address and installation. |
| `liftPlayerBan(actor, target, permanent)` | Lift active temporary or permanent bans. |
| `mutePlayer(actor, target, seconds)`, `unmutePlayer(actor, target)` | Timed mutes (1 minute to 7 days), needs bit 3. |
| `activeMuteSeconds(player, ip, clientID)` | Seconds left of the longest mute reaching a login, or NULL. |
| `resetPreferredNameByModerator(actor, target)` | Needs bit 4; refuses uber targets for non-uber actors. |
| `issueAdminCode(actor or NULL, target)`, `randomAdminCode()` | New eight-character code for the target's last installation (NULL actor = database owner). |
| `tryAdminUnlock(player, clientID, hash)` | Check an entered code, count failures, apply doubling lockouts. |
| `revokeAdminCodes(actor or NULL, target)` | Delete all of the target's codes. |
| `pruneChatMessages()` | Delete one bounded batch (at most 5000) of chat rows older than 14 days. |

## Runs and progress

| Routine | Purpose |
| --- | --- |
| `createRunID(player, map)` | New run row; returns runID. |
| `createRunInstance(run)` | Increment and return `instanceNumber`, claiming the run for this session. |
| `savePosition(run, instance, x, y, z, angles, totals, counters, checkpoint, FPSMode, flags, entTargetName, numOfEnt)` | Locks the run, checks ownership, stores the next save and the run's totals; an exact repeat of the last save is accepted without a new row. Reports another session only when the instance really changed. |
| `checkpointPassed(run, cp, time, saves, loads, rpgJumps, launches, doubles, FPSMode, ele, any, tas, instance)` | Store or improve one `checkpointStatistics` row; all fields come from the same pass, older or equal passes change nothing. |
| `runFinished(run, cp, FPSMode, ele, any, hb, tas, instance)` | Record the finish and its category once; an already finished run keeps its category. `tutorial` and `oldschool` are written by the game just before. |
| `saveRun(run, instance, label)` | Keep a run in the player's list with an optional label. |
| `historyLoad(map, player, run)` | Claim an unfinished run of this player and map for loading: increments and returns `instanceNumber`, or NULL when the run is finished or not theirs. |
| `getMapID(mapname)` | Map ID, creating the map row on first use. |
| `setMapInfo(mapname, mapper1-3, releaseDate)` (procedure) | Map details and mapper links. |

## Checkpoints, demos, clips and shop

| Routine | Purpose |
| --- | --- |
| `rebuildCheckpointRoutes(map)` (procedure) | Recompute `checkpointRoutes` from reachable finishes; runs inside the publisher's transaction. |
| `publishDemo(run)` (procedure) | One complete publication transaction: categories, winners, receipts, payload cleanup. Safe to retry with its receipt. |
| `countClipView(session, clip, viewer)` (procedure) | Count a clip view once per player and session. |
| `shopBuyOrEquip(account, itemKey, equipOnly, quotedPrice)` (procedure) | Lock the shop account, validate catalogue, ownership, price and balance, then buy and/or equip in one transaction. |

## Triggers

Every trigger is named `safety_<table>_insert` or `safety_<table>_update` and
only refuses invalid rows (migrations 020-021). They exist on
`challengeCompletions`, `checkpointBrothers`, `checkpointConnections`,
`checkpointRoutes`, `checkpointStatistics`, `checkpoints` (update),
`demoRuns`, `playerRuns`, `playerSaves` and `routes`. They reject:

- links between checkpoints of different maps, self links, and alternatives,
  memberships, statistics, saves, finishes, route starts and demos that point
  across maps;
- changing the map of an existing row;
- challenge completions whose run belongs to another player.

When an insert fails with a trigger message, the data is wrong, not the
trigger. Never drop or bypass one to make a fixture pass.

## Changing a routine

Redefine it in a new migration (`DROP FUNCTION IF EXISTS` then `CREATE`),
keeping its signature unless every caller changes in the same release. Use
named `_<name>Bit` variables for permission bits. Keep the definer and
`SQL SECURITY` the earlier definition used: `runtime_access.py` relies on
definer routines for account creation and atomic purchases. Add the routine's
result codes to the migration comment and to the matching doc page.
