---
name: opencj-discord
description: Add, change, review or debug what OpenCJ sends to or reads from Discord - the chat bridge between a game server and its channel, public announcements such as server records, first route finishes, rank ups, joins, map changes, votes and map pool changes, the private moderation channel, online and offline notices, host alert webhooks and the external monitor - including the event protocol between game and bridge, which results may never be posted, hidden (password-protected) servers that must stay completely silent, text escaping, mentions and rate limits. Use for any new notification or Discord-facing text. Also use opencj-coding-guidelines for code.
---

# OpenCJ and Discord

Two separate paths reach Discord:

1. **The chat bridge** (`discord-integration/`), one per game server: the game
   sends events over a private Unix socket to a Python bot that posts in that
   server's channel and relays channel messages back into the game.
2. **Host alerts** (`dev-tools/setup/maintenance.py`) post crashes, stopped
   services, disk space and failed jobs to an operator webhook, and an external
   monitor (`dev-tools/setup/monitor.py`) posts DOWN/RECOVERED from another
   machine.

Read `opencj-coding-guidelines` and the core instructions first, then
`discord-integration/README.md`, the Discord sections of
`docs/setup/server.md` and `docs/operations/server-administration.md`, and
`docs/reference/gameplay/chat.md`.

## Hidden servers stay silent

A server with a join password, or one that is not public, is hidden (for
example before a launch). **Nothing about it may reach Discord**: no chat,
presence, records, moderation, online/offline notice, and no host alert,
including in a private admin channel. Journal output is fine.

- Setup keeps the whole bridge off for such a server
  (`configuration.discord_bridge_active` requires `has_public_access`);
  applying public access turns a configured bridge on.
- `send_server_alert` keeps a hidden server's alerts in the journal;
  `send_host_alert` does the same for machine-wide alerts while every server on
  the machine is hidden.
- The external monitor does not know join passwords; anything it reports about
  a hidden server would break this rule, so set it up only for public targets.
- Any new notification, webhook or external report about a server must check
  public access first. Do not assume an admin-only channel is exempt; ask the
  user when unsure.

## What may be posted

The public channel is public. Post only notable events:

- chat (not from muted players), joins, leaves, map changes with the vote that
  chose the map, map pool changes;
- server records (time or RPGs) and the first finish of a route on the server,
  with the category label;
- a player reaching a new challenge level;
- on main servers with public access, offline (after 30 s) and back online.

Never post: ordinary finishes or single challenge completions (events 5 and 8
are retired and never reused); tutorial, assisted (noclip, speed mode,
teleport, paused) or hard TAS results. The **game** decides this before calling
the event (`recordnotices.gsc`, `challenges.gsc`); the bridge does not filter
categories. A new run mode must decide its Discord rule (see
`opencj-run-modes`).

The optional **moderation channel** gets kicks, bans and lifts, mutes,
permission changes, map pool changes with who made them, forced renames and
name changes, each prefixed with the server name. Without that channel they
are not posted at all; they never go to the public channel. The game sends
them through `moderation.gsc` `reportAction`.

## Event protocol

- One line per event: event number, then fields separated by `\x1f` (ASCII
  unit separator), ending in a newline. The game replaces separators and line
  breaks inside fields with spaces.
- Numbers must match in three places: `eGameEvent_t` in
  `server-ext/opencj_discord.cpp`, the comment table and calls in
  `server-gsc/opencj/discord.gsc`, and `discord-integration/opencj_events.py`.
  Only append; never renumber or reuse (5 and 8 are retired).
- Field length limits are constants in `opencj_events.py`
  (`*_MAX_CHARACTERS`); keep game-side text within them.
- The game and bridge ship together; a release that adds an event updates the
  engine (native socket code), scripts and bridge at once.

## Adding or changing an announcement

1. Decide channel (public or moderation), whether hidden servers and unranked
   categories are excluded (they always are), and whether it is notable enough;
   ordinary activity is not posted.
2. Game side: a `discord.gsc` function that sends the next event number; call
   it only after the category and eligibility checks. If the engine socket code
   must change, follow `opencj-engine`.
3. Bridge side: an event class and parser in `opencj_events.py`, a formatter in
   `announcements.py` (bold player and map names, emoji only for notable
   events), routing in `opencj_discord.py`.
4. Text from players is escaped for Discord markdown and mentions; players can
   never ping `@everyone`, `@here`, roles or users outside `mentionuserids`.
5. Text from Discord into the game loses characters the game refuses (`%`, `&`,
   `~`, quotes, backslashes, control and non-ASCII characters) and is limited
   to 5 messages per 5 seconds; keep those limits.
6. Update the README event list, the setup and administration docs if the
   operator sees something new, and the tests.

## Configuration and isolation

- Bridge config `config_<game>` (token, guild, channel, optional mentions,
  moderation channel, server name, status announcements); socket path from
  `OPENCJ_DISCORD_SOCKET`. Tokens live only in the root-only installation
  record and the bridge's private config; never print or commit them.
- Each server has its own socket folder; a bridge reads no database and
  accepts messages only from its own guild and channel. Setup refuses two
  bridges on one channel and a moderation channel that is any server's chat
  channel.

## Tests

- `discord-socket` (portable): framing, reconnects, socket permissions, event
  parsing, escaping, mention allow list, config, every message's wording,
  moderation routing, map vote naming, online/offline.
- `notifications-engine`: which first finishes and level-ups the game sends
  (hard TAS left out).
- `setup-unit` / `server-setup`: a private server has no active bridge,
  applying public access enables it, hidden servers' alerts stay in the
  journal.
- None of these use a real Discord account; say so when reporting.
