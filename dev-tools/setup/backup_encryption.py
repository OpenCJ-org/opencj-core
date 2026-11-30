"""Public-key encryption for unattended SQL backups; private-key passwords stay with the operator."""

from contextlib import contextmanager
import os
from pathlib import Path
import re
import secrets
import shlex
import subprocess
import sys
import tempfile

import terminal_ui as ui
from configuration import ask
from operations import read_json, save_json, write_private
from recovery_crypto import gpg_session, password_descriptor, stream_commands, validate_passphrase

# A normal exported recovery key is a few kilobytes. Bound operator-supplied key imports.
MAX_KEY_BYTES = 1024 * 1024
KEY_TIMEOUT_SECONDS = 120
KEY_DIRECTORY = 'backup-encryption'


def key_command(gpg, arguments, *, payload=None, password=None):
    """Run bounded key operations without logging key material or passwords."""
    options = dict(input=payload, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                   timeout=KEY_TIMEOUT_SECONDS, check=True)
    if password is None:
        return subprocess.run([*gpg, *arguments], **options).stdout
    with password_descriptor(password) as descriptor:
        return subprocess.run([*gpg, '--passphrase-fd', str(descriptor), *arguments],
                              pass_fds=(descriptor,), **options).stdout


def read_public_key(path):
    if path.is_symlink() or not path.is_file() or path.stat().st_size > MAX_KEY_BYTES:
        raise ValueError('Backup recipient must be a regular public-key file smaller than 1 MiB')
    return path.read_bytes()


def import_recipient(gpg, public_key):
    """Accept one usable public identity, never private key material in the nightly keyring."""
    preview = key_command(gpg, ['--with-colons', '--import-options', 'show-only',
                                '--dry-run', '--import'], payload=public_key).decode()
    if any(line.startswith(('sec:', 'ssb:')) for line in preview.splitlines()):
        raise ValueError('Supply only the public backup key, not a private key')
    key_command(gpg, ['--import'], payload=public_key)
    listing = key_command(gpg, ['--with-colons', '--list-keys']).decode().splitlines()
    primaries = [line.split(':') for line in listing if line.startswith('pub:')]
    if len(primaries) != 1 or primaries[0][1] in ('r', 'e', 'd') or 'E' not in primaries[0][11]:
        raise ValueError('Backup recipient must contain exactly one usable encryption identity')
    fingerprint = next(line.split(':')[9] for line in listing if line.startswith('fpr:'))
    if not re.fullmatch(r'[A-F0-9]{40,64}', fingerprint):
        raise ValueError('Invalid backup key fingerprint')
    # This also checks the actual subkey selection, rather than trusting metadata alone.
    key_command(gpg, encryption_arguments(fingerprint), payload=b'OpenCJ recipient validation')
    return fingerprint


def encryption_arguments(fingerprint):
    return ['--trust-model', 'always', '--recipient', fingerprint, '--cipher-algo', 'AES256',
            '--compress-algo', 'none', '--encrypt', '--output', '-']


@contextmanager
def backup_recipient(instance):
    """Load only the pinned public key; a missing or replaced key fails before pruning/dumping."""
    directory = instance / KEY_DIRECTORY
    if directory.is_symlink() or not directory.is_dir():
        raise RuntimeError('Backup encryption is not configured; rerun setup/configure interactively')
    with gpg_session() as gpg:
        fingerprint = import_recipient(gpg, read_public_key(directory / 'recipient.asc'))
        if read_json(directory / 'key.json').get('fingerprint') != fingerprint:
            raise RuntimeError('Backup recipient changed; preserve the existing recovery key')
        yield gpg, fingerprint


def encrypt_backup(commands, target, recipient, *, byte_limit, reserve_bytes):
    gpg, fingerprint = recipient
    with target.open('xb') as output:
        target.chmod(0o600)
        stream_commands([*commands, [*gpg, *encryption_arguments(fingerprint)]], output,
                        target_directory=target.parent, byte_limit=byte_limit,
                        reserve_bytes=reserve_bytes)


def key_instructions(fingerprint, generated):
    private = (
        'Save private-key.asc as a password-manager attachment or in separate off-machine storage.\n'
        'Save its password in your vault. Losing the key or password makes its backups unrecoverable.\n'
        'After verifying your off-machine copy, you may remove private-key.asc from this server;\n'
        'scheduled backups use only recipient.asc and key.json. Never save the key password here.\n'
    ) if generated else 'Keep the matching private key and its password in your existing offline recovery storage.\n'
    return (
        'OpenCJ automatic backup recovery\nFingerprint: ' + fingerprint + '\n\n' + private +
        '\nRestore on a trusted machine with GnuPG installed:\n'
        '  umask 077\n'
        '  mkdir recovery-keyring\n'
        '  chmod 700 recovery-keyring\n'
        '  gpg --homedir ./recovery-keyring --import private-key.asc\n'
        '  gpg --homedir ./recovery-keyring --output database.sql.gz --decrypt BACKUP.sql.gz.gpg\n'
        'Enter the backup-key password only when restoring. Wait for successful GnuPG completion;\n'
        'discard partial output if decryption fails. Then use opencj restore NAME /absolute/path/database.sql.gz\n'
        'on the intended owning instance (this replaces its database). Remove decrypted copies after use.\n'
        'Scheduled dumps include player login credentials. Local files and uploads are encrypted.\n'
        'Encryption protects stored copies, not a compromised running database or administrator.\n'
        'Existing off-site plaintext history is not changed by the sender; update the receiver and\n'
        'convert or retire that history separately. Keep older private keys while their backups exist.\n'
    )


