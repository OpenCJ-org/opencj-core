"""Text cleaning for both directions of the bridge.

Game-bound text ends up inside a quoted server command, so it must not contain quotes,
backslashes or control characters. Discord-bound text is rendered as Markdown and can
mention people, so it is escaped and only explicitly allowed users can be pinged.
This module only uses the standard library so the portable tests can import it.
"""

import collections
import re

PLAYER_NAME_MIN_CHARACTERS = 2
PLAYER_NAME_MAX_CHARACTERS = 32
# CoD4 cuts chat lines at about 150 characters, and the "[Discord] name: " prefix uses part of that.
CHAT_MESSAGE_MAX_CHARACTERS = 128
TRUNCATION_MARKER = '...'

COLOR_CODE_PATTERN = re.compile(r'\^[0-9]')
CONTROL_CHARACTERS_PATTERN = re.compile(r'[\x00-\x1F\x7F]+')
# Quotes and backslashes would end or escape the quoted server command that carries chat text.
GAME_UNSAFE_CHARACTERS_PATTERN = re.compile(r'["\\]+')
# The game refuses these from its own players because CoD4 clients mishandle them in
# chat (see Gsc_Utils_ContainsIllegalChars in server-ext/gsc_custom_utils.cpp). Text
# from Discord is shown to the same clients, so it must not carry them either.
GAME_REJECTED_CHARACTERS_PATTERN = re.compile(r'[%&~]+')
# Every relayed line is a guaranteed command to each player in the game, and a client
# that falls too far behind on those is disconnected. A busy Discord channel must not
# be able to do that, so only this many lines are relayed per window.
RELAY_LINES_PER_WINDOW = 5
RELAY_WINDOW_SECONDS = 5.0
# Characters Discord can treat as Markdown, a mention (@, <@id>), a channel, emoji or
# timestamp reference (<#id>, <:name:id>, <t:...>) or a masked link. Headings and lists
# only start a line, and bridge messages always start with the bot's own text.
DISCORD_MARKUP_PATTERN = re.compile(r'([\\*_~`|<>\[\]()@])')
CUSTOM_EMOJI_PATTERN = re.compile(r'<a?:([A-Za-z0-9_]{1,32}):[0-9]{15,22}>')
MENTION_REQUEST_PATTERN = re.compile(r'@([^\s@]{1,32})')


def strip_color_codes(text):
    return COLOR_CODE_PATTERN.sub('', text)


def replace_control_characters(text):
    return CONTROL_CHARACTERS_PATTERN.sub(' ', text)


def truncate(text, max_characters):
    """Cut text to max_characters, marking the cut so readers know something is missing."""
    if len(text) <= max_characters:
        return text
    return text[:max_characters - len(TRUNCATION_MARKER)] + TRUNCATION_MARKER


def clean_game_text(text):
    """Text from the game without colour codes or control characters."""
    without_colors = strip_color_codes(text)
    return replace_control_characters(without_colors).strip()


def get_clean_name(name):
    """A player name safe to show, or None when too little readable text remains."""
    cleaned_name = clean_game_text(name)
    if len(cleaned_name) < PLAYER_NAME_MIN_CHARACTERS:
        return None
    return cleaned_name[:PLAYER_NAME_MAX_CHARACTERS]


def get_clean_message(message):
    """A chat message safe to show, or None when it is empty after cleaning."""
    cleaned_message = clean_game_text(message)
    if len(cleaned_message) == 0:
        return None
    return truncate(cleaned_message, CHAT_MESSAGE_MAX_CHARACTERS)


def to_game_text(text):
    """Discord text reduced to what the game chat can show and carry safely.

    The game chat only renders ASCII, so other characters (including emoji) are dropped.
    """
    ascii_text = text.encode('ascii', 'ignore').decode('ascii')
    without_colors = strip_color_codes(ascii_text)
    without_controls = replace_control_characters(without_colors)
    without_unsafe = GAME_UNSAFE_CHARACTERS_PATTERN.sub("'", without_controls)
    without_rejected = GAME_REJECTED_CHARACTERS_PATTERN.sub('', without_unsafe)
    return ' '.join(without_rejected.split())


class RelayLimiter:
    """Decide which Discord lines may still be relayed to the game in the current window."""

    def __init__(self, lines_per_window=RELAY_LINES_PER_WINDOW,
                 window_seconds=RELAY_WINDOW_SECONDS):
        self.lines_per_window = lines_per_window
        self.window_seconds = window_seconds
        self.relayed_at_seconds = collections.deque()
        self.skipped_lines = 0

    def allows(self, now_seconds):
        """Count one line at now_seconds; False when the window is already full."""
        while self.relayed_at_seconds and \
                now_seconds - self.relayed_at_seconds[0] >= self.window_seconds:
            self.relayed_at_seconds.popleft()
        if len(self.relayed_at_seconds) >= self.lines_per_window:
            self.skipped_lines += 1
            return False
        self.relayed_at_seconds.append(now_seconds)
        return True

    def take_skipped_count(self):
        """How many lines were refused since this was last asked, for one log line."""
        skipped_lines = self.skipped_lines
        self.skipped_lines = 0
        return skipped_lines


def replace_custom_emoji(text):
    """Show <:name:id> custom emoji as :name: in the game."""
    return CUSTOM_EMOJI_PATTERN.sub(r':\1:', text)


def escape_discord_markup(text):
    """Make text appear literally in Discord: no formatting, links or mentions."""
    return DISCORD_MARKUP_PATTERN.sub(r'\\\1', text)


def to_discord_text(text, mentionable_user_ids_by_name=None):
    """Escape game text for Discord, turning @name into a ping for allowed users only.

    mentionable_user_ids_by_name maps lowercase Discord names to user IDs. Anything else
    that looks like a mention, including @everyone, @here and <@id>, is shown as plain text.
    The caller must also restrict allowed_mentions to the same users, so a ping can never
    come from text that slipped past this function.
    """
    if not mentionable_user_ids_by_name:
        return escape_discord_markup(text)
    parts = []
    position = 0
    for request in MENTION_REQUEST_PATTERN.finditer(text):
        requested_name = request.group(1).lower()
        user_id = mentionable_user_ids_by_name.get(requested_name)
        if user_id is None:
            continue
        parts.append(escape_discord_markup(text[position:request.start()]))
        parts.append('<@' + str(user_id) + '>')
        position = request.end()
    parts.append(escape_discord_markup(text[position:]))
    return ''.join(parts)
