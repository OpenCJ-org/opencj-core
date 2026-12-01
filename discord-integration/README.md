# Discord chat bridge

Relays chat between one game server and one Discord channel. The public channel also gets:

- joins, leaves and map changes, naming the vote when players voted for the new map;
- new server records (time or RPGs, with the run's FPS mode and other settings);
- the first finish of a route on the server;
- a player reaching a new challenge level, with the challenges that got them there;
- maps an uber-admin adds to or removes from the vote pool with `!map add|remove <map>`;
- on main servers only, the server going offline (after 30 seconds without the game)
  and coming back online, named by `servername`.

Ordinary finishes and single challenge completions are not posted. Tutorial, assisted
(noclip, speed mode, teleport, paused) and hard TAS results never reach Discord; the
game decides this, see `server-gsc/opencj/recordnotices.gsc` and `challenges.gsc`.

An optional private moderation channel gets kicks, bans and lifted bans, mutes,
permission changes, map pool changes (with who made them), forced renames, record-name
changes and players' name changes.
Without that channel these are not posted at all. Player and map names are bold, and
only notable events start with an emoji.

Text from Discord is shown to every player, so it loses the characters the game
refuses from its own players (`%`, `&`, `~`, quotes, backslashes, control and
non-ASCII characters), and at most 5 Discord messages per 5 seconds are relayed;
further ones are skipped and counted in the bridge log.

Managed password-protected servers keep the whole bridge off. Applying public access in setup activates a configured bridge.

Installations made with `dev-tools/setup` set this up for you; these notes are for
running it by hand.

## Configuration

Create `config_<game>` (for example `config_cod4`) in the working directory:

```
token=<bot token>
guildid=<ID of the Discord server>
channelid=<ID of the channel the bot reads and writes>
# Optional: Discord users that players may ping from the game by typing @name.
mentionuserids=<user ID>,<user ID>
# Optional: private channel for moderation messages; it must not be the chat channel.
moderationchannelid=<channel ID>
# Optional: this server's name in moderation and online/offline messages.
servername=main-eu
# Optional (default no): announce when this server goes offline and comes back online.
announceserverstatus=yes
```

Blank lines and lines starting with `#` are ignored. Players can never ping
`@everyone`, `@here`, roles, or users missing from `mentionuserids`.

The bot needs the Message Content intent, and permission to view the channels and send
messages in them.

The game and the bridge must be updated together: the event numbers in
`opencj_events.py`, `server-ext/opencj_discord.cpp` and `server-gsc/opencj/discord.gsc`
must match. Numbers 5 and 8 (every finish, every challenge) are retired and never reused.

## Socket

The bridge creates a Unix socket at the path in `OPENCJ_DISCORD_SOCKET`, and the game
server connects to the same path; a server without the variable does not use Discord.
Put the socket in a folder only the bridge and the game can use (for example mode 0770
with a shared group). The bridge refuses a folder every user can write to, and creates
the socket with mode 0660.

## Running

```
OPENCJ_DISCORD_SOCKET=/run/opencj-discord/events.sock python3 start.py cod4
```

The bridge logs to standard output.

## Tests

```
python3 -B dev-tools/scripts/test.py portable discord-socket
```
