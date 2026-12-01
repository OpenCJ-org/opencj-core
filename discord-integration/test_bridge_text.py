"""Parsing, escaping and configuration rules of the Discord bridge (standard library only)."""

import unittest

from announcements import (CHAT_CHANNEL, MODERATION_CHANNEL, VOTE_RESULT_MAX_AGE_SECONDS, GameEventMessages,
                           format_first_route_finish, format_map_pool_changed, format_moderation_action,
                           format_rank_up, format_server_record)
from bridge_config import parse_config
from opencj_events import (FIELD_SEPARATOR, FirstRouteFinishEvent, MapPoolChangedEvent, MapStartedEvent,
                           MapVotePassedEvent, ModerationActionEvent, PlayerCountChangedEvent, PlayerJoinedEvent,
                           PlayerLeftEvent, PlayerMessageEvent, PlayerRenamedEvent, RankUpEvent, ServerOfflineEvent,
                           ServerRecordEvent, ServerStartedEvent, parse_game_event)
from util import RelayLimiter, get_clean_name, to_discord_text, to_game_text

SOCKET_ENVIRONMENT = {'OPENCJ_DISCORD_SOCKET': '/run/opencj-discord/events.sock'}
FIXTURE_GUILD_ID = '100000000000000001'
FIXTURE_CHANNEL_ID = '100000000000000002'
FIXTURE_USER_ID = 100000000000000003
FIXTURE_MODERATION_CHANNEL_ID = '100000000000000004'


def game_line(*fields):
    return FIELD_SEPARATOR.join(str(field) for field in fields)


class GameEventParsingTests(unittest.TestCase):
    def test_semicolons_stay_inside_names_and_messages(self):
        event = parse_game_event(game_line(0, 'a;b', 'hi; there'))
        self.assertEqual(event, PlayerMessageEvent('a;b', 'hi; there'))

    def test_renamed_event_is_supported(self):
        event = parse_game_event(game_line(6, 'Old', 'New'))
        self.assertEqual(event, PlayerRenamedEvent('Old', 'New'))

    def test_malformed_lines_are_ignored_without_raising(self):
        with self.assertLogs('opencj_events', level='WARNING'):
            self.assertIsNone(parse_game_event('lo world'))
            self.assertIsNone(parse_game_event(game_line(2, 'many')))
            self.assertIsNone(parse_game_event(game_line(99, 'x')))
            # Retired numbers: every finished run (5) and every challenge (8) are no longer posted.
            self.assertIsNone(parse_game_event(game_line(5, 'Runner', 42, '1:02.345', 'mp_fixture', 'main')))
            self.assertIsNone(parse_game_event(game_line(8, 'Runner', 'mp_fixture', 'Hard', 6, 60, '')))

    def test_color_codes_and_controls_are_removed(self):
        self.assertEqual(parse_game_event(game_line(1, '^1mp_^2fixture')), MapStartedEvent('mp_fixture'))
        self.assertEqual(get_clean_name('^1A\x01B'), 'A B')
        self.assertIsNone(get_clean_name('^1x'))

    def test_player_count(self):
        self.assertEqual(parse_game_event(game_line(2, 0)), PlayerCountChangedEvent(0))

    def test_server_record_keeps_every_field(self):
        event = parse_game_event(game_line(7, '^1Runner', 'mp_fixture', 'main', '125 FPS, checkpoints',
                                           '1:02.345', 3, 'time: 0:00.512 faster'))
        expected = ServerRecordEvent('Runner', 'mp_fixture', 'main', '125 FPS, checkpoints', '1:02.345', 3,
                                     'time: 0:00.512 faster')
        self.assertEqual(event, expected)

    def test_new_events_keep_every_field(self):
        self.assertEqual(parse_game_event(game_line(9, 'Runner', 4, 'mp_fixture', 'Hard under 1:00:00, Hard')),
                         RankUpEvent('Runner', 4, 'mp_fixture', 'Hard under 1:00:00, Hard'))
        self.assertEqual(parse_game_event(game_line(10, 'Runner', 'mp_fixture', 'main', 'Any FPS, any%',
                                                    '0:59.000', 2)),
                         FirstRouteFinishEvent('Runner', 'mp_fixture', 'main', 'Any FPS, any%', '0:59.000', 2))
        self.assertEqual(parse_game_event(game_line(11, 'mp_fixture', 'added')),
                         MapPoolChangedEvent('mp_fixture', True))
        self.assertEqual(parse_game_event(game_line(11, 'mp_fixture', 'removed')),
                         MapPoolChangedEvent('mp_fixture', False))
        self.assertEqual(parse_game_event(game_line(12, 'mp_fixture', '4 yes, 1 no')),
                         MapVotePassedEvent('mp_fixture', '4 yes, 1 no'))
        self.assertEqual(parse_game_event(game_line(13, 'mp_fixture')), ServerStartedEvent('mp_fixture'))

    def test_moderation_detail_and_reason_are_optional(self):
        event = parse_game_event(game_line(14, 'Admin^7 (#1)', 'unmuted', 'Player^7 (#12)', '', ''))
        self.assertEqual(event, ModerationActionEvent('Admin (#1)', 'unmuted', 'Player (#12)', '', ''))

    def test_malformed_new_event_lines_are_ignored(self):
        record_without_improvement = game_line(7, 'Runner', 'mp_fixture', 'main', 'cat', '1:00', 3)
        record_with_negative_rpgs = game_line(7, 'Runner', 'mp_fixture', 'main', 'cat', '1:00', -1, 'x')
        rank_up_to_level_one = game_line(9, 'Runner', 1, 'mp_fixture', 'Hard')
        rank_up_without_challenges = game_line(9, 'Runner', 3, 'mp_fixture', '')
        first_finish_with_text_rpgs = game_line(10, 'Runner', 'mp_fixture', 'main', 'cat', '1:00', 'two')
        moderation_without_target = game_line(14, 'Admin', 'kicked', '', '', 'reason')
        unknown_pool_change = game_line(11, 'mp_fixture', 'renamed')
        with self.assertLogs('opencj_events', level='WARNING'):
            self.assertIsNone(parse_game_event(record_without_improvement))
            self.assertIsNone(parse_game_event(record_with_negative_rpgs))
            self.assertIsNone(parse_game_event(rank_up_to_level_one))
            self.assertIsNone(parse_game_event(rank_up_without_challenges))
            self.assertIsNone(parse_game_event(first_finish_with_text_rpgs))
            self.assertIsNone(parse_game_event(moderation_without_target))
            self.assertIsNone(parse_game_event(unknown_pool_change))


