# Chat limits and cross-server chat

Current behavior of player chat in `server-gsc/opencj/chat.gsc` and
`server-gsc/opencj/events/playercommand.gsc`.

## Why chat is limited

Every chat line is sent to each player as a guaranteed command. The engine
disconnects a client that falls 128 guaranteed commands behind, so unlimited chat
would let one player disconnect everyone else. Engine flood protection
(`sv_floodProtect`) stays off so fast save/load binds are never swallowed; the mod
applies its own limits instead.

## Limits

| Limit | Value | When exceeded |
| --- | --- | --- |
| Chat lines per player (`say`, `say_team`, `!pm`) | 4 at once, then 1 every 2 seconds | The line is not shown, stored or sent to Discord. The player is told at most once every 3 seconds. |
| Commands per player | 30 per second | The command is dropped unhandled. |
| Relayed lines from other servers | 8 per poll (two polls per second) | Older lines of that poll are skipped. |

A long pause restores one burst of four lines, never more. There is no automatic
mute; moderators use `!mute`.

## Who can chat, and what reaches the engine

Chat is always handled by the mod, never by the engine's own chat, whatever the
spelling of the command (`say`, `SAY`, `Say_Team`). The engine's chat knows nothing
of mutes, ignore lists or the limits above, and its `$` and `/` prefixes run the
engine's in-game admin commands.

- A player can chat once their account and settings have loaded, also while dead.
  Before that, a line is refused with a notice.
- A `say` or `say_team` line whose first word is `!`, `.`, `/` or `$` followed by a
  letter is a command, never chat, whether or not the command exists. It is not
  shown to anyone, not relayed to other servers and not sent to Discord. An unknown
  or misspelled command is answered privately with "Command not found"; a known
  command with an unknown action or too many words is answered with its usage.
  A first word that starts otherwise is a command only when it names one, such as
  the camera's `!3p`. Lines such as `...`, `!!!` or `$5` stay ordinary chat.
- Chat commands (`!help`) run only while the player is ready: logged in, settings
  loaded, and playing or spectating. Typed at another moment, a command, known or
  not, is answered with "Commands are not available right now" and is not shown as
  chat.
- From the start of the end-of-map vote until the next map loads, chat is refused
  with a notice and every command except the vote menu's buttons is dropped.
  Queued saves, loads and respawns are dropped and every run counts as paused, so
  no run changes while the server is about to leave the map. Playing players are
  kept frozen. A player who is still logging in keeps the menu responses the
  login needs; they are shown the vote at once, but their ballot counts only
  after login. If anything closes a player's vote menu while the vote is on, the
  menu reports it and the server shows the vote again, at most once per second.
- While a player is not ready, only menu responses (`mr`) reach the engine, plus
  the scoreboard request (`score`) once the account is known. Menu responses carry
  the client's startup handshake, so they are allowed before login.

## Cross-server chat and retention

Public `say` lines are written to the `messages` table. Every server that shares
the database reads the newest lines from other servers twice per second and shows
them oldest first, prefixed with the sending server's ID. `say_team` lines stay on
their own server. A relayed line is not shown to a player who ignores its sender,
whether through `!ignore` or `!pignore`.

A server with a join password is hidden: chat typed on it is shown to its own
players only and is not written to `messages`, because other servers would show it
with the hidden server's name. Its players still see chat relayed from other servers.

Rows carry a `sentAt` time and are kept for 14 days. Each server calls
`pruneChatMessages()` at map start; one call deletes at most 5000 expired rows, so
a backlog is cleared over several map starts. Rows written before migration 032
count as written when that migration ran.

## Limits of this protection

Delivery of chat stays guaranteed. A burst from many players at once, or relayed
and Discord lines arriving together, can still fill a slow client's queue; the
limits above only stop a single player from doing so.
