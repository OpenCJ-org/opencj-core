"""Offline failure, publication and retry boundaries for encrypted automatic backups."""

from contextlib import ExitStack, nullcontext
from datetime import datetime, timezone
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'setup'))
import backup_encryption
import install
import maintenance
import operations
import recovery_crypto
import service_control
from assets import sha256_file
from operations import save_json


class AutomaticEncryptionTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.instance = Path(temporary.name)
        self.directory = self.instance / 'automatic-backups'
        self.directory.mkdir()
        self.policy = {'enabled': True, 'keep': 7, 'max_gib': 2, 'reserve_gib': 1,
                       'offsite': {'enabled': False}}
        self.settings = {'name': 'main-fixture', 'state': 'ready', 'project': 'synthetic',
                         'database': {'mode': 'new'}, 'backups': self.policy}
        self.recipient = (['unused-gpg'], 'A' * 40)

    def test_missing_recipient_refuses_backup_before_dump_or_pruning(self):
        old = self.directory / '20200101T033000Z.sql.gz.gpg'
        old.write_bytes(b'previous successful backup')
        with patch.object(install, 'load_installation', return_value=self.settings), \
                patch.object(install, 'verify_managed_files'), \
                patch.object(service_control, 'require_available'), \
                patch.object(maintenance, 'prepare_database_dump') as dump:
            with self.assertRaisesRegex(RuntimeError, 'not configured'):
                maintenance.run_backup(self.instance)
        dump.assert_not_called()
        self.assertEqual(old.read_bytes(), b'previous successful backup')

    def test_backup_waits_for_a_watchdog_holding_the_installation_lock(self):
        # The nightly backup and the 2-minute watchdog start on the same minute; the
        # watchdog holds the lock briefly. The backup must wait, not fail the night.
        lock_path = self.instance / '.setup.lock'
        with ExitStack() as watchdog, \
                patch.object(install, 'load_installation', return_value=self.settings), \
                patch.object(install, 'verify_managed_files'), \
                patch.object(install, 'switched_off', return_value=False), \
                patch.object(service_control, 'require_available'), \
                patch.object(backup_encryption, 'backup_recipient', return_value=nullcontext(self.recipient)), \
                patch.object(maintenance, 'create_scheduled_backup') as create_backup:
            watchdog.enter_context(operations.operation_lock(lock_path))
            # The first retry pause stands for the watchdog finishing its check.
            with patch.object(operations.time, 'sleep', side_effect=lambda seconds: watchdog.close()) as pause:
                maintenance.run_backup(self.instance)
        pause.assert_called()
        create_backup.assert_called_once()

    def test_backup_still_fails_when_another_operation_keeps_the_lock(self):
        lock_path = self.instance / '.setup.lock'
        with ExitStack() as upgrade, \
                patch.object(install, 'load_installation', return_value=self.settings), \
                patch.object(maintenance, 'SCHEDULED_JOB_LOCK_WAIT_SECONDS', 0), \
                patch.object(maintenance, 'create_scheduled_backup') as create_backup:
            upgrade.enter_context(operations.operation_lock(lock_path))
            with self.assertRaisesRegex(operations.OperationInProgress, '.setup.lock'):
                maintenance.run_backup(self.instance)
        create_backup.assert_not_called()

    def test_unattended_setup_requires_an_explicit_public_key(self):
        with patch.object(backup_encryption.sys.stdin, 'isatty', return_value=False):
            with self.assertRaisesRegex(ValueError, 'recipient_file'):
                backup_encryption.ensure_backup_key(self.instance, self.policy)
        self.assertEqual(list(self.instance.iterdir()), [self.directory])

    def test_scheduler_never_enables_backups_without_a_recovery_key(self):
        with patch.object(backup_encryption, 'ensure_backup_key', side_effect=ValueError('key required')), \
                patch.object(maintenance, 'install_job') as install_job:
            with self.assertRaisesRegex(ValueError, 'key required'):
                maintenance.configure_instance_jobs(self.instance, self.settings)
        install_job.assert_not_called()

    def test_recipient_mismatch_fails_closed(self):
        directory = self.instance / 'backup-encryption'
        directory.mkdir()
        (directory / 'recipient.asc').write_bytes(b'public key fixture')
        save_json(directory / 'key.json', {'fingerprint': 'B' * 40})
        with patch.object(backup_encryption, 'gpg_session', return_value=nullcontext(['unused'])), \
                patch.object(backup_encryption, 'import_recipient', return_value='A' * 40):
            with self.assertRaisesRegex(RuntimeError, 'changed'):
                with backup_encryption.backup_recipient(self.instance):
                    self.fail('Accepted a replaced key')

    def test_offsite_never_uploads_plaintext_history(self):
        (self.instance / 'secrets').mkdir()
        (self.directory / '20200101T033000Z.sql.gz').write_bytes(b'old credentials')
        offsite = {'host': 'fixture.invalid', 'known_hosts': 'synthetic'}
        with patch.object(maintenance, 'run') as upload:
            with self.assertRaisesRegex(RuntimeError, 'plaintext'):
                maintenance.upload_offsite(self.instance, offsite)
        upload.assert_not_called()
        self.assertFalse((self.instance / 'last-offsite.json').exists())

    def test_failed_dump_preserves_last_copy_and_cleans_partial(self):
        old = self.directory / '20200101T033000Z.sql.gz.gpg'
        old.write_bytes(b'previous successful backup')

        def fail_pipeline(commands, target, recipient, **limits):
            target.write_bytes(b'partial ciphertext')
            raise RuntimeError('synthetic dump failure')

        with patch.object(maintenance, 'prepare_database_dump') as prepare, \
                patch.object(backup_encryption, 'encrypt_backup', side_effect=fail_pipeline):
            cleanup = unittest.mock.Mock()
            prepare.return_value = (['unused-dump'], cleanup)
            with self.assertRaisesRegex(RuntimeError, 'dump failure'):
                maintenance.create_scheduled_backup(self.instance, self.settings, self.policy, self.recipient)
        cleanup.assert_called_once()
        self.assertEqual(list(self.directory.iterdir()), [old])
        self.assertFalse((self.instance / '.automatic-backup.partial').exists())
        self.assertFalse((self.instance / 'last-backup.json').exists())

    def test_legacy_conversion_resumes_after_publish_before_plaintext_removal(self):
        source = self.directory / '20200101T033000Z.sql.gz'
        source.write_bytes(b'legacy compressed database')
        target = self.directory / (source.name + '.gpg')
        target.write_bytes(b'completed ciphertext')
        save_json(self.instance / 'backup-conversion.json', {
            'source': source.name, 'source_sha256': sha256_file(source),
            'encrypted_sha256': sha256_file(target),
        })
        maintenance.encrypt_legacy_backups(self.instance, self.directory, self.policy, self.recipient)
        self.assertEqual(list(self.directory.iterdir()), [target])
        self.assertFalse((self.instance / 'backup-conversion.json').exists())

    def test_legacy_conversion_resumes_before_ciphertext_publication(self):
        source = self.directory / '20200101T033000Z.sql.gz'
        source.write_bytes(b'legacy compressed database')
        temporary = self.instance / '.backup-conversion.partial'
        temporary.write_bytes(b'completed ciphertext')
        save_json(self.instance / 'backup-conversion.json', {
            'source': source.name, 'source_sha256': sha256_file(source),
            'encrypted_sha256': sha256_file(temporary),
        })
        maintenance.encrypt_legacy_backups(self.instance, self.directory, self.policy, self.recipient)
        target = self.directory / (source.name + '.gpg')
        self.assertEqual(target.read_bytes(), b'completed ciphertext')
        self.assertFalse(source.exists())
        self.assertFalse(temporary.exists())

    def test_failed_conversion_preserves_plaintext_without_uploading_it(self):
        source = self.directory / '20200101T033000Z.sql.gz'
        source.write_bytes(b'legacy backup')
        with patch.object(backup_encryption, 'encrypt_backup', side_effect=RuntimeError('full disk')):
            with self.assertRaisesRegex(RuntimeError, 'full disk'):
                maintenance.encrypt_legacy_backups(self.instance, self.directory, self.policy, self.recipient)
        self.assertEqual(source.read_bytes(), b'legacy backup')
        self.assertEqual(list(self.directory.iterdir()), [source])

    def test_receiver_retains_legacy_and_encrypted_history(self):
        incoming = self.instance / 'main-fixture'
        incoming.mkdir()
        for suffix in ('.sql.gz', '.sql.gz.gpg'):
            (incoming / ('20200101T033000Z' + suffix)).write_bytes(b'opaque fixture')
        with patch.object(maintenance.os, 'chown'):
            self.assertEqual(maintenance.secure_received(self.instance, datetime.now(timezone.utc)), [])
        kept = self.instance / '.kept/main-fixture'
        self.assertEqual(len(list(kept.iterdir())), 2)

    def test_public_pipeline_checks_upstream_failure_and_storage_limits(self):
        emitter = [sys.executable, '-c', "import sys; sys.stdout.buffer.write(b'x' * 1024)"]
        target = self.instance / 'partial'
        with target.open('wb') as output:
            with self.assertRaisesRegex(RuntimeError, 'size limit'):
                recovery_crypto.stream_commands([emitter], output, target_directory=self.instance,
                                                byte_limit=20, reserve_bytes=0)
        failing = [sys.executable, '-c', "import sys; print('partial'); sys.exit(1)"]
        with self.assertRaisesRegex(RuntimeError, 'pipeline failed'):
            recovery_crypto.stream_commands([failing], None, target_directory=self.instance)
        with target.open('wb') as output:
            with self.assertRaisesRegex(RuntimeError, 'free-space reserve'):
                recovery_crypto.stream_commands([emitter], output, target_directory=self.instance,
                                                reserve_bytes=10 ** 20)
        stalled = [sys.executable, '-c', 'import time; time.sleep(60)']
        with self.assertRaisesRegex(RuntimeError, 'time budget'):
            recovery_crypto.stream_commands([stalled], None, target_directory=self.instance, timeout=0.02)


if __name__ == '__main__':
    unittest.main()
