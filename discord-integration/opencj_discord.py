"""Discord side of the bridge: posts game events to one channel and relays its chat to the game."""

import asyncio
import logging
import time

import discord

from announcements import MODERATION_CHANNEL, GameEventMessages
from opencj_events import PlayerMessageEvent, ServerOfflineEvent
from util import (CHAT_MESSAGE_MAX_CHARACTERS, PLAYER_NAME_MAX_CHARACTERS, PLAYER_NAME_MIN_CHARACTERS,
                  RelayLimiter,
                  replace_custom_emoji, to_game_text, truncate)

LOG = logging.getLogger(__name__)

# Game events wait here while Discord is slow or unreachable; beyond this the newest are dropped.
GAME_EVENT_QUEUE_MAX_EVENTS = 200
# Discord limits presence changes, and joins and leaves can come in bursts.
PRESENCE_UPDATE_INTERVAL_SECONDS = 15
# Allowed users can change their names, so look them up again now and then.
MENTION_NAMES_REFRESH_SECONDS = 600
# A map change keeps the game connected, but the game also reconnects after a socket error.
# Only a game that stays away this long (a crash, stop or restart) is announced as offline.
GAME_RECONNECT_GRACE_SECONDS = 30
UNKNOWN_DISCORD_NAME = 'Discord user'
RELAYED_MESSAGE_TYPES = (discord.MessageType.default, discord.MessageType.reply)



def game_safe_author_name(author):
    """The Discord author's name as the game can show it, falling back when nothing readable is left."""
    for candidate in (author.display_name, author.name):
        name = to_game_text(candidate)[:PLAYER_NAME_MAX_CHARACTERS]
        if len(name) >= PLAYER_NAME_MIN_CHARACTERS:
            return name
    return UNKNOWN_DISCORD_NAME


def game_text_for_message(message):
    """Discord message text as one game chat line: mentions as @name, emoji as :name:, files noted."""
    text = replace_custom_emoji(message.clean_content)
    if message.attachments:
        text = text + ' [attachment]'
    if message.stickers:
        text = text + ' [sticker]'
    game_text = to_game_text(text)
    return truncate(game_text, CHAT_MESSAGE_MAX_CHARACTERS)


