# Player votes

Players start votes with `!vote map <name>`, `!vote extend` and `!vote end`
(alias `!v`); the server also starts an extension vote by itself when five
minutes are left. A vote runs for 30 seconds. Players vote with the stock
`vote yes` / `vote no` commands (F1 and F2 by default), with
`openscriptmenu <menu> cjvoteyes|cjvoteno` binds, or with `!vote yes|no` in chat.
Implementation: `server-gsc/opencj/vote.gsc`.

## Who counts

Eligible players are logged-in players who voted, also after going AFK, and
logged-in players who did not vote and are not AFK. The count is redone when a
ballot changes, a player goes AFK or comes back, logs in or disconnects; a
disconnecting player's ballot is removed at once. A reconnecting player votes
again.

## Passing and failing

| Vote | Passes as soon as | Fails as soon as |
| --- | --- | --- |
| Change map, end map now | yes votes reach 60% of the eligible players, rounded up | yes can no longer reach that number |
| Extend time (30 minutes) | yes votes are more than half of the eligible players | yes can no longer reach that number |

A vote that runs out of time fails. Players who do not vote therefore keep the
current state: a map changes only when enough players actively want it. A player
who is the only eligible player passes a vote with their own yes.

## Map vote protection

- No map votes (change or end) in the first 10 minutes of a map.
- After a failed map vote, no new map vote for 5 minutes, for everyone.

Uber-admins and a player who is the only active player are exempt. The failed
map may be proposed again after the pause. Each player also keeps the existing
cooldowns: 2 minutes between votes they start and 5 minutes after joining.

## Vote panel

The panel in the bottom-right corner (`client-mod/cod4/ui_mp/hud.menu`, menu
`Vote`) shows the map's preview (or `opencj_map_generic` when the mod ships
none), a clock with a green plus for extensions or a muted stop sign for ending
the map; the title; how many
more yes votes are needed; each side's key or chat command with its count; and a
bar in which yes fills from the left and no from the right toward the centre
line that decides the vote. The player's own ballot fills its key box and gets a
check mark. A cyan strip along the top shrinks smoothly over the 30 seconds; it
is one server HUD element (drawn in the foreground, over a track the menu draws)
because menu items cannot animate on their own.
The key boxes show `KeyBinding("vote yes")`, or the chat command when that
command has no key.

Results still appear in the bottom-left message feed (`iprintln`); a passed map
change also shows the large centre text.
