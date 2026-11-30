#!/usr/bin/env python3
"""Exercise actual GnuPG export and SQL restore in a disposable generated installation."""

import gzip
import importlib.util
import io
import json
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import sys
import tarfile
import uuid
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'dev-tools/setup'))
import backup_encryption
import configuration
import maintenance
import install
import recovery
from recovery_crypto import encryption_session, gpg_session, password_descriptor, verify_encrypted
from operations import inspect_container, run, save_json
from source import MySQL
from assets import sha256_file

SPEC = importlib.util.spec_from_file_location('backup_fixture', ROOT / 'dev-tools/scripts/backup.py')
backup = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(backup)


def decrypt(path, password, gpg):
    with password_descriptor(password) as descriptor:
        result = subprocess.run([*gpg, '--passphrase-fd', str(descriptor), '--decrypt', str(path)],
                                pass_fds=(descriptor,), capture_output=True, timeout=60)
    if result.returncode:
        raise RuntimeError('Fixture decryption failed')
    return result.stdout


def exercise_export(instance, settings, destination, password, *, stopped=False):
    identifier = install.compose(instance, settings, 'ps', '--all', '--quiet', 'db')
    if stopped:
        run(['docker', 'stop', identifier])
    before = {name: (instance / name).read_bytes() for name in recovery.collect_files(instance)}
    recovery.export_recovery(instance, settings, destination, password)
    assert inspect_container(identifier)['State']['Running'] != stopped
    assert not install.compose(instance, settings, 'ps', '--all', '--quiet', 'server')
    assert {name: (instance / name).read_bytes() for name in before} == before
    assert not (instance / 'recovery-database.json').exists()
    assert (destination / 'COMPLETE.json').is_file()
    assert destination.stat().st_mode & 0o777 == 0o700
    for path in destination.iterdir():
        assert path.is_file() and path.stat().st_mode & 0o777 == 0o600, path.name
    with encryption_session(password) as gpg:
        payload = decrypt(destination / 'configuration.tar.gz.gpg', password, gpg)
        with tarfile.open(fileobj=io.BytesIO(payload), mode='r:gz') as archive:
            assert set(archive.getnames()) == set(before)
            for name, expected in before.items():
                assert archive.extractfile(name).read() == expected, name
        sql = gzip.decompress(decrypt(destination / 'database.sql.gz.gpg', password, gpg))
        for wrong in ('wrong-password-but-long-enough',):
            try:
                verify_encrypted(destination / 'configuration.tar.gz.gpg', wrong, gpg)
            except RuntimeError:
                pass
            else:
                raise AssertionError('Wrong password was accepted')
        damaged = destination / 'damaged.gpg'
        encrypted = bytearray((destination / 'configuration.tar.gz.gpg').read_bytes())
        encrypted[-10] ^= 0x40
        damaged.write_bytes(encrypted)
        try:
            verify_encrypted(damaged, password, gpg)
        except RuntimeError:
            pass
        else:
            raise AssertionError('Damaged ciphertext was accepted')
        finally:
            damaged.unlink()
    original = (destination / 'configuration.tar.gz.gpg').read_bytes()
    try:
        recovery.export_recovery(instance, settings, destination, password)
    except ValueError:
        pass
    else:
        raise AssertionError('Existing export was overwritten')
    assert (destination / 'configuration.tar.gz.gpg').read_bytes() == original
    for path in destination.glob('*.txt'):
        contents = path.read_text()
        for secret in (password, settings['root_password'], settings['database']['password'],
                       settings['rcon_password'], settings['join_password']):
            assert secret not in contents
    return sql


