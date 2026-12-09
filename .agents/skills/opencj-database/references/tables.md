# Tables and views

Current schema after migration 037 (`openCJ_cod4`). Check `information_schema`
before relying on a detail; a newer migration may have changed it. "Writer"
names the main code that changes the table. Times are milliseconds unless the
column is a timestamp.

## Maps, routes and servers

**mapids** - one row per map the database knows.
- `mapID` (PK, auto), `mapname` (unique, the BSP name such as `mp_mystic_v3`),
  `releaseDate`, `inRotation` (1 = in the vote pool; `!map add|remove`,
  uber only). A row alone does not put a map in the pool.
- Writer: `mapid.gsc` (`getMapID` creates on first load), `setMapInfo`,
  `maps.gsc`. Referenced by almost everything; map ownership of child rows can
  never change after creation (triggers).

**mappers**, **mapMappers** - mapper names (`mapperID`, unique `name`) and the
many-to-many link to maps. Writer: `setMapInfo` procedure (map details).

**mapPlays** - one row per map session that a logged-in player joined
(`mapPlayID`, `mapID`, `startedAt`). Inserted when the first player of a
session logs in, so empty-server map loads do not count. The website ranks map
popularity with it. Insert-only for gameplay.

**routes** - permanent route identity.
- `routeID` (PK, auto, never reused or renumbered), `mapID`, `routeName`
  (unique per map; rename keeps the ID), `cpID` (optional start checkpoint),
  `routeType` (`normal`, `bonus`, `secret`), `difficulty`, `colorRGB`.
- Demos, winners, challenges and finishes refer to `routeID`, never to names.
- Writer: checkpoint publication (`checkpointpublish.gsc`), `!cpc rename`.
  Details in `docs/reference/database/route-identity.md`.

**gameServers** - the in-game server browser.
- `serverID` (PK, the instance ID also shown in relayed chat), `serverName`,
  `address`, `location`, `mapName`, `playerCount`, `maxPlayers`, `listed`,
  `lastSeen`. Each server refreshes its own row (heartbeat, joins, map change);
  rows not refreshed recently are hidden, so a crashed server needs no cleanup.
- Writer: `serverlist.gsc`.

## Checkpoints

A route is a directed graph of checkpoints. Players trigger a checkpoint by
landing in one of its areas; the next checkpoints are its children.

**checkpoints** - one row per checkpoint.
- `cpID` (PK, auto), `mapID`.
- `x`, `y`, `z`: centre. Still used at runtime next to the area polygons.
- `radius`, `onGround`: the original sphere checkpoints (a radius trigger;
  `onGround` = only while standing). CoD4 areas live in `checkpointAreas`.
- `elevate`: the section leading to this checkpoint allows elevators without
  marking the run. `oldschool`: the same allowance for old school.
- `allowSave` (default 1): saving allowed in this checkpoint's section.
- `retired`: kept for history and statistics, but out of the live graph.
- `finishRouteID`: set on a finish checkpoint to the route it finishes;
  alternative finish areas share one route. NULL = not a finish.
- Writer: checkpoint editor publication. Deleting a checkpoint with saves,
  statistics or finishes is refused (migration 021); retire instead.

