"""Game events and the wire format the game server uses to send them.

Each event is one line: the event number, then its fields, separated by FIELD_SEPARATOR
and ended by a line break. The game replaces separators and line breaks inside fields
with spaces before sending, so names and messages can contain any other character.
"""

from dataclasses import dataclass
import logging

from util import clean_game_text, get_clean_message, get_clean_name

LOG = logging.getLogger(__name__)

# ASCII unit separator: players cannot type it, unlike the ';' the protocol used before.
FIELD_SEPARATOR = '\x1f'

# These numbers match eGameEvent_t in server-ext/opencj_discord.cpp and the calls in
# server-gsc/opencj/discord.gsc. Never renumber them; only append.
EVENT_PLAYER_MESSAGE = 0
EVENT_MAP_STARTED = 1
EVENT_PLAYER_COUNT_CHANGED = 2
EVENT_PLAYER_JOINED = 3
EVENT_PLAYER_LEFT = 4
# 5 was every finished run and 8 every completed challenge; both are retired and not reused.
EVENT_PLAYER_RENAMED = 6
EVENT_SERVER_RECORD = 7
EVENT_RANK_UP = 9
EVENT_FIRST_ROUTE_FINISH = 10
EVENT_MAP_POOL_CHANGED = 11
EVENT_MAP_VOTE_PASSED = 12
EVENT_SERVER_STARTED = 13
EVENT_MODERATION_ACTION = 14

MAP_NAME_MAX_CHARACTERS = 64
ROUTE_NAME_MAX_CHARACTERS = 64
RUN_TIME_MAX_CHARACTERS = 32
# "Standard FPS, checkpoints, elevators, halfbeat, TAS" is the longest label recordNotices builds.
RECORD_CATEGORY_MAX_CHARACTERS = 80
# Both boards together, for example "time: tied, 2 fewer RPGs; RPGs: tied, 0:02.000 faster".
RECORD_IMPROVEMENT_MAX_CHARACTERS = 120
# At most five challenge labels of one map, for example "Hard under 1:00:00, Hard".
CHALLENGE_LABELS_MAX_CHARACTERS = 200
# How the game names a map pool change.
MAP_POOL_CHANGES = {'added': True, 'removed': False}
# "4 yes, 1 no" or "12 votes".
VOTE_RESULT_MAX_CHARACTERS = 40
# Moderation messages name players as "Name (#playerID)": a 32-character name plus the ID.
MODERATION_NAME_MAX_CHARACTERS = 48
# For example "lifted the temporary ban on" or "granted tempban to".
MODERATION_ACTION_MAX_CHARACTERS = 60
# For example "for 6d 23h 59m" or "to <a forced name>".
MODERATION_DETAIL_MAX_CHARACTERS = 64
# Kick and ban reasons are at most 150 characters (moderation.gsc).
MODERATION_REASON_MAX_CHARACTERS = 150
# Enough of a rejected line to recognise it in the log without flooding it.
LOGGED_LINE_MAX_CHARACTERS = 80


@dataclass(frozen=True)
class PlayerMessageEvent:
    player_name: str
    message: str


@dataclass(frozen=True)
class MapStartedEvent:
    map_name: str


@dataclass(frozen=True)
class PlayerCountChangedEvent:
    player_count: int


@dataclass(frozen=True)
class PlayerJoinedEvent:
    player_name: str


@dataclass(frozen=True)
class PlayerLeftEvent:
    player_name: str


@dataclass(frozen=True)
class PlayerRenamedEvent:
    old_name: str
    new_name: str


@dataclass(frozen=True)
class ServerRecordEvent:
    """A finish that beat the server record of its exact category (time, RPGs or both)."""
    player_name: str
    map_name: str
    route_name: str
    category_label: str
    time_text: str
    rpg_count: int
    improvement_text: str


@dataclass(frozen=True)
class RankUpEvent:
    """A new challenge level, with the challenges of map_name that the run completed."""
    player_name: str
    level: int
    map_name: str
    challenge_labels: str


@dataclass(frozen=True)
class FirstRouteFinishEvent:
    """The first finish of a route on this server."""
    player_name: str
    map_name: str
    route_name: str
    category_label: str
    time_text: str
    rpg_count: int


