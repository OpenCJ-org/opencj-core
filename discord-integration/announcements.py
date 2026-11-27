"""Channel messages for game events.

Kept apart from opencj_discord so the portable tests can check the wording without discord.py.
Player and map names are bold; everything else is plain text. Only notable events get an
emoji, so they stand out between chat lines.
"""

from dataclasses import dataclass
import logging

from opencj_events import (FirstRouteFinishEvent, MapPoolChangedEvent, MapStartedEvent, MapVotePassedEvent,
                           ModerationActionEvent, PlayerCountChangedEvent, PlayerJoinedEvent, PlayerLeftEvent,
                           PlayerMessageEvent, PlayerRenamedEvent, RankUpEvent, ServerOfflineEvent,
                           ServerRecordEvent, ServerStartedEvent)
from util import escape_discord_markup, to_discord_text

LOG = logging.getLogger(__name__)

CHAT_CHANNEL = 'chat'
MODERATION_CHANNEL = 'moderation'
# A passed vote changes the map within seconds (5 s for a vote, 3 s after the end-of-map
# vote). A vote result older than this belongs to a map change that never happened.
VOTE_RESULT_MAX_AGE_SECONDS = 120

RECORD_MARKER = '\U0001F3C6'  # trophy
FIRST_FINISH_MARKER = '\U0001F947'  # first place medal
RANK_UP_MARKER = '⭐'  # star
NEW_MAP_MARKER = '\U0001F195'  # NEW button
SERVER_ONLINE_MARKER = '\U0001F7E2'  # green circle
SERVER_OFFLINE_MARKER = '\U0001F534'  # red circle
MODERATION_MARKER = '\U0001F6E1️'  # shield


def bold(text):
    return '**' + escape_discord_markup(text) + '**'


def plain(text):
    return escape_discord_markup(text)


def map_and_route(map_name, route_name):
    return bold(map_name) + ' - ' + plain(route_name)


def format_rpg_count(rpg_count):
    if rpg_count == 1:
        return '1 RPG'
    return str(rpg_count) + ' RPGs'


def format_player_message(event, mentionable_user_ids_by_name):
    """Game chat; @name pings only the users in mentionable_user_ids_by_name."""
    return bold(event.player_name) + ': ' + to_discord_text(event.message, mentionable_user_ids_by_name)


def format_player_joined(event):
    return bold(event.player_name) + ' joined'


def format_player_left(event):
    return bold(event.player_name) + ' left'


def format_map_changed(map_name, vote_text):
    """vote_text is None when the map changed without a vote (for example the time limit)."""
    text = 'Map changed to ' + bold(map_name)
    if vote_text is not None:
        text += ' by vote (' + plain(vote_text) + ')'
    return text


def format_server_record(event):
    """For example: <trophy> **Name** set a server record on **mp_x** - main (125 FPS, checkpoints):
    1:02.345 with 3 RPGs (time: 0:00.512 faster)."""
    return (RECORD_MARKER + ' ' + bold(event.player_name) + ' set a server record on '
            + map_and_route(event.map_name, event.route_name) + ' (' + plain(event.category_label) + '): '
            + plain(event.time_text) + ' with ' + format_rpg_count(event.rpg_count)
            + ' (' + plain(event.improvement_text) + ')')


def format_first_route_finish(event):
    """For example: <medal> **Name** was the first to finish **mp_x** - main (125 FPS, checkpoints):
    1:02.345 with 3 RPGs."""
    return (FIRST_FINISH_MARKER + ' ' + bold(event.player_name) + ' was the first to finish '
            + map_and_route(event.map_name, event.route_name) + ' (' + plain(event.category_label) + '): '
            + plain(event.time_text) + ' with ' + format_rpg_count(event.rpg_count))


def format_rank_up(event):
    """For example: <star> **Name** reached level 4 by completing **mp_x** Hard under 1:00:00."""
    return (RANK_UP_MARKER + ' ' + bold(event.player_name) + ' reached level ' + str(event.level)
            + ' by completing ' + bold(event.map_name) + ' ' + plain(event.challenge_labels))


def format_map_pool_changed(event):
    """Only a new map is marked: players may want to try it, a removal is less of an event."""
    if event.is_added:
        return NEW_MAP_MARKER + ' ' + bold(event.map_name) + ' was added to the map pool'
    return bold(event.map_name) + ' was removed from the map pool'


def server_label(server_name):
    """Several servers may post in one channel, so status messages name their server."""
    if server_name is None:
        return 'The server'
    return bold(server_name)


def format_server_online(server_name, map_name):
    return SERVER_ONLINE_MARKER + ' ' + server_label(server_name) + ' is online on ' + bold(map_name)


def format_server_offline(server_name):
    return SERVER_OFFLINE_MARKER + ' ' + server_label(server_name) + ' is offline'


def moderation_prefix(server_name):
    """Several servers can share one moderation channel, so each message names its server."""
    if server_name is None:
        return ''
    return '[' + plain(server_name) + '] '