def create_backup_key(instance, *, password=None, public_key=None):
    """Publish a complete, validated key directory atomically; retries never rotate an existing key."""
    destination = instance / KEY_DIRECTORY
    if destination.exists() or destination.is_symlink():
        raise ValueError('Backup key directory already exists; preserved')
    generated = public_key is None
    if generated:
        validate_passphrase(password)
    with tempfile.TemporaryDirectory(prefix='.backup-key-', dir=instance) as staging:
        directory = Path(staging) / KEY_DIRECTORY
        directory.mkdir(mode=0o700)
        with gpg_session() as gpg:
            if generated:
                key_command(gpg, ['--quick-generate-key', 'OpenCJ backup recovery',
                                  'default', 'default', '0'], password=password)
                public_key = key_command(gpg, ['--armor', '--export'])
                private_key = key_command(gpg, ['--armor', '--export-secret-keys'], password=password)
                write_private(directory / 'private-key.asc', private_key.decode())
        # Validate in a fresh public-only keyring, including a recovery probe for a new key.
        with gpg_session() as gpg:
            fingerprint = import_recipient(gpg, public_key)
            # Normalize binary and armored inputs to the same portable public-key export.
            public_key = key_command(gpg, ['--armor', '--export', fingerprint])
            probe = secrets.token_bytes(64)
            ciphertext = key_command(gpg, encryption_arguments(fingerprint), payload=probe)
        if generated:
            with gpg_session() as gpg:
                key_command(gpg, ['--import'], payload=private_key)
                try:
                    key_command(gpg, ['--decrypt'], payload=ciphertext, password='')
                except subprocess.CalledProcessError:
                    pass
                else:
                    raise RuntimeError('Refusing an unprotected backup recovery key')
                recovered = key_command(gpg, ['--decrypt'], payload=ciphertext, password=password)
                if recovered != probe:
                    raise RuntimeError('Backup recovery key verification failed')
        write_private(directory / 'recipient.asc', public_key.decode())
        save_json(directory / 'key.json', {'format': 1, 'fingerprint': fingerprint})
        write_private(directory / 'README.txt', key_instructions(fingerprint, generated))
        os.rename(directory, destination)
        descriptor = os.open(instance, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(descriptor)
        finally:
            os.close(descriptor)
    ui.success('Nightly backup encryption is ready.')
    if generated:
        ui.subheading('Save the recovery key off this server')
        ui.note('In your private SSH terminal, run this command. Copy every line from BEGIN to END '
                'into a secure note beside the nightly backup key password in your vault.')
        ui.command(shlex.join(['sudo', 'cat', str(destination / 'private-key.asc')]))
    ui.note('Recovery instructions: ' + str(destination / 'README.txt'))


def ensure_backup_key(instance, policy, *, name=None):
    name = name or instance.name
    if (instance / KEY_DIRECTORY).exists() or (instance / KEY_DIRECTORY).is_symlink():
        with backup_recipient(instance):
            return
    supplied = policy.get('recipient_file', '')
    if not supplied:
        if not sys.stdin.isatty():
            raise ValueError('Automatic backups need a public key: set backups.recipient_file, '
                             'or rerun setup/configure from an interactive SSH terminal')
        ui.subheading(f'Nightly backup encryption for {name}')
        ui.note('Setup uses a public key to encrypt each backup automatically. The matching private key '
                'and its password let you restore those backups.')
        ui.option('Enter', 'First setup? Press Enter to generate a new backup key. Next, save a random '
                  'password of at least 20 characters in your password manager and enter it twice.')
        ui.option('File path', 'Already have a GnuPG backup key pair? Enter the path to its exported public '
                  'key on this machine, for example /root/backup-public.asc. Keep the private key off-machine.')
        supplied = ask('Press Enter to generate a backup key, or enter the public-key file path')
    if supplied:
        create_backup_key(instance, public_key=read_public_key(Path(supplied).expanduser()))
    else:
        from recovery import read_recovery_password
        password = read_recovery_password(
            name, 'Nightly backup key',
            'This password unlocks the private key when you restore a nightly database backup. '
            'Scheduled backups run automatically. If you also create a recovery export, '
            'setup will ask for a different password for that export.')
        create_backup_key(instance, password=password)