class AnnouncementTests(unittest.TestCase):
    def test_server_record_message(self):
        event = ServerRecordEvent('Run*ner', 'mp_fixture', 'main', '125 FPS, checkpoints', '1:02.345', 1,
                                  'time: 0:00.512 faster; RPGs: 2 fewer')
        expected = ('\U0001F3C6 **Run\\*ner** set a server record on **mp\\_fixture** - main '
                    '(125 FPS, checkpoints): 1:02.345 with 1 RPG (time: 0:00.512 faster; RPGs: 2 fewer)')
        self.assertEqual(format_server_record(event), expected)

    def test_route_markup_is_escaped(self):
        event = ServerRecordEvent('Runner', 'mp_x', 'a**b', 'Any FPS, any%', '0:59.000', 0, 'RPGs: 1 fewer')
        self.assertIn('**mp\\_x** - a\\*\\*b', format_server_record(event))
        self.assertIn('with 0 RPGs', format_server_record(event))

    def test_first_finish_rank_up_and_map_pool_messages(self):
        first_finish = FirstRouteFinishEvent('Runner', 'mp_x', 'main', 'Any FPS, any%', '0:59.000', 2)
        self.assertEqual(format_first_route_finish(first_finish),
                         '\U0001F947 **Runner** was the first to finish **mp\\_x** - main (Any FPS, any%): '
                         '0:59.000 with 2 RPGs')
        rank_up = RankUpEvent('Runner', 4, 'mp_x', 'Hard under 1:00:00, Hard')
        self.assertEqual(format_rank_up(rank_up),
                         '\u2B50 **Runner** reached level 4 by completing **mp\\_x** Hard under 1:00:00, Hard')
        self.assertEqual(format_map_pool_changed(MapPoolChangedEvent('mp_x', True)),
                         '\U0001F195 **mp\\_x** was added to the map pool')
        self.assertEqual(format_map_pool_changed(MapPoolChangedEvent('mp_x', False)),
                         '**mp\\_x** was removed from the map pool')

    def test_moderation_message_names_the_server(self):
        ban = ModerationActionEvent('Admin (#1)', 'banned', 'Player (#12)', 'for 7d 0h 0m', 'cheating')
        self.assertEqual(format_moderation_action(ban, 'main-eu'),
                         '[main-eu] \U0001F6E1\uFE0F **Admin \\(#1\\)** banned **Player \\(#12\\)** '
                         'for 7d 0h 0m: cheating')
        unmute = ModerationActionEvent('Admin (#1)', 'unmuted', 'Player (#12)', '', '')
        self.assertTrue(format_moderation_action(unmute, None).endswith('unmuted **Player \\(#12\\)**'))