def exercise_automatic_backup(instance, settings, evidence):
    """Use the actual nightly pipeline with no private key, then restore an off-site ciphertext copy."""
    password = secrets.token_urlsafe(32)
    backup_encryption.create_backup_key(instance, password=password)
    before = (instance / 'backup-encryption/recipient.asc').read_bytes()
    backup_encryption.ensure_backup_key(instance, {})
    assert (instance / 'backup-encryption/recipient.asc').read_bytes() == before
    private_key = evidence / 'offline-private-key.asc'
    (instance / 'backup-encryption/private-key.asc').rename(private_key)
    assert 'backup-encryption/recipient.asc' in recovery.collect_files(instance)
    settings['backups'] = {'enabled': True, 'keep': 7, 'max_gib': 2, 'reserve_gib': 2}
    install.save_installation(instance, settings)
    directory = instance / 'automatic-backups'
    directory.mkdir()
    legacy = directory / '20200101T033000Z.sql.gz'
    legacy_payload = gzip.compress(b'synthetic historical player login credential')
    legacy.write_bytes(legacy_payload)
    with patch.object(recovery, 'read_recovery_password', side_effect=AssertionError('Nightly password prompt')):
        maintenance.run_backup(instance)
    assert not legacy.exists()
    receipt = json.loads((instance / 'last-backup.json').read_text())
    target = Path(receipt['path'])
    assert target.name.endswith('.sql.gz.gpg') and receipt['encryption'] == 'OpenPGP'
    assert b'playerLogin' not in target.read_bytes()
    assert all(path.stat().st_mode & 0o777 == 0o600 for path in directory.iterdir())
    receiver = evidence / 'receiver'
    incoming = receiver / 'main-fixture'
    incoming.mkdir(parents=True)
    offsite = {'host': 'fixture.invalid', 'port': 22, 'user': 'fixture',
               'known_hosts': 'fixture.invalid ssh-ed25519 synthetic-fixture'}

    def local_rsync_transport(command, **options):
        # Exercise rsync bytes and receiver retention locally; SSH authentication has its own fixture.
        assert command[0] == 'rsync'
        return run(['rsync', '-t', '--partial', *command[5:-1], str(incoming) + '/'])

    with patch.object(maintenance, 'run', side_effect=local_rsync_transport):
        maintenance.upload_offsite(instance, offsite)
        maintenance.upload_offsite(instance, offsite)
    maintenance.run_receiver_retention(receiver, 2)
    uploaded = receiver / '.kept/main-fixture' / target.name
    assert uploaded.read_bytes() == target.read_bytes()
    with gpg_session() as gpg:
        backup_encryption.key_command(gpg, ['--import'], payload=private_key.read_bytes())
        try:
            decrypt(uploaded, 'wrong-password-but-long-enough', gpg)
        except RuntimeError:
            pass
        else:
            raise AssertionError('Wrong automatic-backup key password was accepted')
        sql = gzip.decompress(decrypt(uploaded, password, gpg))
        assert decrypt(directory / (legacy.name + '.gpg'), password, gpg) == legacy_payload
        damaged = evidence / 'damaged-automatic.gpg'
        ciphertext = bytearray(uploaded.read_bytes())
        ciphertext[-10] ^= 0x40
        damaged.write_bytes(ciphertext)
        try:
            decrypt(damaged, password, gpg)
        except RuntimeError:
            pass
        else:
            raise AssertionError('Damaged automatic backup was accepted')
    assert b'playerLogin' in sql
    # Put the protected key back only for the subsequent full recovery-export round trip.
    shutil.copyfile(private_key, instance / 'backup-encryption/private-key.asc')
    # Importing only the public key also supports an unattended fresh installation.
    other = evidence / 'other-owner'
    other.mkdir()
    with gpg_session() as gpg:
        backup_encryption.import_recipient(gpg, before)
        public_key_file = evidence / 'binary-public-key.gpg'
        public_key_file.write_bytes(backup_encryption.key_command(gpg, ['--export']))
    backup_encryption.ensure_backup_key(other, {'recipient_file': str(public_key_file)})
    assert not (other / 'backup-encryption/private-key.asc').exists()
    try:
        backup_encryption.create_backup_key(other, password=password)
    except ValueError:
        pass
    else:
        raise AssertionError('An existing recovery key was replaced')
    with gpg_session() as gpg:
        try:
            backup_encryption.import_recipient(gpg, private_key.read_bytes())
        except ValueError:
            pass
        else:
            raise AssertionError('Private key accepted as a nightly recipient')
    return sql