**checkpointAreas** - CoD4 landing polygons, one per checkpoint.
- `cpID` (PK), `mapID` (must equal the checkpoint's map), `draftName`
  (editor chain that owns it; formerly `routeName`), `ordinal` (position in
  that chain; unique with map and draft), `vertices` (polygon as text),
  `allowDoubleRPG` (the section leading here allows a second RPG in one jump),
  `sectionName` (shared authored geometry used by several routes),
  `platformRef` (moving platform the area rides on; NULL = stationary),
  `heightAbove` (extra trigger height above the landing plane).

**checkpointBrothers** - alternative landing areas. `cpID` (unique) points to
its `bigBrotherID`; records and statistics use the big brother (canonical)
checkpoint. Either area counts.

**checkpointConnections** - graph edges `cpID` -> `childcpID` (PK both). Unique
pairs; triggers refuse self links and links across maps.

**checkpointRoutes** - which routes each checkpoint belongs to (`cpID`,
`routeID`). Rebuilt from reachable finishes by `rebuildCheckpointRoutes` inside
the publisher's map-locked transaction; retired memberships survive.

**checkpointSectionColors** - colour per shared section (`mapID`,
`sectionName`, `colorRGB`).

## Accounts and identity

**playerInformation** - one row per account.
- `playerID` (PK, auto). `playerName`: the last in-game name (not the record
  name). `permissions`: permission bitmask (bit 0 uber; see
  `docs/reference/permissions.md`). `lastIP`, `lastClientID`: address and
  CoD4x player ID (game installation) of the last login, used by bans, mutes
  and admin codes. `mutedUntil`: legacy, unused since migration 036.
- Writer: `login.gsc`, `createNewAccount`, permission and moderation functions.

**playerLogin** - `tokenHash` (PK, SHA-256 of the four-number login token kept
in the player's game files) -> `playerID`. Tokens are never stored in clear
(migration 034); `getPlayerID`/`createNewAccount` hash them.

**playerInstallations** - (`playerID`, `clientID`) with `firstSeenAt`,
`lastSeenAt`: every game installation an account logged in from. A new
installation on an existing account is logged (copied-token signal); nothing is
blocked. Writer: `recordPlayerInstallation`.

**adminCodes** - second secret for accounts with permissions, per account and
installation (`playerID`, `clientID`): `salt`, `codeHash`, `failedAttempts`,
`lockedUntil`, `issuedByPlayerID`, `issuedAt`, `lastUnlockAt`. Only hashes.
Writer: `issueAdminCode`, `tryAdminUnlock`, `revokeAdminCodes`.

**playerNamePreferences** - record name: `preferredName` (unique, at most 15
characters), `changedAt` (cooldown). **preferredNameWriteLock** is a singleton
row that serializes claims across servers. **playerDisplayNames** (VIEW) =
preferred name, else `playerInformation.playerName`; use it for anything shown
on boards.

**nameModerationRules**, **nameModerationExceptions** - private name policy:
hashed normalized names (`nameHash`, `normalizedLength`, `matchMode` whole or
contains, `enabled`, `source`) and per-rule exceptions. Managed with
`manage-name-rules.py`; never commit real terms.

**settings** - catalogue of setting names (`settingID`, unique `settingName`),
created as settings register. **playerSettings** - per account values
(`playerID`, `settingID`, `value` as text). Writer: `settings.gsc`,
`setPlayerSetting`.

**playerIgnore** - `playerID` ignores `ignoreID` (chat and relayed chat).

## Moderation and permissions

**permissionChanges** - audit row per changed bit: `actorPlayerID`,
`targetPlayerID`, `permissionBit`, `granted`, `changedAt`.

**playerBans** - every ban ever made: `bannedPlayerID`, `bannedIP`,
`bannedClientID`, `expiresAt` (NULL = permanent), `reason`,
`bannedByPlayerID`, `createdAt`, `liftedAt`, `liftedByPlayerID`. Active while
`liftedAt` is NULL and `expiresAt` is NULL or in the future. Never deleted.

**playerMutes** - timed mutes, same shape and rules as bans (account, address,
installation; `expiresAt` required). Session-only mutes are not stored.

**messages** - public chat for cross-server relay: `messageID`, `playerID`,
`message`, `server` (sending server ID), `sentAt`. Kept 14 days;
`pruneChatMessages` deletes in bounded batches at map start. Hidden
(password) servers do not write here.

## Runs, progress and statistics

**playerRuns** - one row per run.
- `runID` (PK, auto, permanent), `playerID`, `mapID`.
- `finishcpID`: finish checkpoint reached; NULL = unfinished.
- `archived` (bit): removed from the player's run list (`!reset`, replaced
  runs); history stays.
- `timePlayed`, `saveCount`, `loadCount`, `explosiveLaunches` (RPGs fired):
  current totals of the run.
- `instanceNumber`: ownership generation. `createRunInstance` increments it
  whenever a session takes the run; writes and replies for an older instance
  are refused or ignored.
- `lastParsed`: legacy, not read by current scripts.
- `startTimeStamp`, `finishTimeStamp`, `lastUsedTimeStamp`.
- Category: `FPSMode` (`125`, `mix` shown as standard, `hax`), `ele`,
  `anyPct`, `hb` (halfbeat allowed), `hardTAS` (the one TAS category; the name
  predates merging hard and soft TAS), `tutorial`, `oldschool`.
  `runFinished` writes FPS, ele, any%, hb and TAS; the game writes
  `tutorial` and `oldschool` just before it. See `opencj-run-modes`.
- Writer: `createRunID`, `createRunInstance`, `runFinished`, `saveRun`,
  `playerruns.gsc`. Deleting a run with saves or statistics is refused.

**runLabels** - optional player label per run (`runID`, `runLabel`); not
unique and not identity.

**playerSaves** - every save of a run (`runID`, `saveNumber`).
- `x`, `y`, `z`, `alpha`, `beta`, `gamma` (origin and angles),
  `explosiveJumps`, `doubleExplosives` (counters at the save), `checkpointID`
  (checkpoint reached), `FPSMode`, `flags` (save flags below),
  `entTargetName`, `numOfEnt` (moving platform the player stood on, resolved
  per map).
- Save flags (`saveposition.gsc`, also hard-coded in SQL functions, never
  renumber): 1 cheating, 2 speed mode now, 4 speed mode ever, 8 has RPG,
  32 used elevator, 64 any%, 128 halfbeat allowed, 256 TAS, 512 tutorial,
  1024 old school.
- Writer: `savePosition` (locks the run row, checks ownership, accepts an exact
  repeat of the last save). Loads read it through `historyLoad` and
  `historysave.gsc`.

**checkpointStatistics** - one row per run and checkpoint passed (`runID`,
`cpID`): `timePlayed`, `saveCount`, `loadCount`, `explosiveJumps` (RPG jumps:
airborne RPG shots), `explosiveLaunches`, `doubleExplosives`, `FPSMode`,
`ele`, `anyPct`, `hardTAS` at that moment. Written by `checkpointPassed`, which
keeps all fields of one pass together and never lets an older or equal pass
replace a better one. Leaderboards read the finish checkpoint's row.

## Demos and clips

**demoRuns** - recording summary per run and category: `runID`, `mapID`,
`routeID`, `FPSMode`, `modeMask` (demo mode bits: 1 any%, 2 elevators,
4 halfbeat, 8 TAS, 16 old school), `timePlayed`, `explosiveJumps`,
`frameCount`, `ready` (all chunks uploaded), `createdAt`.

**demoChunks** - compressed recording payload (`runID`, `chunkNum`, `payload`).
Non-winning payloads are removed; receipts stay.

**demoWinners** - the playable demo per category: (`routeID`, `FPSMode`,
`modeMask`, `kind`) -> `runID`, with `kind` `speedrun`, `lowrpg` or
`walkthrough`. Must match its demoRuns category.

**demoPublications** - receipt per published run (`runID`, `publishedAt`) so
publication retries are unambiguous. Procedure `publishDemo`; see
`docs/reference/database/demo-publication.md`.

**demoClips**, **demoClipChunks** - player clips: `clipID`, `uploadToken`,
`mapID`, `playerID`, `description`, `scopeKey` (session or `permanent`),
`sessionID`, `slot`, origin, `frameCount`, `ready`, optional `RPGShots`,
`FPSMode`, `eleUsed`, `viewCount`; chunks hold the payload.

**demoClipSessions** (`sessionID`, `heartbeat`) and **demoClipViews**
(`sessionID`, `clipID`, `playerID`) - temporary session clips and one counted
view per player and session (`countClipView`).

## Challenges and shop

**challenges** - catalogue synced from `challenges.gsc` at startup:
`challengeKey` (PK, permanent), `tier`, `points`, `routeLabel`, `routeHint`
(help binding an unpublished route), `routeID`/`mapID` (permanent binding),
`maxTimeMs` (0 = none), `maxRPG` (-1 = none), `allowedModes`, `requiredModes`
(demo mode bits), `fpsModes` (comma list such as `125,mix`), `active`.

**challengeCompletions** - (`playerID`, `challengeKey`) with `runID` (NULL if
the supporting run was deleted), `completedAt`, `pointsAwarded` (reward at
first completion; spendable currency). Insert-only for gameplay.

**shopCatalog** - `itemKey`, `category`, `price`, `available`, `slot`; synced
from `shop.gsc`. **shopAccounts** - one row per account that bought or
equipped; `shopBuyOrEquip` locks it to serialize purchases per account across
servers.
**shopPurchases** - (`playerID`, `itemKey`) with `pointsSpent` (actual price
paid, never repriced) and `purchasedAt`. **shopEquipped** - one item per
(`playerID`, `slot`). Balance = sum of `pointsAwarded` minus `pointsSpent`.
All purchases go through `shopBuyOrEquip`.

## Country lookup

**geoIPReleases** (imported datasets with provider, version, SHA-256, counts),
**geoIPRanges** (`releaseID`, `startIP`, `endIP`, `country`), **geoIPState**
(singleton `activeReleaseID`), **geoIP** (older per-address table; current
lookups use the active release's ranges) and
**longCountry** (country code -> name and continent). Replaceable lookup data;
`getCountry`/`geoIPLookupCode` read them. Tools in `server-db/tools/geoip/`.

## Migrations

**schemaMigrations** - `version`, `filename`, `sha256`, `state` (`adopted`,
`applying`, `applied`), `appliedAt`, `schemaSha256`. Written only by
`migrate.py`; a row stuck in `applying` means an interrupted migration that
needs manual reconciliation, never a bypass.