class GameEventMessagesTests(unittest.TestCase):
    """Which events reach which channel, and the state behind map and server messages."""

    def test_joins_leaves_and_chat_go_to_the_public_channel(self):
        messages = GameEventMessages()
        self.assertEqual(messages.messages_for(PlayerJoinedEvent('Runner'), 0), [(CHAT_CHANNEL, '**Runner** joined')])
        self.assertEqual(messages.messages_for(PlayerLeftEvent('Runner'), 0), [(CHAT_CHANNEL, '**Runner** left')])
        self.assertEqual(messages.messages_for(PlayerMessageEvent('Runner', 'hi'), 0),
                         [(CHAT_CHANNEL, '**Runner**: hi')])

    def test_moderation_and_renames_never_reach_the_public_channel(self):
        kick = ModerationActionEvent('Admin (#1)', 'kicked', 'Player (#12)', '', 'spam')
        rename = PlayerRenamedEvent('Old', 'New')
        without_channel = GameEventMessages()
        self.assertEqual(without_channel.messages_for(kick, 0), [])
        self.assertEqual(without_channel.messages_for(rename, 0), [])
        with_channel = GameEventMessages(server_name='main', has_moderation_channel=True)
        self.assertEqual(with_channel.messages_for(rename, 0),
                         [(MODERATION_CHANNEL, '[main] **Old** is now known as **New**')])
        self.assertEqual(with_channel.messages_for(kick, 0)[0][0], MODERATION_CHANNEL)

    def test_map_change_after_a_vote_names_the_vote(self):
        messages = GameEventMessages()
        self.assertEqual(messages.messages_for(MapStartedEvent('mp_a'), 0), [],
                         'The first map after a bridge start is not a change')
        self.assertEqual(messages.messages_for(MapStartedEvent('mp_a'), 1), [], 'Reconnects repeat the map')
        messages.messages_for(MapVotePassedEvent('mp_b', '4 yes, 1 no'), 10)
        self.assertEqual(messages.messages_for(MapStartedEvent('mp_b'), 15),
                         [(CHAT_CHANNEL, 'Map changed to **mp\\_b** by vote (4 yes, 1 no)')])
        self.assertEqual(messages.messages_for(MapStartedEvent('mp_c'), 20),
                         [(CHAT_CHANNEL, 'Map changed to **mp\\_c**')], 'A vote is used once')

    def test_stale_or_other_map_vote_is_not_used(self):
        messages = GameEventMessages()
        messages.messages_for(MapStartedEvent('mp_a'), 0)
        messages.messages_for(MapVotePassedEvent('mp_b', '3 votes'), 0)
        late = VOTE_RESULT_MAX_AGE_SECONDS + 1
        self.assertEqual(messages.messages_for(MapStartedEvent('mp_b'), late),
                         [(CHAT_CHANNEL, 'Map changed to **mp\\_b**')])
        messages.messages_for(MapVotePassedEvent('mp_c', '3 votes'), late)
        self.assertEqual(messages.messages_for(MapStartedEvent('mp_d'), late),
                         [(CHAT_CHANNEL, 'Map changed to **mp\\_d**')])

    def test_main_server_announces_online_and_offline_once(self):
        messages = GameEventMessages(server_name='main-eu', announces_server_status=True)
        self.assertEqual(messages.messages_for(ServerStartedEvent('mp_a'), 0),
                         [(CHAT_CHANNEL, '\U0001F7E2 **main-eu** is online on **mp\\_a**')])
        self.assertEqual(messages.messages_for(MapStartedEvent('mp_a'), 0), [])
        self.assertEqual(messages.messages_for(ServerOfflineEvent(), 50),
                         [(CHAT_CHANNEL, '\U0001F534 **main-eu** is offline')])
        self.assertEqual(messages.messages_for(ServerOfflineEvent(), 60), [])
        # The game came back without a new process start (for example after a long hang).
        self.assertEqual(messages.messages_for(MapStartedEvent('mp_a'), 70),
                         [(CHAT_CHANNEL, '\U0001F7E2 **main-eu** is online on **mp\\_a**')])

    def test_status_without_a_server_name(self):
        messages = GameEventMessages(announces_server_status=True)
        self.assertEqual(messages.messages_for(ServerOfflineEvent(), 0),
                         [(CHAT_CHANNEL, '\U0001F534 The server is offline')])

    def test_other_servers_stay_quiet_about_their_status(self):
        messages = GameEventMessages(announces_server_status=False)
        self.assertEqual(messages.messages_for(ServerStartedEvent('mp_a'), 0), [])
        self.assertEqual(messages.messages_for(ServerOfflineEvent(), 50), [])
        self.assertEqual(messages.current_status(), 'mp_a (?)')
        messages.messages_for(PlayerCountChangedEvent(3), 0)
        self.assertEqual(messages.current_status(), 'mp_a (3)')