def main():
    if os.geteuid() != 0:
        raise RuntimeError('Run with sudo; production SQL client secret files are root-owned')
    if not all(shutil.which(command) for command in ('docker', 'gpg', 'gpgconf', 'gzip', 'rsync')):
        raise RuntimeError('Requires Docker, GnuPG, gzip and rsync on Linux')
    run(['docker', 'compose', 'version'])
    run(['docker', 'image', 'inspect', configuration.MYSQL_IMAGE])
    os.umask(0o077)
    identifier = uuid.uuid4().hex[:10]
    evidence = ROOT / 'dev-tools/local' / ('encrypted-recovery-' + identifier)
    instance = evidence / 'main-fixture'
    instance.mkdir(parents=True)
    game = evidence / 'game'
    mod = evidence / 'mod'
    game.mkdir()
    mod.mkdir()
    settings = configuration.validate_configuration({
        'name': 'recovery-' + identifier, 'bind_ip': '127.0.0.1',
        'game_assets': str(game), 'mod_assets': str(mod),
        'database': {'mode': 'new', 'name': 'recovery_fixture_cod4'},
        'backups': {'enabled': False}, 'geoip': {'enabled': False}, 'pruning': {'enabled': False},
    })
    settings.update(root_password=secrets.token_hex(32), game_dir=str(game), mod_dir=str(mod),
                    instance_dir=str(instance), state='ready', image='unused-game-fixture')
    install.write_instance_files(instance, settings)
    install.save_installation(instance, settings)
    document = json.loads((instance / 'compose.json').read_text())
    document['networks'] = {'default': {'internal': True}}
    save_json(instance / 'compose.json', document)
    settings['managed_hashes']['compose.json'] = sha256_file(instance / 'compose.json')
    install.save_installation(instance, settings)
    draft = instance / 'runtime/mods/opencj/checkpoints/drafts/1_mp_fixture_easy.a'
    draft.parent.mkdir(parents=True)
    draft.write_bytes(b'recovery checkpoint draft with private ownership')
    website = instance / 'website'
    website.mkdir()
    (website / 'database-password').write_text('synthetic website secret')
    password = secrets.token_urlsafe(32)
    restore_name = 'opencj-recovery-restore-' + identifier
    credentials = evidence / 'restore.env'
    credentials.write_text('MYSQL_ROOT_PASSWORD=' + secrets.token_hex(32) + '\n')
    try:
        run(['docker', 'volume', 'create', settings['volume']])
        install.compose(instance, settings, 'up', '-d', '--wait', '--wait-timeout', '180', 'db', timeout=240)
        install.wait_for_database(instance, settings)
        database = install.compose(instance, settings, 'ps', '--quiet', 'db')
        with MySQL(database, settings['database']['name']) as db:
            db.query("CREATE TABLE recoverySentinel(id INT PRIMARY KEY,value VARCHAR(64));\n"
                     "INSERT INTO recoverySentinel VALUES(1,'fixture saved value');\n"
                     "CREATE TABLE playerLogin(playerID INT PRIMARY KEY,uid1 INT,uid2 INT,uid3 INT,uid4 INT);\n"
                     "INSERT INTO playerLogin VALUES(1,101,202,303,404);\n"
                     "CREATE VIEW recoveryView AS SELECT value FROM recoverySentinel;\n"
                     "CREATE PROCEDURE recoveryProcedure() SELECT COUNT(*) FROM recoverySentinel;")
        nightly_sql = exercise_automatic_backup(instance, settings, evidence)
        first = evidence / 'first-export'
        sql = exercise_export(instance, settings, first, password)
        with MySQL(database, settings['database']['name']) as db:
            db.query("UPDATE recoverySentinel SET value='newer live value';")
        second = evidence / 'second-export'
        exercise_export(instance, settings, second, password, stopped=True)
        backup.run_command(['docker', 'run', '-d', '--name', restore_name, '--network', 'none',
                            '--memory', '768m', '--env-file', str(credentials), configuration.MYSQL_IMAGE])
        command = ['docker', 'exec', '-i', restore_name, 'sh', '-c',
                   'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" exec mysql -N -u root']
        backup.wait_for_database(command)
        backup.run_command(command, input=nightly_sql, timeout=180)
        with MySQL(restore_name, settings['database']['name']) as db:
            assert db.query('SELECT value FROM recoverySentinel;') == 'fixture saved value'
            assert db.query('SELECT value FROM recoveryView;') == 'fixture saved value'
            assert db.query('CALL recoveryProcedure();') == '1'
            assert db.query('SELECT uid1,uid2,uid3,uid4 FROM playerLogin;') == '101\t202\t303\t404'
        run(['docker', 'start', database])
        install.wait_for_database(instance, settings)
        with MySQL(database, settings['database']['name']) as db:
            assert db.query('SELECT value FROM recoverySentinel;') == 'newer live value'
        save_json(evidence / 'result.json', {'passed': True,
            'scope': 'Manual recovery plus public-only scheduled SQL encryption, legacy conversion, local rsync/receiver retention, offline-key SQL restore, password/integrity failures and stopped-state recovery'})
        print('PASS: unattended encrypted local/off-site SQL and offline-key restore; encrypted credentials/drafts and SQL round trip; wrong password/tampering rejected; '
              'independent live data, previous exports and stopped database state preserved')
    finally:
        if run(['docker', 'ps', '-aq', '--filter', 'name=^/' + restore_name + '$']):
            run(['docker', 'rm', '-f', '-v', restore_name])
        install.compose(instance, settings, 'down', '--volumes', timeout=180)
        run(['docker', 'volume', 'rm', settings['volume']])
        for path in evidence.iterdir():
            if path.name != 'result.json':
                if path.is_dir():
                    shutil.rmtree(path)
                else:
                    path.unlink()
        print('Evidence: ' + str(evidence))


if __name__ == '__main__':
    main()