class OpenCJDiscord(discord.Client):
    """Discord client for one channel, used by and using the game server listener."""

    def __init__(self, config):
        intents = discord.Intents.default()
        intents.message_content = True
        intents.messages = True
        # Pings are only possible for the configured users, whatever text reaches Discord.
        allowed_mentions = discord.AllowedMentions(
            everyone=False,
            roles=False,
            replied_user=False,
            users=[discord.Object(user_id) for user_id in config.mentionable_user_ids],
        )
        super().__init__(intents=intents, allowed_mentions=allowed_mentions)
        self.config = config
        self.gameserver = None
        self.relay_limiter = RelayLimiter()
        self.channel = None
        self.moderation_channel = None
        self.event_messages = GameEventMessages(
            server_name=config.server_name,
            announces_server_status=config.announces_server_status,
            has_moderation_channel=config.moderation_channel_id is not None)
        self.offline_timer = None
        self.shown_status = None
        self.mentionable_user_ids_by_name = {}
        self.mention_names_loaded_at = None
        self.dropped_event_count = 0
        self.game_events = asyncio.Queue(maxsize=GAME_EVENT_QUEUE_MAX_EVENTS)

    def set_gameserver(self, gameserver):
        self.gameserver = gameserver

    async def setup_hook(self):
        # One sender keeps channel messages in the order the game sent them.
        self.loop.create_task(self.send_game_events())
        self.loop.create_task(self.update_presence_periodically())

    def queue_game_event(self, event):
        """Called by the listener for each game event; never waits on Discord."""
        try:
            self.game_events.put_nowait(event)
        except asyncio.QueueFull:
            if self.dropped_event_count == 0:
                LOG.warning('Discord is not keeping up, dropping game events')
            self.dropped_event_count += 1

    async def on_ready(self):
        LOG.info('Logged in to Discord as %s', self.user)
        # A fresh gateway session starts without our presence, so show it again.
        self.shown_status = None

    def on_game_connected(self):
        """Called by the listener; a game back within the grace period was never offline."""
        if self.offline_timer is not None:
            self.offline_timer.cancel()
            self.offline_timer = None

    def on_game_disconnected(self):
        """Called by the listener; announces the server offline if the game stays away."""
        if not self.config.announces_server_status:
            return
        if self.offline_timer is not None:
            self.offline_timer.cancel()
        self.offline_timer = self.loop.create_task(self.queue_offline_after_grace())

    async def queue_offline_after_grace(self):
        await asyncio.sleep(GAME_RECONNECT_GRACE_SECONDS)
        self.offline_timer = None
        self.queue_game_event(ServerOfflineEvent())

    async def get_chat_channel(self):
        if self.channel is None:
            channel = self.get_channel(self.config.channel_id)
            if channel is None:
                channel = await self.fetch_channel(self.config.channel_id)
            self.channel = channel
        return self.channel

    async def get_moderation_channel(self):
        if self.moderation_channel is None:
            channel_id = self.config.moderation_channel_id
            channel = self.get_channel(channel_id)
            if channel is None:
                channel = await self.fetch_channel(channel_id)
            self.moderation_channel = channel
        return self.moderation_channel

    async def refresh_mention_names(self):
        """Map each allowed user's names (lowercase) to their ID so players can type @name."""
        if not self.config.mentionable_user_ids:
            return
        is_fresh = (self.mention_names_loaded_at is not None
                    and time.monotonic() - self.mention_names_loaded_at < MENTION_NAMES_REFRESH_SECONDS)
        if is_fresh:
            return
        guild = self.get_guild(self.config.guild_id)
        if guild is None:
            guild = await self.fetch_guild(self.config.guild_id)
        user_ids_by_name = {}
        for user_id in self.config.mentionable_user_ids:
            member = guild.get_member(user_id)
            if member is None:
                try:
                    member = await guild.fetch_member(user_id)
                except discord.NotFound:
                    LOG.warning('Mentionable user %d is not a member of the Discord server', user_id)
                    continue
            for name in (member.name, member.global_name, member.nick, member.display_name):
                if name:
                    user_ids_by_name[name.lower()] = user_id
        self.mentionable_user_ids_by_name = user_ids_by_name
        self.mention_names_loaded_at = time.monotonic()

    async def send_game_events(self):
        """Post queued game events to the channel one at a time, for as long as the bot runs.

        A failed post is logged and skipped, so one Discord error never stops later events.
        """
        await self.wait_until_ready()
        while True:
            event = await self.game_events.get()
            if self.dropped_event_count:
                LOG.warning('Dropped %d game events while Discord was not keeping up', self.dropped_event_count)
                self.dropped_event_count = 0
            if isinstance(event, PlayerMessageEvent) and '@' in event.message:
                try:
                    await self.refresh_mention_names()
                except discord.DiscordException as error:
                    # Still post the message; @names just stay plain text this time.
                    LOG.warning('Could not look up mentionable users: %r', error)
            messages = self.event_messages.messages_for(event, time.monotonic(),
                                                        self.mentionable_user_ids_by_name)
            for destination, text in messages:
                try:
                    if destination == MODERATION_CHANNEL:
                        channel = await self.get_moderation_channel()
                    else:
                        channel = await self.get_chat_channel()
                    await channel.send(text)
                except discord.DiscordException as error:
                    LOG.warning('Could not post game event to Discord: %r', error)

    async def update_presence_periodically(self):
        """Show the current map and player count as the bot's activity, at most once per interval."""
        await self.wait_until_ready()
        while True:
            status = self.event_messages.current_status()
            if status != self.shown_status and self.is_ready():
                try:
                    await self.change_presence(activity=discord.Game(name=status))
                    self.shown_status = status
                except discord.DiscordException as error:
                    LOG.warning('Could not update Discord presence: %r', error)
            await asyncio.sleep(PRESENCE_UPDATE_INTERVAL_SECONDS)

    def is_relayed_message(self, message):
        """Only people's ordinary messages in the configured channel go to the game."""
        if message.guild is None:
            return False
        if message.guild.id != self.config.guild_id or message.channel.id != self.config.channel_id:
            return False
        # Other bots and webhooks (including other bridges) could echo messages back and forth.
        if message.author.bot or message.webhook_id is not None:
            return False
        return message.type in RELAYED_MESSAGE_TYPES

    async def on_message(self, message):
        """Relay one Discord message to the game as a single cleaned chat line."""
        if not self.is_relayed_message(message):
            return
        if self.gameserver is None:
            LOG.info('Received a Discord message before the game server listener was set up')
            return
        text = game_text_for_message(message)
        if len(text) == 0:
            return
        if not self.relay_limiter.allows(time.monotonic()):
            return
        skipped_lines = self.relay_limiter.take_skipped_count()
        if skipped_lines:
            LOG.info('Skipped %d Discord messages: more than the game is sent per window',
                     skipped_lines)
        await self.gameserver.on_discord_message(game_safe_author_name(message.author), text)
