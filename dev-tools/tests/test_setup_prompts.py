"""Offline wizard choices, CSV player guards and confirmed SSH trust persistence."""

from contextlib import redirect_stdout
import io
import os
import re
import shlex
import subprocess
from pathlib import Path
import sys
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'dev-tools/setup'))
import configuration
import host_plan
import maintenance
import migration
import migration_share
import ssh_trust
import source_access
import terminal_ui

# Synthetic public key material; no account or private credential is involved.
HOST_KEY = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPBNM5HHAhq+WpTbMFZY5G1j9amBMpGYjtRo+K5kcpk8'


class SetupPromptTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.output = io.StringIO()
        capture = redirect_stdout(self.output)
        capture.__enter__()
        self.addCleanup(capture.__exit__, None, None, None)

    def assert_server_sections(self, context):
        headings = re.findall(r'^' + re.escape(context) + r'  /  Section ([^\n]+)$',
                              self.output.getvalue(), flags=re.MULTILINE)
        self.assertEqual(headings, [
            '1/6  /  Server details and connection',
            '2/6  /  Database and migration',
            '3/6  /  Game files, maps and downloads',
            '4/6  /  Player access and startup',
            '5/6  /  Discord integration',
            '6/6  /  Backups and database maintenance',
        ])

    def test_resume_announces_first_unfinished_server_and_saved_step(self):
        plan = {'instances': [{'name': 'main-eu'}, {'name': 'acceptance'}], 'completed': ['main-eu']}
        for name in ('main-eu', 'acceptance'):
            (self.root / name).mkdir()
        host_plan.save_json(self.root / 'main-eu/installation.json', {'state': 'ready'})
        target = self.root / 'acceptance/installation.json'
        for record, expected in ((None, 'Validate the server configuration'),
                                 ({'state': 'configured', 'image_id': 'built', 'migration': {'transport': 'ssh'}},
                                  'Check SSH access to the migration source'),
                                 ({'state': 'prepared'}, 'Set up the database'),
                                 ({'state': 'database-ready'}, 'Start services')):
            if record:
                host_plan.save_json(target, record)
            self.output.seek(0)
            self.output.truncate()
            host_plan.show_resume(self.root, plan)
            self.assertIn('Resuming installation 2/2  /  acceptance', self.output.getvalue())
            self.assertIn(expected, self.output.getvalue())
        host_plan.save_json(target, {'state': 'ready'})
        plan['completed'].append('acceptance')
        host_plan.show_resume(self.root, plan)
        self.assertIn('Rechecking the completed installation', self.output.getvalue())

    def test_noninteractive_activity_prints_one_label_and_preserves_errors(self):
        with self.assertRaisesRegex(RuntimeError, 'fixture failure'), terminal_ui.activity('Preparing files'):
            raise RuntimeError('fixture failure')
        self.assertEqual(self.output.getvalue().splitlines(), ['', '  --- Preparing files'])

    def test_interactive_activity_ends_with_its_outcome_instead_of_a_frozen_counter(self):
        with patch.object(self.output, 'isatty', return_value=True), \
                patch.dict(os.environ, {'NO_COLOR': '1', 'TERM': 'xterm'}), \
                patch.object(terminal_ui, 'PROGRESS_INTERVAL_SECONDS', 0.01):
            with terminal_ui.activity('Copying files'):
                time.sleep(0.05)
            with self.assertRaisesRegex(RuntimeError, 'fixture failure'), terminal_ui.activity('Checking files'):
                time.sleep(0.05)
                raise RuntimeError('fixture failure')
        lines = self.output.getvalue().split('\n')
        finished = [line.rsplit('\r', 1)[-1] for line in lines if 'Working...' in line]
        self.assertEqual(len(finished), 2, self.output.getvalue())
        self.assertRegex(finished[0], r'^  Done in 0m 00s')
        self.assertRegex(finished[1], r'^  Stopped after 0m 00s')

    def test_source_handoff_breaks_after_external_output_and_pastes_as_one_command(self):
        plan = {'ssh': {'key': str(self.root / 'reader'), 'user': 'ocjm-1234abcd'},
                'source_root': "/opt/Team's checkout", 'source_instance': '/srv/source with spaces',
                'intent': 'cutover', 'allowed_player': 'Player One, Player Two', 'game_source': 'steamcmd'}
        (self.root / 'reader.pub').write_text(HOST_KEY)
        def transfer(command, **kwargs):
            if fetch.call_count > 1:
                (Path(command[-1]) / 'manifest.json').write_text('{}')

        def confirm(prompt):
            print(prompt)
            return ''
        with patch.object(migration, 'reader_transfer', side_effect=lambda cfg, name, dest: ['rsync', dest]), \
                patch.object(migration, 'run', side_effect=transfer) as fetch, \
                patch.object(sys.stdin, 'isatty', return_value=True), \
                patch.object(self.output, 'isatty', return_value=True), \
                patch.dict(os.environ, {'COLUMNS': '52', 'NO_COLOR': '1'}), \
                patch('builtins.input', side_effect=confirm):
            print('Unloading Steam API...OK')
            with terminal_ui.activity('Installing the downloaded CoD4 files'):
                pass
            migration.read_source_receipt(self.root, plan, 'manifest.json', 'publish')
        text = self.output.getvalue()
        self.assertIn('Unloading Steam API...OK\n\n  --- Installing', text)
        self.assertIn('Waiting for manifest.json on the source.\n\n' + '=' * 52 + '\nSOURCE SERVER  /  Publish', text)
        self.assertIn('\n! Cutover leaves', text)
        self.assertIn('\n\n  In your administrator terminal', text)
        self.assertIn('\n\nsudo python3', text)
        start = text.index('sudo python3')
        block = text[start:text.index('\n\n  Wait for', start)]
        self.assertGreater(len(block.splitlines()), 3)
        single = migration_share.source_command(plan, 'publish')
        # A real shell must pass exactly the same arguments across pasted continuations.
        shell = 'sudo() { printf "%s\\0" "$@"; }\n' + block
        arguments = subprocess.check_output(['bash', '-c', shell]).decode().split('\0')[:-1]
        self.assertEqual(arguments, shlex.split(single)[1:])

    def test_narrow_terminal_preserves_defaults_and_color_is_optional(self):
        label = 'How many players can join this server?'
        with patch.object(sys.stdin, 'isatty', return_value=True), \
                patch.object(self.output, 'isatty', return_value=True), \
                patch.dict(os.environ, {'TERM': 'xterm', 'COLUMNS': '32'}, clear=True):
            colored = terminal_ui.question(label, 32)
            plain = re.sub(r'\x1b\[[0-9;]*m', '', colored)
            self.assertNotEqual(plain, colored)
            self.assertTrue(plain.strip().startswith('? '))
            self.assertIn('[32]', plain)
            self.assertLessEqual(max(map(len, plain.splitlines())), 32)
            for override in ({'NO_COLOR': '1'}, {'TERM': 'dumb'}):
                with patch.dict(os.environ, override):
                    self.assertEqual(terminal_ui.question(label, 32), plain)

    def test_important_sections_stand_out_with_or_without_color(self):
        with patch.object(self.output, 'isatty', return_value=True), \
                patch.dict(os.environ, {'COLUMNS': '36', 'TERM': 'xterm'}, clear=True):
            terminal_ui.heading('Revoke the migration reader key', context='IMPORTANT', important=True)
            colored = self.output.getvalue()
            self.assertIn('\x1b[1;33m', colored)
            plain = re.sub(r'\x1b\[[0-9;]*m', '', colored)
            self.assertEqual(plain.splitlines()[1], '=' * 36)
            self.assertLessEqual(max(map(len, plain.splitlines())), 36)
            with patch.dict(os.environ, {'NO_COLOR': '1'}):
                self.output.seek(0)
                self.output.truncate()
                terminal_ui.heading('Revoke the migration reader key', context='IMPORTANT', important=True)
                self.assertEqual(self.output.getvalue(), plain)

    def test_redirected_output_has_no_terminal_escapes_or_empty_default(self):
        with patch.dict(os.environ, {'TERM': 'xterm'}):
            terminal_ui.heading('main-eu', context='SERVER 1/2')
            terminal_ui.option('new', 'Start with an empty database.')
            terminal_ui.warning('Choose one of: new, migrate')
            terminal_ui.success('Installation verified')
            self.assertEqual(terminal_ui.question('Country (blank for unknown)'), 'Country (blank for unknown): ')
        text = self.output.getvalue()
        self.assertIn('SERVER 1/2', text)
        self.assertIn('! Choose one', text)
        self.assertIn('[ok]', text)
        self.assertNotIn('\x1b', text)

    def test_development_source_derives_dev_tools_on_source_machine(self):
        with patch('builtins.input', side_effect=['/opt/source/opencj-core/', 'development']) as answers:
            paths = configuration.collect_migration_paths()
        self.assertEqual(paths['source_root'], '/opt/source/opencj-core/')
        self.assertEqual(paths['source_instance'], '/opt/source/opencj-core/dev-tools')
        self.assertEqual(answers.call_count, 2)

    def test_installed_source_keeps_separate_instance_path(self):
        with patch('builtins.input', side_effect=['relative/path', '/opt/source/core', 'installed',
                                                 '/srv/source/main-eu']):
            paths = configuration.collect_migration_paths()
        self.assertEqual(paths, {'source_root': '/opt/source/core', 'source_instance': '/srv/source/main-eu'})

    def test_local_migration_keeps_cutover_and_fresh_game_choices(self):
        with patch('builtins.input', side_effect=['yes', '/opt/source/core', 'development',
                                                 'cutover', 'Alice, Bob', 'steamcmd']):
            migration = configuration.collect_import_source('migrate')
            configuration.collect_server_files({'name': 'test', 'port': 28960, 'migration': migration})
        self.assertEqual(migration, {'source_root': '/opt/source/core',
                                    'source_instance': '/opt/source/core/dev-tools', 'transport': 'local',
                                    'intent': 'cutover', 'allowed_player': 'Alice, Bob', 'game_source': 'steamcmd'})

    def test_csv_names_include_quoted_commas_and_blank_requires_empty_source(self):
        self.assertEqual(configuration.parse_player_allowlist(' Alice, Bob, Alice '), {'Alice', 'Bob'})
        self.assertEqual(configuration.parse_player_allowlist('"Alice, Jr", Bob'), {'Alice, Jr', 'Bob'})
        self.assertEqual(configuration.parse_player_allowlist('  '), set())
        for invalid in ('Alice,', ',Bob', 'Alice,,Bob', '"Alice', 'Alice\nBob', 'Alice\x00Bob', None):
            with self.subTest(invalid=invalid):
                with self.assertRaises(ValueError):
                    configuration.parse_player_allowlist(invalid)

    def test_invalid_csv_is_reprompted_without_losing_migration_answers(self):
        with patch('builtins.input', side_effect=['Alice,', 'Alice, Bob']):
            self.assertEqual(configuration.collect_migration_players(), 'Alice, Bob')

    def test_confirmed_ssh_key_is_saved_without_asking_for_known_hosts_path(self):
        private_key_path = self.root / 'migration-key'
        private_key_path.touch()
        confirmed = '[source.example]:2222 ' + HOST_KEY + '\n'
        with patch('builtins.input', side_effect=['source.example', '2222', 'operator', str(private_key_path)]), \
                patch.object(maintenance, 'scan_host_key', return_value=confirmed) as scan:
            ssh = configuration.collect_ssh()
        scan.assert_called_once_with('source.example', 2222)
        self.assertEqual(ssh['verified_host_keys'], confirmed)
        configuration.validate_ssh(ssh)
        target = self.root / 'migration-known_hosts'
        ssh_trust.prepare_host_keys(target, ssh)
        self.assertEqual(target.read_text(), confirmed)
        self.assertEqual(target.stat().st_mode & 0o777, 0o600)
        self.assertEqual(ssh['known_hosts'], str(target))
        # A retry must reuse the exact pin without replacing the inode or fetching a new key.
        inode = target.stat().st_ino
        ssh_trust.prepare_host_keys(target, ssh)
        self.assertEqual(target.stat().st_ino, inode)
        command = migration.ssh_arguments({'ssh': ssh})
        self.assertIn('StrictHostKeyChecking=yes', command)
        self.assertIn('GlobalKnownHostsFile=/dev/null', command)
        self.assertIn('UserKnownHostsFile=' + str(target), command)

    def test_confirmed_keyscan_with_banner_survives_a_saved_plan_retry(self):
        host = 'Source.Example'
        banner = '# source.example:1322 SSH-2.0-OpenSSH_10.0'
        scan = banner + '\n[source.example]:1322 ' + HOST_KEY
        with patch.object(maintenance, 'run', return_value=scan), patch('builtins.input', return_value='yes'):
            confirmed = maintenance.scan_host_key(host, 1322)
        self.assertIn('SHA256:', self.output.getvalue())
        key = self.root / 'client-key'
        key.touch()
        ssh = {'host': host, 'port': 1322, 'user': 'operator', 'key': str(key), 'verified_host_keys': confirmed}
        configuration.validate_ssh(ssh)
        pin = self.root / 'known_hosts'
        ssh_trust.prepare_host_keys(pin, ssh)
        self.assertEqual(pin.read_text(), scan + '\n')
        inode = pin.stat().st_ino
        ssh_trust.prepare_host_keys(pin, ssh)
        self.assertEqual(pin.stat().st_ino, inode)

    def test_banner_cannot_substitute_for_a_matching_key_or_fingerprint(self):
        banner = '# source.example:1322 SSH-2.0-OpenSSH_10.0\n'
        unexpected = 'elsewhere.example ' + HOST_KEY
        different_port = '[source.example]:22 ' + HOST_KEY
        correct = '[source.example]:1322 ' + HOST_KEY
        for keys in ('', unexpected, different_port, correct + '\n' + unexpected,
                     '[source.example]:1322 ssh-ed25519 YmFk'):
            with self.subTest(keys=keys), patch.object(maintenance, 'run', return_value=banner + keys), \
                    patch('builtins.input') as confirm:
                with self.assertRaises(ValueError):
                    maintenance.scan_host_key('source.example', 1322)
                confirm.assert_not_called()

    def test_unconfirmed_source_host_key_does_not_produce_ssh_settings(self):
        key = self.root / 'key'
        key.touch()
        with patch('builtins.input', side_effect=['source.example', '22', 'operator', str(key)]), \
                patch.object(maintenance, 'scan_host_key', side_effect=ValueError('not confirmed')):
            with self.assertRaisesRegex(ValueError, 'not confirmed'):
                configuration.collect_ssh()
        self.assertEqual(list(self.root.iterdir()), [key])

    def test_host_key_refuses_changed_host_port_encoding_and_existing_file(self):
        confirmed = 'source.example ' + HOST_KEY + '\n'
        ssh = {'host': 'source.example', 'port': 22, 'verified_host_keys': confirmed}
        for modified in ({'host': 'other.example'}, {'port': 2222}, {'verified_host_keys': ''},
                         {'verified_host_keys': 'source.example ssh-ed25519 invalid!\n'}):
            with self.subTest(modified=modified):
                candidate = {**ssh, **modified}
                with self.assertRaises(ValueError):
                    ssh_trust.validate_host_keys(candidate['host'], candidate['port'], candidate['verified_host_keys'])
        target = self.root / 'known_hosts'
        target.write_text('previous confirmed host key\n')
        with self.assertRaisesRegex(ValueError, 'differs'):
            ssh_trust.prepare_host_keys(target, ssh)
        self.assertEqual(target.read_text(), 'previous confirmed host key\n')
        linked = self.root / 'linked_hosts'
        linked.symlink_to(target)
        with self.assertRaisesRegex(ValueError, 'link'):
            ssh_trust.prepare_host_keys(linked, ssh)

    def test_existing_saved_plan_with_known_hosts_path_still_works(self):
        key = self.root / 'key'
        known_hosts = self.root / 'known_hosts'
        key.touch()
        known_hosts.write_text('source.example ' + HOST_KEY + '\n')
        ssh = {'host': 'source.example', 'port': 22, 'user': 'operator',
               'key': str(key), 'known_hosts': str(known_hosts)}
        configuration.validate_ssh(ssh)
        unused = self.root / 'unused'
        ssh_trust.prepare_host_keys(unused, ssh)
        self.assertFalse(unused.exists())
        self.assertEqual(ssh['known_hosts'], str(known_hosts))


    def test_only_available_server_is_selected_without_a_question(self):
        with patch('builtins.input') as answer:
            self.assertEqual(configuration.ask('Source server', choices=['main-eu']), 'main-eu')
        answer.assert_not_called()

    def test_duplicate_names_and_reserved_game_ports_reprompt(self):
        with patch('builtins.input', side_effect=['main-eu,main-eu', 'main-eu,acceptance']):
            names = configuration.ask('Servers', parse=host_plan.parse_instance_names)
        self.assertEqual(names, ['main-eu', 'acceptance'])
        with patch('builtins.input', side_effect=['80', '8081', '28961']):
            port = configuration.ask_game_port('Game port', 28960, reserved_ports={8081})
        self.assertEqual(port, 28961)

    def test_bad_secret_reprompts_without_echoing_it(self):
        with patch.object(configuration.getpass, 'getpass', side_effect=['bad secret', 'fixture-token']):
            token = configuration.ask_secret('Token', parse=configuration.validate_discord_token)
        self.assertEqual(token, 'fixture-token')
        self.assertNotIn('bad secret', self.output.getvalue())
        self.assertNotIn('fixture-token', self.output.getvalue())

    def test_fresh_first_server_does_not_offer_copy_or_need_bind_or_download_answers(self):
        prompts = []
        def answer(label):
            prompts.append(label)
            if label.startswith('Database or migration'):
                self.assertNotIn('copy', label)
                self.assertNotIn('share', label)
                return 'new'
            if label.startswith('Configure the Discord bridge for main-eu'):
                return 'no'
            if label.startswith('Mod assets:'):
                return str(self.root)
            return ''
        with patch('builtins.input', side_effect=answer), \
                patch.object(maintenance, 'collect_database_maintenance', return_value={}), \
                patch.object(configuration, 'choose_port', side_effect=lambda port, **kwargs: port), \
                patch.object(host_plan, 'choose_port', side_effect=lambda port, **kwargs: port):
            settings = host_plan.collect_instance(0, 'main-eu', [], set())
        self.assertEqual(settings['bind_ip'], '0.0.0.0')
        self.assertEqual(settings['slots'], 32)
        self.assertFalse(settings['public'])
        self.assertEqual(settings['game_assets'], 'steamcmd')
        self.assertEqual(settings['downloads'], {'mode': 'managed', 'port': 8081})
        self.assertEqual(settings['database']['mode'], 'new')
        self.assertFalse(any('bind' in text.lower() or 'known_hosts' in text for text in prompts))
        self.assertEqual(sum('Database or migration' in text for text in prompts), 1)

    def test_multi_server_plan_assigns_distinct_http_ports_before_installing(self):
        settings = [{'name': 'main-eu', 'port': 28960, 'database': {'mode': 'new'}},
                    {'name': 'acceptance', 'port': 28961, 'copy_from': 'main-eu'},
                    {'name': 'map-test', 'port': 8081, 'database': {'mode': 'new'}}]
        plan = {'instances': settings}
        host_plan.validate_plan(plan)
        ports = [port for item in settings for port in configuration.configured_ports(item)]
        self.assertEqual(len(ports), len(set(ports)))
        settings[1]['downloads']['port'] = settings[0]['downloads']['port']
        with self.assertRaisesRegex(ValueError, 'distinct'):
            host_plan.validate_plan(plan)


    def test_three_server_migration_wizard_with_optional_website(self):
        key = self.root / 'migration-key'
        key.touch()
        prompts = []
        answers = {
            'OpenCJ checkout directory on the SOURCE': '/opt/source/opencj-core',
            'How was the SOURCE': 'development',
            'Migration intent': 'cutover',
            'SOURCE SSH hostname': 'source.example',
            'Use a dedicated read-only export key': 'no',
            'Administrator SSH username': 'operator',
            'Path to SSH private-key file': str(key),
            'Base CoD4 files: copy': 'steamcmd',
            'Configure the Discord bridge for main-eu': 'no',
            'Also copy backups': 'no',
            'Run the OpenCJ website on this machine': 'yes',
        }
        def answer(label):
            prompts.append(label)
            for prefix, value in answers.items():
                if label.startswith(prefix):
                    return value
            return ''
        def host_settings(plan):
            plan.update(security_updates={'enabled': False}, firewall={'enabled': False},
                        alerts={'discord_webhook': ''})
        with patch('builtins.input', side_effect=answer), \
                patch.object(host_plan, 'collect_host_settings', side_effect=host_settings), \
                patch.object(maintenance, 'scan_host_key', return_value='source.example ' + HOST_KEY + '\n'):
            plan = host_plan.collect_plan()
        host_plan.validate_plan(plan)
        main, acceptance, map_test = plan['instances']
        for context in ('SERVER 1/3  /  main-eu', 'SERVER 2/3  /  acceptance', 'SERVER 3/3  /  map-test'):
            self.assert_server_sections(context)
        self.assertIn('HOST  /  Website', self.output.getvalue())
        self.assertEqual(main['migration']['game_source'], 'steamcmd')
        self.assertEqual(main['migration']['source_instance'], '/opt/source/opencj-core/dev-tools')
        self.assertEqual(acceptance['copy_from'], main['name'])
        self.assertFalse(acceptance['public'])
        self.assertEqual(map_test['database']['mode'], 'new')
        self.assertEqual(map_test['assets_from'], main['name'])
        self.assertTrue(main['backups']['enabled'])
        self.assertFalse(acceptance['backups']['enabled'])
        self.assertIn('website', main)
        self.assertTrue(all(item['downloads']['mode'] == 'managed' for item in plan['instances']))
        obsolete = ('Local game bind', 'Local website port', 'Map downloads for', 'Use sudo',
                    'Verified SSH known_hosts', 'Import this server')
        self.assertFalse(any(label.startswith(obsolete) for label in prompts))
        self.assertFalse(any('Allow public access to acceptance' in label for label in prompts))


    def test_single_instance_restore_groups_discord_prompts_before_host_website(self):
        (self.root / 'manifest.json').touch()
        answers = {
            'Installation:': 'restore',
            'Migration bundle directory': str(self.root),
            'Configure the Discord bridge for test': 'yes',
            'Discord server (guild) ID': '123456789012345',
            'Discord channel ID for server chat': '234567890123456',
        }

        def answer(label):
            print(label)
            return next((value for prefix, value in answers.items() if label.startswith(prefix)), '')

        with patch('builtins.input', side_effect=answer), \
                patch.object(configuration.getpass, 'getpass', return_value='fixture-token'):
            settings = configuration.collect_configuration(self.root / 'test')
        self.assert_server_sections('SERVER  /  test')
        output = self.output.getvalue()
        discord = output[output.index('Section 5/6'):output.index('Section 6/6')]
        for prompt in ('Configure the Discord bridge for test', 'Discord server (guild) ID', 'Discord channel ID for moderation'):
            self.assertIn(prompt, discord)
        self.assertIn('Run the OpenCJ website?', output[output.index('HOST  /  Website'):])
        self.assertEqual(settings['migration'], {'transport': 'bundle', 'bundle': str(self.root)})
        self.assertTrue(settings['discord']['enabled'])

    def test_add_server_explains_shared_maintenance_in_last_section(self):
        plan = {'instances': [{'name': 'main-eu', 'port': 28960, 'database': {'mode': 'new'},
                               'downloads': {'mode': 'managed', 'port': 8081}}],
                'security_updates': {'enabled': False}, 'firewall': {'enabled': False},
                'alerts': {'discord_webhook': ''}}

        def answer(label):
            if label.startswith('Name of the new server'):
                return 'second'
            if label.startswith('Database or migration'):
                return 'share'
            return ''

        with patch('builtins.input', side_effect=answer):
            host_plan.add_server(self.root, plan, self.root / 'plan.json')
        self.assert_server_sections('SERVER  /  second')
        maintenance_section = self.output.getvalue().split('Section 6/6', 1)[1].split('PLAN  /  ', 1)[0]
        self.assertIn('run on the database-owning installation', maintenance_section)
        self.assertEqual(plan['instances'][1]['share_with'], 'main-eu')


    def source_access_settings(self, **changes):
        migration_settings = {'transport': 'ssh', 'source_root': '/opt/source',
                              'source_instance': '/srv/source/main', 'source_bundle': '/opt/source/export',
                              'ssh': {'host': 'source.example', 'port': 22, 'user': 'operator',
                                      'key': '/tmp/fixture-key', 'known_hosts': '/tmp/fixture-hosts'}}
        migration_settings.update(changes)
        return {'migration': migration_settings}

    def test_source_privileges_prefer_sudo_then_direct_and_save_one_choice(self):
        for responses, expected_sudo in (([0], True), ([1, 0], False)):
            with self.subTest(responses=responses):
                settings = self.source_access_settings()
                results = [SimpleNamespace(returncode=code) for code in responses]
                with patch.object(source_access.subprocess, 'run', side_effect=results) as run:
                    source_access.detect_source_privileges(self.root, settings)
                self.assertEqual(settings['migration']['sudo'], expected_sudo)
                self.assertEqual(run.call_count, len(responses))
                first_remote_command = run.call_args_list[0].args[0][-1]
                self.assertTrue(first_remote_command.startswith('sudo -n python3 '))
                if not expected_sudo:
                    self.assertTrue(run.call_args_list[1].args[0][-1].startswith('python3 '))
                with patch.object(source_access.subprocess, 'run') as repeat:
                    source_access.detect_source_privileges(self.root, settings)
                repeat.assert_not_called()

    def test_source_access_failure_and_ssh_failure_do_not_select_a_privilege_mode(self):
        for responses in ([1, 1], [255]):
            with self.subTest(responses=responses):
                settings = self.source_access_settings()
                results = [SimpleNamespace(returncode=code) for code in responses]
                with patch.object(source_access.subprocess, 'run', side_effect=results) as run:
                    with self.assertRaises(RuntimeError):
                        source_access.detect_source_privileges(self.root, settings)
                self.assertNotIn('sudo', settings['migration'])
                self.assertEqual(run.call_count, len(responses))

    def test_root_source_is_checked_directly_and_explicit_old_choices_are_preserved(self):
        settings = self.source_access_settings()
        settings['migration']['ssh']['user'] = 'root'
        with patch.object(source_access.subprocess, 'run', return_value=SimpleNamespace(returncode=0)) as run:
            source_access.detect_source_privileges(self.root, settings)
        self.assertFalse(settings['migration']['sudo'])
        self.assertTrue(run.call_args.args[0][-1].startswith('python3 '))
        for use_sudo in (True, False):
            with patch.object(source_access.subprocess, 'run') as run:
                source_access.detect_source_privileges(self.root, self.source_access_settings(sudo=use_sudo))
            run.assert_not_called()


if __name__ == '__main__':
    unittest.main()