def format_moderation_action(event, server_name):
    """For example: [main] <shield> **Admin (#1)** banned **Player (#12)** for 7d 0h 0m: cheating."""
    text = (moderation_prefix(server_name) + MODERATION_MARKER + ' ' + bold(event.moderator_name) + ' '
            + plain(event.action) + ' ' + bold(event.target_name))
    if event.detail:
        text += ' ' + plain(event.detail)
    if event.reason:
        text += ': ' + plain(event.reason)
    return text


def format_player_renamed(event, server_name):
    """Renames go to the moderation channel, which keeps track of who is who."""
    return moderation_prefix(server_name) + bold(event.old_name) + ' is now known as ' + bold(event.new_name)


@dataclass(frozen=True)
class PendingVote:
    map_name: str
    vote_text: str
    received_at_seconds: float


class GameEventMessages:
    """Turns game events into (channel, text) messages and keeps the state they depend on.

    The state is the current map, the player count shown in the bot's status, a passed
    vote waiting for its map change, and whether the channel was told the server is offline.
    """

    def __init__(self, server_name=None, announces_server_status=False, has_moderation_channel=False):
        self.server_name = server_name
        self.announces_server_status = announces_server_status
        self.has_moderation_channel = has_moderation_channel
        self.map_name = None
        self.player_count = None
        self.pending_vote = None
        self.is_offline_announced = False

    def messages_for(self, event, now_seconds, mentionable_user_ids_by_name=None):
        """The messages to post for event, as a list of (channel, text); often empty."""
        if isinstance(event, PlayerMessageEvent):
            return [(CHAT_CHANNEL, format_player_message(event, mentionable_user_ids_by_name or {}))]
        if isinstance(event, PlayerJoinedEvent):
            return [(CHAT_CHANNEL, format_player_joined(event))]
        if isinstance(event, PlayerLeftEvent):
            return [(CHAT_CHANNEL, format_player_left(event))]
        if isinstance(event, ServerRecordEvent):
            return [(CHAT_CHANNEL, format_server_record(event))]
        if isinstance(event, FirstRouteFinishEvent):
            return [(CHAT_CHANNEL, format_first_route_finish(event))]
        if isinstance(event, RankUpEvent):
            return [(CHAT_CHANNEL, format_rank_up(event))]
        if isinstance(event, MapPoolChangedEvent):
            return [(CHAT_CHANNEL, format_map_pool_changed(event))]
        if isinstance(event, PlayerRenamedEvent):
            return self.moderation_message(format_player_renamed(event, self.server_name))
        if isinstance(event, ModerationActionEvent):
            return self.moderation_message(format_moderation_action(event, self.server_name))
        if isinstance(event, MapVotePassedEvent):
            self.pending_vote = PendingVote(event.map_name, event.vote_text, now_seconds)
            return []
        if isinstance(event, ServerStartedEvent):
            return self.on_server_started(event.map_name)
        if isinstance(event, MapStartedEvent):
            return self.on_map_started(event.map_name, now_seconds)
        if isinstance(event, ServerOfflineEvent):
            return self.on_server_offline()
        if isinstance(event, PlayerCountChangedEvent):
            self.player_count = event.player_count
            return []
        LOG.warning('Unhandled game event: %r', event)
        return []

    def moderation_message(self, text):
        # Without a moderation channel these are dropped: they must never reach the public channel.
        if not self.has_moderation_channel:
            return []
        return [(MODERATION_CHANNEL, text)]

    def on_server_started(self, map_name):
        self.map_name = map_name
        self.pending_vote = None
        return self.online_message(map_name)

    def online_message(self, map_name):
        was_offline_announced = self.is_offline_announced
        self.is_offline_announced = False
        if not self.announces_server_status and not was_offline_announced:
            return []
        return [(CHAT_CHANNEL, format_server_online(self.server_name, map_name))]

    def on_map_started(self, map_name, now_seconds):
        """The game repeats the map after every reconnect; only a real change is announced."""
        previous_map_name = self.map_name
        self.map_name = map_name
        pending_vote = self.pending_vote
        self.pending_vote = None
        if self.is_offline_announced:
            # The game came back without a new start, for example after a long hang.
            return self.online_message(map_name)
        # After a bridge restart the previous map is unknown, so nothing changed that we know of.
        if previous_map_name is None or previous_map_name == map_name:
            return []
        vote_text = None
        is_recent_vote = (pending_vote is not None
                          and now_seconds - pending_vote.received_at_seconds <= VOTE_RESULT_MAX_AGE_SECONDS)
        if is_recent_vote and pending_vote.map_name == map_name:
            vote_text = pending_vote.vote_text
        return [(CHAT_CHANNEL, format_map_changed(map_name, vote_text))]

    def on_server_offline(self):
        if not self.announces_server_status or self.is_offline_announced:
            return []
        self.is_offline_announced = True
        return [(CHAT_CHANNEL, format_server_offline(self.server_name))]

    def current_status(self):
        """The bot's activity: current map and player count."""
        map_label = self.map_name if self.map_name else 'unknown'
        count_label = str(self.player_count) if self.player_count is not None else '?'
        return map_label + ' (' + count_label + ')'