@dataclass(frozen=True)
class MapPoolChangedEvent:
    """An uber-admin added a map to the vote pool (is_added) or removed it."""
    map_name: str
    is_added: bool


@dataclass(frozen=True)
class MapVotePassedEvent:
    """Sent just before the map changes; vote_text is for example "4 yes, 1 no"."""
    map_name: str
    vote_text: str


@dataclass(frozen=True)
class ServerStartedEvent:
    """Sent once per game server process, so a reconnect is not mistaken for a start."""
    map_name: str


@dataclass(frozen=True)
class ModerationActionEvent:
    """Read as "<moderator> <action> <target> <detail>: <reason>"; detail and reason may be empty."""
    moderator_name: str
    action: str
    target_name: str
    detail: str
    reason: str


@dataclass(frozen=True)
class ServerOfflineEvent:
    """Made by the bridge, never sent by the game: the game stayed disconnected."""


def clean_label(text, max_characters):
    """Map, route and time labels: readable text or None."""
    cleaned_label = clean_game_text(text)[:max_characters]
    if len(cleaned_label) == 0:
        return None
    return cleaned_label


def parse_player_message(fields):
    if len(fields) != 2:
        return None
    player_name = get_clean_name(fields[0])
    message = get_clean_message(fields[1])
    if player_name is None or message is None:
        return None
    return PlayerMessageEvent(player_name, message)


def parse_map_started(fields):
    if len(fields) != 1:
        return None
    map_name = clean_label(fields[0], MAP_NAME_MAX_CHARACTERS)
    if map_name is None:
        return None
    return MapStartedEvent(map_name)


def parse_player_count_changed(fields):
    if len(fields) != 1:
        return None
    player_count = int(fields[0])
    if player_count < 0:
        return None
    return PlayerCountChangedEvent(player_count)


def parse_player_joined(fields):
    if len(fields) != 1:
        return None
    player_name = get_clean_name(fields[0])
    if player_name is None:
        return None
    return PlayerJoinedEvent(player_name)


def parse_player_left(fields):
    if len(fields) != 1:
        return None
    player_name = get_clean_name(fields[0])
    if player_name is None:
        return None
    return PlayerLeftEvent(player_name)


def parse_player_renamed(fields):
    if len(fields) != 2:
        return None
    old_name = get_clean_name(fields[0])
    new_name = get_clean_name(fields[1])
    if old_name is None or new_name is None or old_name == new_name:
        return None
    return PlayerRenamedEvent(old_name, new_name)


def parse_server_record(fields):
    if len(fields) != 7:
        return None
    player_name = get_clean_name(fields[0])
    map_name = clean_label(fields[1], MAP_NAME_MAX_CHARACTERS)
    route_name = clean_label(fields[2], ROUTE_NAME_MAX_CHARACTERS)
    category_label = clean_label(fields[3], RECORD_CATEGORY_MAX_CHARACTERS)
    time_text = clean_label(fields[4], RUN_TIME_MAX_CHARACTERS)
    rpg_count = int(fields[5])
    improvement_text = clean_label(fields[6], RECORD_IMPROVEMENT_MAX_CHARACTERS)
    labels = (player_name, map_name, route_name, category_label, time_text, improvement_text)
    has_every_label = all(label is not None for label in labels)
    if not has_every_label or rpg_count < 0:
        return None
    return ServerRecordEvent(player_name, map_name, route_name, category_label, time_text, rpg_count,
                             improvement_text)


def parse_rank_up(fields):
    if len(fields) != 4:
        return None
    player_name = get_clean_name(fields[0])
    level = int(fields[1])
    map_name = clean_label(fields[2], MAP_NAME_MAX_CHARACTERS)
    challenge_labels = clean_label(fields[3], CHALLENGE_LABELS_MAX_CHARACTERS)
    has_every_label = all(label is not None for label in (player_name, map_name, challenge_labels))
    # Everyone starts at level 1, so a level-up reaches at least level 2.
    if not has_every_label or level < 2:
        return None
    return RankUpEvent(player_name, level, map_name, challenge_labels)


