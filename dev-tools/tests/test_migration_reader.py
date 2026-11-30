"""Dedicated migration readers, cutover receipts and SSH agent ownership."""
from contextlib import nullcontext
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'dev-tools/setup'))
import migration
import offsite
import source
import migration_identity as identity
import migration_share as share
from operations import save_json


class MigrationReaderTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.settings = {'project': 'opencj-main-1234abcd', 'state': 'configured',
                         'migration': {'transport': 'ssh', 'intent': 'cutover', 'manifest_sha256': 'expected',
                                       'ssh': {'user': 'legacy', 'key': '/unused', 'known_hosts': '/pinned'}}}

    def test_existing_failed_access_check_switches_to_reader_and_preserves_host_pin(self):
        key = self.root / 'migration-reader-key'
        key.touch()
        key.with_suffix('.pub').touch()
        with patch.object(sys.stdin, 'isatty', return_value=True), \
                patch.object(identity, 'ask_yes_no', return_value=True), \
                patch.object(identity, 'use_key', return_value=nullcontext()) as unlock:
            with identity.for_installation(self.root, self.settings):
                pass
        unlock.assert_called_once_with(str(key), require_passphrase=True)
        saved = json.loads((self.root / 'installation.json').read_text())
        self.assertEqual(saved['migration']['ssh'], {'user': 'ocjm-1234abcd', 'key': str(key),
                         'known_hosts': '/pinned', 'read_only_export': True})
        self.assertNotIn('sudo', saved['migration'])

    def test_borrowed_agent_preserves_preloaded_key_and_removes_only_new_identity(self):
        key = str(self.root / 'key')
        encrypted = subprocess.CompletedProcess([], 1)
        fingerprint = subprocess.CompletedProcess([], 0, stdout='256 SHA256:fixture test (ED25519)')
        for keys, newly_added in (({'SHA256:fixture'}, False), ({'SHA256:other'}, True)):
            with self.subTest(keys=keys), patch.object(identity, 'loaded_fingerprints', return_value=keys), \
                    patch.object(sys.stdin, 'isatty', return_value=True), \
                    patch.object(identity, 'unlock_key') as unlock, \
                    patch.object(subprocess, 'run', side_effect=[encrypted, fingerprint, encrypted]) as run:
                with self.assertRaisesRegex(ValueError, 'interrupted'), identity.use_key(key):
                    raise ValueError('interrupted')
                self.assertEqual(unlock.called, newly_added)
                if newly_added:
                    self.assertEqual(run.call_args.args[0], ['ssh-add', '-d', key])
                else:
                    self.assertEqual(run.call_count, 2)

    def test_snapshot_shares_only_publication_inventory_and_is_repeatable(self):
        bundle = self.root / 'private'
        target = self.root / 'download'
        names = ['database.sql', 'runtime/checkpoint', 'game/usermaps/map/a.ff',
                 'source-config/auth.cfg', 'journal.json']
        for name in names:
            path = bundle / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'fixture')
        save_json(bundle / 'manifest.json', {'files': dict.fromkeys(names, {})})
        with patch.object(os, 'chown'):
            for _ in range(2):
                share.publish_files(bundle, target, os.getgid(), Path('/game'), 'cutover')
        files = json.loads((target / 'manifest.json').read_text())['files']
        self.assertEqual(set(files), set(names[:3]))
        self.assertFalse((target / 'journal.json').exists())
        self.assertFalse((target / 'source-config').exists())
        self.assertTrue((target / 'database.sql').samefile(bundle / 'database.sql'))

    def test_acceptance_must_match_and_survives_retry(self):
        self.settings['migration']['ssh']['read_only_export'] = True
        with patch.object(migration, 'read_source_receipt',
                          side_effect=[{'manifest_sha256': 'other'}, {'manifest_sha256': 'expected'}]) as fetch:
            with self.assertRaisesRegex(RuntimeError, 'does not match'):
                migration.source_control(self.root, self.settings, 'check-fenced')
            self.assertNotIn('source_accepted', self.settings['migration'])
            migration.source_control(self.root, self.settings, 'check-fenced')
            migration.source_control(self.root, self.settings, 'accept-cutover')
        self.assertEqual(fetch.call_count, 2)
        self.assertTrue(json.loads((self.root / 'installation.json').read_text())['migration']['source_accepted'])

    def test_offline_game_uses_configured_map_and_records_previous_database_state(self):
        selected = {'directory': str(self.root), 'server': 'game', 'db': 'db'}
        game = {'State': {'Status': 'exited'}, 'Config': {'Env': ['START_MAP=mp_example']}}
        journal = {'source': selected}
        for state in ('running', 'exited'):
            with patch.object(source, 'inspect_container', side_effect=[game, {'State': {'Status': state}}]):
                source.record_offline_source(self.root, journal)
            saved = json.loads((self.root / 'journal.json').read_text())
            self.assertEqual(saved['offline_source'], {'map': 'mp_example', 'database_was_stopped': state == 'exited'})

    def test_offline_retry_does_not_take_over_separately_started_database(self):
        journal = {'source': {'db': 'fixture'}}
        with patch.object(source, 'inspect_container', return_value={'State': {'Status': 'running'}}), \
                patch.object(source, 'run') as docker:
            with self.assertRaisesRegex(RuntimeError, 'started separately'):
                source.start_export_database(self.root, journal)
            docker.assert_not_called()
        self.assertNotIn('temporary_database', journal)

    def test_resume_releases_only_the_database_started_for_the_snapshot(self):
        journal = {'source': {'db': 'fixture'}, 'database_frozen': True, 'temporary_database': True}
        with patch.object(source, 'inspect_container', return_value={'State': {'Running': True}}), \
                patch.object(source, 'run') as docker:
            source.resume_source(self.root, journal)
            source.resume_source(self.root, journal)
        docker.assert_called_once_with(['docker', 'stop', '--time', '60', 'fixture'], timeout=90)
        self.assertFalse(journal['temporary_database'])
        self.assertFalse(journal['database_frozen'])

    def test_custom_ssh_config_scopes_include_to_one_reader(self):
        main = self.root / 'sshd_config'
        existing = b'Match Group operators\n    PasswordAuthentication yes\n'
        main.write_bytes(existing)
        main.chmod(0o640)
        directory = self.root / 'sshd_config.d'
        directory.mkdir()
        reader = 'ocjm-1234abcd'
        drop_in = directory / ('opencj-' + reader + '.conf')
        required = {'permittty no'}
        with patch.object(offsite.sshd, 'sshd', return_value='permittty no'), \
                patch.object(offsite.sshd, 'reload') as reload:
            offsite.include_transfer_policy(reader, drop_in, required)
        self.assertTrue(main.read_bytes().startswith(existing))
        self.assertIn(f'Match User {reader}\n    Include {drop_in}\n', main.read_text())
        self.assertEqual(main.stat().st_mode & 0o777, 0o640)
        reload.assert_called_once_with()

    def test_conflicting_or_unloadable_reader_settings_preserve_original(self):
        main = self.root / 'sshd_config'
        original = b'PasswordAuthentication no\n'
        main.write_bytes(original)
        directory = self.root / 'sshd_config.d'
        directory.mkdir()
        drop_in = directory / 'opencj-reader.conf'
        with patch.object(offsite.sshd, 'sshd', return_value='permittty yes'), \
                patch.object(offsite.sshd, 'reload') as reload:
            with self.assertRaisesRegex(RuntimeError, 'permittty no'):
                offsite.include_transfer_policy('reader', drop_in, {'permittty no'})
            reload.assert_not_called()
        self.assertEqual(main.read_bytes(), original)
        with patch.object(offsite.sshd, 'sshd', return_value='permittty no'), \
                patch.object(offsite.sshd, 'reload', side_effect=[RuntimeError('reload failed'), None]):
            with self.assertRaisesRegex(RuntimeError, 'reload failed'):
                offsite.include_transfer_policy('reader', drop_in, {'permittty no'})
        self.assertEqual(main.read_bytes(), original)

    def test_early_accept_confirmation_can_retry_or_pause_without_accepting(self):
        plan = self.settings['migration']
        manifest = self.root / 'manifest.json'
        save_json(manifest, {'snapshot': 'fixture'})
        plan['manifest_sha256'] = migration.sha256_file(manifest)

        def transfer(command, **options):
            remote_name = command[-2]
            if remote_name == 'manifest.json':
                Path(command[-1]).write_bytes(manifest.read_bytes())

        with patch.object(migration, 'reader_transfer', side_effect=lambda cfg, name, dest: ['rsync', name, dest]), \
                patch.object(migration, 'run', side_effect=transfer), \
                patch.object(share, 'source_command', return_value='source-helper accept'), \
                patch.object(sys.stdin, 'isatty', return_value=True), \
                patch('builtins.input', side_effect=['', 'later']) as confirmations:
            with self.assertRaisesRegex(RuntimeError, 'paused waiting for cutover-accepted.json'):
                migration.read_source_receipt(self.root, plan, 'cutover-accepted.json', 'accept')
        self.assertEqual(confirmations.call_count, 2)
        self.assertNotIn('source_accepted', plan)

    def test_unreachable_source_does_not_prompt_for_cutover(self):
        with patch.object(migration, 'reader_transfer'), patch.object(migration, 'run', side_effect=RuntimeError('offline')), \
                patch.object(share, 'source_command') as instruction:
            with self.assertRaisesRegex(RuntimeError, 'offline'):
                migration.read_source_receipt(self.root, self.settings['migration'], 'cutover-accepted.json', 'accept')
            instruction.assert_not_called()


if __name__ == '__main__':
    unittest.main()
