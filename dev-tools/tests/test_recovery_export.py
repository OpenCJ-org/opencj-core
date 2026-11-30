"""Offline recovery selection, publication, handoff and bounded-pipeline checks."""
from contextlib import nullcontext
import io
import json
import os
import pty
import select
import signal
import time
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'setup'))
import recovery
import recovery_crypto
from operations import save_json


class RecoveryExportTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.instance = self.root / 'main-fixture'
        self.instance.mkdir()
        self.settings = {'name': self.instance.name, 'release': 'beta-0.1.0',
                         'database': {'mode': 'existing', 'name': 'fixture_cod4'}}
        for name in recovery.REQUIRED_FILES:
            (self.instance / name).write_text('synthetic private configuration')
        (self.instance / 'secrets').mkdir()
        (self.instance / 'secrets/runtime-password').write_text('synthetic game credential')
        draft = self.instance / 'runtime/mods/opencj/checkpoints/drafts/1_mp_fixture_easy.a'
        draft.parent.mkdir(parents=True)
        draft.write_bytes(b'synthetic checkpoint snapshot')
        self.password = 'synthetic-recovery-password-only'
        self.output = self.root / 'export'

    def test_archive_preserves_drafts_and_secrets_without_following_managed_assets(self):
        scripts = self.instance / 'runtime/mods/opencj/opencj'
        scripts.symlink_to(self.root, target_is_directory=True)
        (self.instance / 'runtime/console.log').write_text('private log omitted')
        files = recovery.collect_files(self.instance)
        self.assertNotIn('runtime/console.log', files)
        output = io.BytesIO()
        recovery.pack_files(self.instance, files, output)
        with tarfile.open(fileobj=io.BytesIO(output.getvalue()), mode='r:gz') as archive:
            self.assertEqual(set(archive.getnames()), set(files))
            for member in archive.getmembers():
                self.assertTrue(member.isfile())
                self.assertEqual(member.mode, 0o600)
                self.assertEqual(archive.extractfile(member).read(), (self.instance / member.name).read_bytes())

    def test_container_only_runtime_links_are_recreated_not_archived(self):
        mod = self.instance / 'runtime/mods/opencj'
        (mod / 'server.cfg').symlink_to('/run/opencj/server.cfg')
        for name in ('maps', 'opencj'):
            (mod / name).symlink_to(self.root / 'missing-container-scripts' / name,
                                   target_is_directory=True)
        (self.instance / 'runtime/usermaps').symlink_to(self.root / 'missing-container-maps',
                                                       target_is_directory=True)
        files = recovery.collect_files(self.instance)
        self.assertIn('server.cfg', files)
        self.assertNotIn('runtime/mods/opencj/server.cfg', files)
        self.assertNotIn('runtime/mods/opencj/maps', files)
        self.assertNotIn('runtime/mods/opencj/opencj', files)
        self.assertNotIn('runtime/usermaps', files)
        output = io.BytesIO()
        recovery.pack_files(self.instance, files, output)
        with tarfile.open(fileobj=io.BytesIO(output.getvalue()), mode='r:gz') as archive:
            self.assertEqual(archive.extractfile('server.cfg').read(),
                             (self.instance / 'server.cfg').read_bytes())
            self.assertIn('runtime/mods/opencj/checkpoints/drafts/1_mp_fixture_easy.a', archive.getnames())

    def test_runtime_configuration_link_to_another_secret_is_rejected(self):
        link = self.instance / 'runtime/mods/opencj/server.cfg'
        link.symlink_to(self.instance / 'secrets/runtime-password')
        with self.assertRaisesRegex(ValueError, 'Unexpected runtime configuration link'):
            recovery.collect_files(self.instance)

    def test_operator_runtime_configuration_file_is_preserved(self):
        relative = 'runtime/mods/opencj/server.cfg'
        (self.instance / relative).write_text('operator runtime configuration')
        self.assertIn(relative, recovery.collect_files(self.instance))

    def test_secret_symlinks_and_fifo_are_rejected_without_reading_them(self):
        candidate = self.instance / 'secrets/unexpected'
        candidate.symlink_to(self.instance / 'server.cfg')
        with self.assertRaises(OSError):
            recovery.collect_files(self.instance)
        candidate.unlink()
        os.mkfifo(candidate)
        with self.assertRaisesRegex(ValueError, 'regular file'):
            recovery.collect_files(self.instance)

    def test_parent_link_replacement_cannot_escape_the_instance(self):
        outside = self.root / 'outside'
        outside.mkdir()
        (outside / 'private').write_text('outside secret')
        (self.instance / 'link').symlink_to(outside, target_is_directory=True)
        with self.assertRaises(OSError):
            with recovery.open_regular(self.instance, 'link/private'):
                self.fail('Followed an external directory link')
        with self.assertRaises(ValueError):
            with recovery.open_regular(self.instance, '../outside/private'):
                self.fail('Accepted path traversal')

    def test_existing_export_is_never_replaced(self):
        self.output.mkdir()
        sentinel = self.output / 'COMPLETE.json'
        sentinel.write_text('prior verified recovery')
        with patch.object(recovery, 'encrypt_stream') as encrypt:
            with self.assertRaisesRegex(ValueError, 'exists'):
                recovery.export_recovery(self.instance, self.settings, self.output, self.password)
        encrypt.assert_not_called()
        self.assertEqual(sentinel.read_text(), 'prior verified recovery')

    def test_failed_encryption_removes_only_new_export_and_can_retry(self):
        before = (self.instance / 'server.cfg').read_bytes()
        with patch.object(recovery, 'encryption_session', return_value=nullcontext([])), \
                patch.object(recovery, 'encrypt_stream', side_effect=RuntimeError('interrupted')):
            with self.assertRaisesRegex(RuntimeError, 'interrupted'):
                recovery.export_recovery(self.instance, self.settings, self.output, self.password)
        self.assertFalse(self.output.exists())
        self.assertEqual((self.instance / 'server.cfg').read_bytes(), before)
        self.assertFalse((self.instance / 'recovery-handoff.json').exists())
        def fake_encryption(commands, target, password, gpg):
            target.write_bytes(b'synthetic encrypted output')
        with patch.object(recovery, 'encryption_session', return_value=nullcontext([])), \
                patch.object(recovery, 'encrypt_stream', side_effect=fake_encryption):
            recovery.export_recovery(self.instance, self.settings, self.output, self.password)
        self.assertTrue((self.output / 'COMPLETE.json').is_file())

    def test_shared_database_export_records_that_owner_backup_is_required(self):
        def fake_encryption(commands, target, password, gpg):
            target.write_bytes(b'synthetic encrypted output; not a cryptographic test')
        with patch.object(recovery, 'encryption_session', return_value=nullcontext([])), \
                patch.object(recovery, 'encrypt_stream', side_effect=fake_encryption):
            recovery.export_recovery(self.instance, self.settings, self.output, self.password)
        record = json.loads((self.output / 'COMPLETE.json').read_text())
        self.assertFalse(record['includes_database'])
        self.assertFalse((self.output / 'database.sql.gz.gpg').exists())
        self.assertIn('Export the owning instance too', (self.output / 'README.txt').read_text())
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o700)
        for path in self.output.glob('*.txt'):
            self.assertNotIn(self.password, path.read_text())
            self.assertNotIn('synthetic game credential', path.read_text())

    def test_noninteractive_setup_leaves_clear_pending_step_without_prompting(self):
        with patch.object(recovery.sys.stdin, 'isatty', return_value=False), \
                patch.object(recovery, 'read_recovery_password') as password, \
                patch('sys.stdout', new_callable=io.StringIO) as output:
            recovery.offer_recovery(self.instance, self.settings)
        password.assert_not_called()
        self.assertIn('Recovery export pending', output.getvalue())
        self.assertIn('sudo opencj recovery main-fixture', output.getvalue())

    def test_vault_instructions_print_commands_only_for_available_items(self):
        (self.instance / 'rcon-password').write_text(self.password)
        guide = recovery.password_manager_guide(self.instance, self.settings)
        self.assertIn('sudo cat ' + str(self.instance / 'rcon-password'), guide)
        self.assertNotIn('sudo cat ' + str(self.instance / 'join-password'), guide)
        self.assertNotIn('nightly backup key', guide)
        backup = self.instance / 'backup-encryption'
        backup.mkdir()
        (backup / 'private-key.asc').write_text(self.password)
        self.settings['join_password'] = self.password
        guide = recovery.password_manager_guide(self.instance, self.settings)
        self.assertIn('sudo cat ' + str(backup / 'private-key.asc'), guide)
        self.assertIn('sudo cat ' + str(self.instance / 'join-password'), guide)
        self.assertNotIn(self.password, guide)

    def test_saved_export_guide_works_without_service_access_or_another_password(self):
        self.output.mkdir()
        (self.output / 'COMPLETE.json').write_text('{}')
        save_json(self.instance / 'recovery-handoff.json', {'export': str(self.output), 'state': 'exported'})
        self.settings['state'] = 'ready'
        with patch.object(sys, 'argv', ['recovery', self.instance.name, '--instance-dir', str(self.instance), '--guide']), \
                patch('os.geteuid', return_value=0), patch('install.load_installation', return_value=self.settings), \
                patch('service_control.require_available', side_effect=AssertionError), \
                patch.object(recovery, 'read_recovery_password', side_effect=AssertionError), \
                patch('sys.stdout', new_callable=io.StringIO) as output:
            recovery.main()
        self.assertIn('Download your encrypted recovery export', output.getvalue())
        self.assertIn(str(self.output), output.getvalue())

    def test_printed_download_recipe_creates_owner_only_archive_as_ssh_user(self):
        destination = self.root / "export folder's name"
        destination.mkdir()
        (destination / 'configuration.tar.gz.gpg').write_bytes(b'fixture encrypted payload')
        with patch.object(recovery.ui, 'command') as printed, patch('sys.stdout', new_callable=io.StringIO):
            recovery.show_export_download(destination, self.instance.name)
        recipe = printed.call_args.args[0]
        # Stand in for sudo on this user-owned fixture. Run the printed pipeline and system tar.
        shell = 'sudo() { "$@"; }\n' + recipe
        finished = subprocess.run(['bash', '-c', shell], env={**os.environ, 'HOME': str(self.root)},
                                  capture_output=True, text=True, check=True)
        downloaded = Path(finished.stdout.strip().removeprefix('Download this file: '))
        self.assertEqual(downloaded.stat().st_mode & 0o777, 0o600)
        with tarfile.open(downloaded) as archive:
            self.assertEqual(archive.extractfile('./configuration.tar.gz.gpg').read(), b'fixture encrypted payload')

    def test_migration_revoke_callout_precedes_export_prompt(self):
        self.settings['migration'] = {'source_root': '/source checkout', 'ssh': {
            'host': 'source.example', 'user': 'ocjm-12345678', 'read_only_export': True}}
        def decline(label, default):
            print(label)
            return False
        with patch.object(recovery.sys.stdin, 'isatty', return_value=True), \
                patch.object(recovery, 'ask_yes_no', side_effect=decline), \
                patch('sys.stdout', new_callable=io.StringIO) as output:
            recovery.offer_recovery(self.instance, self.settings)
        text = output.getvalue()
        notice = 'IMPORTANT  /  Revoke the migration reader key'
        self.assertRegex(text, r'\n={16,}\n' + notice)
        self.assertLess(text.index('What to save in your password manager'), text.index(notice))
        self.assertLess(text.index(notice), text.index('SOURCE SERVER (source.example)'))
        self.assertLess(text.index('revoke'), text.index('--reader ocjm-12345678'))
        self.assertLess(text.index('Read access revoked'), text.index('Create an encrypted recovery export'))

    def test_unchanged_handoff_does_not_prompt_again_but_changed_credentials_do(self):
        fingerprint = recovery.configuration_fingerprint(self.instance, recovery.collect_files(self.instance))
        save_json(self.instance / 'recovery-handoff.json', {'configuration_fingerprint': fingerprint})
        with patch.object(recovery.sys.stdin, 'isatty', return_value=True), \
                patch.object(recovery, 'ask_yes_no', return_value=True) as ask, \
                patch.object(recovery, 'run_export') as export, patch('sys.stdout', new_callable=io.StringIO):
            recovery.offer_recovery(self.instance, self.settings)
            ask.assert_not_called()
            (self.instance / 'secrets/runtime-password').write_text('changed synthetic credential')
            recovery.offer_recovery(self.instance, self.settings)
        ask.assert_called_once()
        export.assert_called_once()

    def test_database_started_for_export_is_stopped_even_after_failure(self):
        import install
        with patch.object(install, 'compose', return_value='owned-container'), \
                patch.object(install, 'wait_for_database'), \
                patch.object(recovery, 'inspect_container', return_value={'State': {'Running': False}}), \
                patch.object(recovery, 'run') as run:
            with self.assertRaisesRegex(RuntimeError, 'fixture failure'):
                with recovery.database_for_export(self.instance, self.settings):
                    self.assertTrue((self.instance / 'recovery-database.json').exists())
                    raise RuntimeError('fixture failure')
        self.assertEqual(run.call_args_list[0].args[0], ['docker', 'start', 'owned-container'])
        self.assertEqual(run.call_args_list[-1].args[0], ['docker', 'stop', '--time', '30', 'owned-container'])
        self.assertFalse((self.instance / 'recovery-database.json').exists())

    def test_hidden_password_prompt_refuses_weak_and_mismatched_values(self):
        with patch.object(recovery.sys.stdin, 'isatty', return_value=True), \
                patch.object(recovery.getpass, 'getpass', side_effect=['too short']), \
                patch('sys.stdout', new_callable=io.StringIO):
            with self.assertRaises(ValueError):
                recovery.read_recovery_password(self.instance.name, 'Recovery export', 'Fixture export.')
        with patch.object(recovery.sys.stdin, 'isatty', return_value=True), \
                patch.object(recovery.getpass, 'getpass', side_effect=[self.password, self.password + 'x']), \
                patch('sys.stdout', new_callable=io.StringIO):
            with self.assertRaisesRegex(ValueError, 'match'):
                recovery.read_recovery_password(self.instance.name, 'Recovery export', 'Fixture export.')

    def test_configure_password_changes_use_a_hidden_prompt(self):
        import manage
        with patch.object(manage.getpass, 'getpass', return_value=self.password), \
                patch.object(manage, 'ask') as ordinary_prompt:
            self.assertEqual(manage.ask_password('RCON', 'old-private-value'), self.password)
        ordinary_prompt.assert_not_called()

    def test_low_disk_space_stops_the_pipeline_before_writing(self):
        command = [sys.executable, '-c', 'print("fixture output")']
        target = self.root / 'bounded-output'
        with recovery_crypto.password_descriptor(self.password) as descriptor, target.open('wb') as output:
            with patch.object(recovery_crypto.shutil, 'disk_usage', return_value=type('Disk', (), {'free': 0})()):
                with self.assertRaisesRegex(RuntimeError, 'free-space reserve'):
                    recovery_crypto.stream_commands([command], output, password_fd=descriptor,
                                                    target_directory=self.root)
        self.assertEqual(target.read_bytes(), b'')

    def test_real_terminal_hides_both_recovery_password_entries(self):
        process, terminal = pty.fork()
        if process == 0:
            try:
                password = recovery.read_recovery_password(self.instance.name, 'Recovery export', 'Fixture export.')
                os.write(1, b'PASSWORD_ACCEPTED\n' if password == self.password else b'WRONG_PASSWORD\n')
                os._exit(0)
            except BaseException:
                os._exit(1)
        transcript = b''
        sent = 0
        reaped = False
        deadline = time.monotonic() + 10
        try:
            while time.monotonic() < deadline:
                if select.select([terminal], [], [], 0.1)[0]:
                    try:
                        chunk = os.read(terminal, 4096)
                    except OSError:
                        break
                    if not chunk:
                        break
                    transcript += chunk
                    prompt = (b'Recovery export password (hidden): ' if sent == 0 else
                              b'Repeat recovery export password (hidden): ')
                    if sent < 2 and prompt in transcript:
                        os.write(terminal, self.password.encode() + b'\n')
                        sent += 1
                finished, status = os.waitpid(process, os.WNOHANG)
                if finished:
                    reaped = True
                    self.assertEqual(status, 0)
                    break
            self.assertIn(b'PASSWORD_ACCEPTED', transcript)
            self.assertNotIn(self.password.encode(), transcript)
            self.assertEqual(sent, 2)
        finally:
            if not reaped:
                finished, status = os.waitpid(process, os.WNOHANG)
                if not finished:
                    os.kill(process, signal.SIGKILL)
                    os.waitpid(process, 0)
            os.close(terminal)

    def test_pipeline_rejects_producer_failure_and_size_or_time_limit(self):
        cases = [([sys.executable, '-c', 'import sys; print("data"); sys.exit(3)'], {}, 'pipeline failed'),
                 ([sys.executable, '-c', 'print("large output")'], {'byte_limit': 2}, 'size limit'),
                 ([sys.executable, '-c', 'import time; time.sleep(10)'], {'timeout': 0.01}, 'time budget')]
        for command, options, error in cases:
            with self.subTest(error=error):
                with recovery_crypto.password_descriptor(self.password) as descriptor:
                    with self.assertRaisesRegex(RuntimeError, error):
                        recovery_crypto.stream_commands([command], None, password_fd=descriptor,
                                                        target_directory=self.root, **options)


if __name__ == '__main__':
    unittest.main()