def parse_first_route_finish(fields):
    if len(fields) != 6:
        return None
    player_name = get_clean_name(fields[0])
    map_name = clean_label(fields[1], MAP_NAME_MAX_CHARACTERS)
    route_name = clean_label(fields[2], ROUTE_NAME_MAX_CHARACTERS)
    category_label = clean_label(fields[3], RECORD_CATEGORY_MAX_CHARACTERS)
    time_text = clean_label(fields[4], RUN_TIME_MAX_CHARACTERS)
    rpg_count = int(fields[5])
    labels = (player_name, map_name, route_name, category_label, time_text)
    has_every_label = all(label is not None for label in labels)
    if not has_every_label or rpg_count < 0:
        return None
    return FirstRouteFinishEvent(player_name, map_name, route_name, category_label, time_text, rpg_count)


def parse_map_pool_changed(fields):
    if len(fields) != 2:
        return None
    map_name = clean_label(fields[0], MAP_NAME_MAX_CHARACTERS)
    is_added = MAP_POOL_CHANGES.get(fields[1])
    if map_name is None or is_added is None:
        return None
    return MapPoolChangedEvent(map_name, is_added)


def parse_map_vote_passed(fields):
    if len(fields) != 2:
        return None
    map_name = clean_label(fields[0], MAP_NAME_MAX_CHARACTERS)
    vote_text = clean_label(fields[1], VOTE_RESULT_MAX_CHARACTERS)
    if map_name is None or vote_text is None:
        return None
    return MapVotePassedEvent(map_name, vote_text)


def parse_server_started(fields):
    if len(fields) != 1:
        return None
    map_name = clean_label(fields[0], MAP_NAME_MAX_CHARACTERS)
    if map_name is None:
        return None
    return ServerStartedEvent(map_name)


def parse_moderation_action(fields):
    if len(fields) != 5:
        return None
    moderator_name = clean_label(fields[0], MODERATION_NAME_MAX_CHARACTERS)
    action = clean_label(fields[1], MODERATION_ACTION_MAX_CHARACTERS)
    target_name = clean_label(fields[2], MODERATION_NAME_MAX_CHARACTERS)
    if moderator_name is None or action is None or target_name is None:
        return None
    # Detail and reason are optional: an empty field stays an empty string.
    detail = clean_game_text(fields[3])[:MODERATION_DETAIL_MAX_CHARACTERS]
    reason = clean_game_text(fields[4])[:MODERATION_REASON_MAX_CHARACTERS]
    return ModerationActionEvent(moderator_name, action, target_name, detail, reason)


FIELD_PARSERS_BY_EVENT_NUMBER = {
    EVENT_PLAYER_MESSAGE: parse_player_message,
    EVENT_MAP_STARTED: parse_map_started,
    EVENT_PLAYER_COUNT_CHANGED: parse_player_count_changed,
    EVENT_PLAYER_JOINED: parse_player_joined,
    EVENT_PLAYER_LEFT: parse_player_left,
    EVENT_PLAYER_RENAMED: parse_player_renamed,
    EVENT_SERVER_RECORD: parse_server_record,
    EVENT_RANK_UP: parse_rank_up,
    EVENT_FIRST_ROUTE_FINISH: parse_first_route_finish,
    EVENT_MAP_POOL_CHANGED: parse_map_pool_changed,
    EVENT_MAP_VOTE_PASSED: parse_map_vote_passed,
    EVENT_SERVER_STARTED: parse_server_started,
    EVENT_MODERATION_ACTION: parse_moderation_action,
}


def parse_game_event(line):
    """Turn one received line (without its line break) into an event, or None.

    Never raises: a malformed line from the game must not stop the listener.
    """
    event_number_text, _, field_text = line.partition(FIELD_SEPARATOR)
    try:
        event_number = int(event_number_text)
    except ValueError:
        LOG.warning('Ignoring game line without an event number: %r', line[:LOGGED_LINE_MAX_CHARACTERS])
        return None
    parse_fields = FIELD_PARSERS_BY_EVENT_NUMBER.get(event_number)
    if parse_fields is None:
        LOG.warning('Ignoring unknown game event %d', event_number)
        return None
    fields = field_text.split(FIELD_SEPARATOR)
    try:
        event = parse_fields(fields)
    except ValueError:
        event = None
    if event is None:
        LOG.warning('Ignoring malformed game event %d: %r', event_number, line[:LOGGED_LINE_MAX_CHARACTERS])
    return event
