"""Offline wizard choices, CSV player guards and confirmed SSH trust persistence."""

from contextlib import redirect_stdout
import io
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'dev-tools/setup'))
import configuration
import host_plan
import maintenance
import migration
import ssh_trust
import source_access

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
            settings = host_plan.collect_migration()
        self.assertEqual(settings, {'source_root': '/opt/source/core',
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

    def test_unconfirmed_source_host_key_does_not_produce_ssh_settings(self):
        with patch('builtins.input', side_effect=['source.example', '22', 'operator', '/tmp/fixture-key']), \
                patch.object(maintenance, 'scan_host_key', side_effect=ValueError('not confirmed')):
            with self.assertRaisesRegex(ValueError, 'not confirmed'):
                configuration.collect_ssh()
        self.assertEqual(list(self.root.iterdir()), [])

    def test_host_key_refuses_changed_host_port_encoding_and_existing_file(self):
        confirmed = 'source.example ' + HOST_KEY + '\n'
        ssh = {'host': 'source.example', 'port': 22, 'verified_host_keys': confirmed}
        for modified in ({'host': 'other.example'}, {'port': 2222}, {'verified_host_keys': ''},
                         {'verified_host_keys': 'source.example ssh-ed25519 invalid!\n'}):
            with self.subTest(modified=modified):
                with self.assertRaises(ValueError):
                    ssh_trust.validate_host_keys({**ssh, **modified})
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