class DiscordTextTests(unittest.TestCase):
    def test_mass_and_raw_mentions_are_plain_text(self):
        escaped = to_discord_text('@everyone @here <@123456789012345678> <@&123456789012345678>')
        self.assertNotIn('<@', escaped)
        self.assertIn('\\@everyone', escaped)
        self.assertIn('\\@here', escaped)

    def test_markdown_is_escaped(self):
        self.assertEqual(to_discord_text('**bold** [x](http://e)'), '\\*\\*bold\\*\\* \\[x\\]\\(http://e\\)')

    def test_only_allowed_users_become_mentions(self):
        allowed = {'admin': FIXTURE_USER_ID}
        text = to_discord_text('hi @Admin and @someone', allowed)
        self.assertEqual(text, 'hi <@' + str(FIXTURE_USER_ID) + '> and \\@someone')

    def test_game_text_cannot_break_the_server_command(self):
        self.assertEqual(to_game_text('say "hi"\\ \n^1x é\U0001F600'), "say 'hi' x")

    def test_game_text_drops_characters_the_game_refuses_from_players(self):
        self.assertEqual(to_game_text('100% sure & ~done~ %s%n'), '100 sure done sn')
        self.assertEqual(to_game_text('%&~'), '')

    def test_relay_limit_allows_a_burst_then_waits_for_the_window(self):
        limiter = RelayLimiter(lines_per_window=3, window_seconds=5.0)
        self.assertEqual([limiter.allows(second) for second in (0.0, 0.1, 0.2, 0.3, 4.9)],
                         [True, True, True, False, False])
        self.assertEqual(limiter.take_skipped_count(), 2, 'refused lines are counted once')
        self.assertEqual(limiter.take_skipped_count(), 0)
        self.assertTrue(limiter.allows(5.0), 'the first line of the burst has left the window')
        self.assertFalse(limiter.allows(5.05), 'the other two lines are still inside it')


class ConfigTests(unittest.TestCase):
    def config_text(self, *extra_lines):
        lines = ['# bridge', 'token=fixture.token', '',
                 'guildid=' + FIXTURE_GUILD_ID, '', 'channelid=' + FIXTURE_CHANNEL_ID + '\n', *extra_lines]
        return '\n'.join(lines) + '\n'

    def test_blank_lines_comments_and_line_breaks_are_accepted(self):
        config = parse_config(self.config_text(), SOCKET_ENVIRONMENT)
        self.assertEqual(config.token, 'fixture.token')
        self.assertEqual(config.channel_id, int(FIXTURE_CHANNEL_ID))
        self.assertEqual(config.mentionable_user_ids, ())

    def test_moderation_channel_server_name_and_status(self):
        config = parse_config(self.config_text('moderationchannelid=' + FIXTURE_MODERATION_CHANNEL_ID,
                                               'servername=main-eu', 'announceserverstatus=yes'),
                              SOCKET_ENVIRONMENT)
        self.assertEqual(config.moderation_channel_id, int(FIXTURE_MODERATION_CHANNEL_ID))
        self.assertEqual(config.server_name, 'main-eu')
        self.assertTrue(config.announces_server_status)
        defaults = parse_config(self.config_text(), SOCKET_ENVIRONMENT)
        self.assertIsNone(defaults.moderation_channel_id)
        self.assertFalse(defaults.announces_server_status)

    def test_mentionable_users(self):
        config = parse_config(self.config_text('mentionuserids=' + str(FIXTURE_USER_ID) + ', '), SOCKET_ENVIRONMENT)
        self.assertEqual(config.mentionable_user_ids, (FIXTURE_USER_ID,))

    def test_invalid_configuration_is_rejected(self):
        with self.assertRaises(ValueError):
            parse_config(self.config_text('mentionuserids=abc'), SOCKET_ENVIRONMENT)
        with self.assertRaises(ValueError):
            parse_config(self.config_text('colour=red'), SOCKET_ENVIRONMENT)
        with self.assertRaises(ValueError):
            parse_config(self.config_text(), {})
        with self.assertRaises(ValueError):
            parse_config('token=x\n', SOCKET_ENVIRONMENT)
        # Moderation messages must never land in the public chat channel.
        with self.assertRaises(ValueError):
            parse_config(self.config_text('moderationchannelid=' + FIXTURE_CHANNEL_ID), SOCKET_ENVIRONMENT)
        with self.assertRaises(ValueError):
            parse_config(self.config_text('announceserverstatus=maybe'), SOCKET_ENVIRONMENT)
        with self.assertRaises(ValueError):
            parse_config(self.config_text('servername=main eu'), SOCKET_ENVIRONMENT)


if __name__ == '__main__':
    unittest.main()
