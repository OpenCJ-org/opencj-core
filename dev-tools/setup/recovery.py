#!/usr/bin/env python3
"""Export credentials, configuration, runtime files and owned SQL as encrypted recovery files."""

import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import getpass
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import warnings

import terminal_ui as ui
from assets import sha256_file
from configuration import ask_yes_no
from host_plan import validate_instance_name
from operations import inspect_container, operation_lock, read_json, run, save_json, write_private
from recovery_crypto import encryption_session, encrypt_stream, validate_passphrase, EXPORT_MAX_BYTES

REQUIRED_FILES = ('installation.json', 'compose.json', 'server.cfg', 'runtime.json')
OPTIONAL_FILES = ('join-password', 'rcon-password', 'download-key', 'downloads-nginx.conf', 'fast_downloads.js')
MAX_FILES = 100000
OMITTED_RUNTIME_DIRS = {'runtime/mods/opencj/maps', 'runtime/mods/opencj/opencj', 'runtime/usermaps'}
ROOT = Path(__file__).resolve().parents[2]


def collect_files(instance):
    """Select managed secrets/configuration and persistent runtime, never assets or old exports."""
    files = []
    for name in REQUIRED_FILES:
        if not (instance / name).is_file():
            raise ValueError('Missing recovery input: ' + name)
        files.append(name)
    for name in OPTIONAL_FILES:
        if (instance / name).exists():
            files.append(name)
    for name in ('secrets', 'website', 'runtime', 'backup-encryption'):
        tree = instance / name
        if not tree.exists():
            continue
        if not tree.is_dir():
            raise ValueError('Recovery input is not a directory: ' + name)
        if tree.is_symlink():
            raise ValueError('Recovery input cannot be a directory link: ' + name)
        for directory, subdirectories, names in os.walk(tree, followlinks=False):
            base = Path(directory)
            for child in list(subdirectories):
                path = base / child
                relative = path.relative_to(instance).as_posix()
                if relative in OMITTED_RUNTIME_DIRS:
                    subdirectories.remove(child)
                elif path.is_symlink():
                    raise ValueError('Recovery input contains a directory link: ' + relative)
            for child in names:
                path = base / child
                relative = path.relative_to(instance).as_posix()
                # Container-only directory links look like files to os.walk on the host.
                if relative in OMITTED_RUNTIME_DIRS:
                    continue
                if relative == 'runtime/mods/opencj/server.cfg' and path.is_symlink():
                    if os.readlink(path) != '/run/opencj/server.cfg':
                        raise ValueError('Unexpected runtime configuration link: ' + relative)
                    # runtime.py recreates this link; the real configuration is already required above.
                    continue
                if name == 'runtime' and path.suffix.lower() in ('.log', '.ff', '.iwd', '.so'):
                    continue
                files.append(relative)
                if len(files) > MAX_FILES:
                    raise ValueError('Recovery file count exceeds its limit')
    total_bytes = 0
    for name in files:
        with open_regular(instance, name) as stream:
            total_bytes += os.fstat(stream.fileno()).st_size
        if total_bytes > EXPORT_MAX_BYTES:
            raise ValueError('Recovery inputs exceed the export size limit')
    return sorted(files)


@contextmanager
def open_regular(instance, relative):
    """Open beneath the instance without following a replaced file or parent-directory link."""
    parts = Path(relative).parts
    if not parts or Path(relative).is_absolute() or '..' in parts:
        raise ValueError('Invalid recovery member path')
    directory = os.open(instance, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        for part in parts[:-1]:
            child = os.open(part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=directory)
            os.close(directory)
            directory = child
        descriptor = os.open(parts[-1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
        with os.fdopen(descriptor, 'rb') as stream:
            if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
                raise ValueError('Recovery input is not a regular file: ' + relative)
            yield stream
    finally:
        os.close(directory)


def pack_files(instance, files, output):
    """Stream a safe relative archive; refuse a file edited while its contents were copied."""
    total_bytes = 0
    with tarfile.open(fileobj=output, mode='w|gz', dereference=True) as archive:
        for relative in files:
            with open_regular(instance, relative) as stream:
                before = os.fstat(stream.fileno())
                total_bytes += before.st_size
                if total_bytes > EXPORT_MAX_BYTES:
                    raise ValueError('Recovery inputs grew beyond the export size limit')
                member = archive.gettarinfo(arcname=relative, fileobj=stream)
                member.mode = 0o600
                archive.addfile(member, stream)
                after = os.fstat(stream.fileno())
                if (before.st_size, before.st_mtime_ns, before.st_ctime_ns) != (
                        after.st_size, after.st_mtime_ns, after.st_ctime_ns):
                    raise RuntimeError('Recovery input changed during copying; retry the export')


def configuration_fingerprint(instance, files):
    digest = hashlib.sha256()
    for name in files:
        if name.startswith('runtime/'):
            continue
        digest.update(name.encode() + b'\0')
        with open_regular(instance, name) as stream:
            for chunk in iter(lambda: stream.read(65536), b''):
                digest.update(chunk)
    return digest.hexdigest()


def password_manager_sections(instance, settings):
    name = settings['name']
    backup = instance / 'backup-encryption'
    if backup.is_dir():
        entry = f'OpenCJ {name} — nightly backup key'
        key = backup / 'private-key.asc'
        if key.is_file():
            yield entry, ('Keep the password you chose for this key. In a private SSH terminal, run the command '
                          'below. Copy the whole block, including BEGIN and END, into a secure note in this '
                          'vault entry. Restoring a nightly backup needs both.'), shlex.join(['sudo', 'cat', str(key)])
        else:
            yield entry, 'Keep your existing off-machine private key and its password together.', ''
    yield f'OpenCJ {name} — recovery export', (
        'When you create an export, generate a different password for it. Save that password '
        'and the location of your downloaded copy in this entry.'), ''
    commands = []
    if (instance / 'rcon-password').is_file():
        commands.append(shlex.join(['sudo', 'cat', str(instance / 'rcon-password')]))
    if settings.get('join_password'):
        commands.append(shlex.join(['sudo', 'cat', str(instance / 'join-password')]))
    if commands:
        yield 'Optional: game passwords for everyday use', (
            'Run the command you need in your private SSH terminal. Copy its output into your vault. '
            'RCON is for administering the game. The join password is for players on a private server.'
        ), '\n'.join(commands)


def password_manager_guide(instance, settings):
    sections = [f"Credentials and recovery for {settings['name']}"]
    for title, body, command in password_manager_sections(instance, settings):
        sections.append('\n'.join(filter(None, (title, body, command))))
    sections.append('The encrypted configuration includes service credentials. Keep your existing '
                    'administrator SSH key and sudo password in their usual safe place.')
    return '\n\n'.join(sections) + '\n'


def show_password_manager_guide(instance, settings):
    ui.heading('What to save in your password manager', context=settings['name'])
    for title, body, command in password_manager_sections(instance, settings):
        ui.subheading(title)
        ui.note(body)
        if command:
            ui.command(command)
    ui.note('\nThe encrypted export includes the internal SQL passwords and configured game and Discord tokens.')


def recovery_instructions(settings, includes_database):
    sql = ('The database snapshot is database.sql.gz.gpg. Decrypt it with:\n'
           '  gpg --output database.sql.gz --decrypt database.sql.gz.gpg\n'
           'Then use sudo opencj restore NAME /absolute/path/database.sql.gz on a newly prepared\n'
           'owning instance with the same schema name. That command replaces its data; verify\n'
           'the destination first. The snapshot contains application data/routines/triggers/events,\n'
           'not MySQL user accounts/grants; new setup provisions restricted accounts.\n')
    if not includes_database:
        sql = ('This instance does NOT own its database. There is no SQL snapshot in this export.\n'
               'Export the owning instance too; its database backup is required for recovery.\n')
    return (
        'OpenCJ recovery export, format 1\n\n'
        'Keep every file in this directory together and store an off-machine copy. The password\n'
        'is not saved here. SHA256SUMS detects transfer mistakes; GnuPG verifies encryption integrity.\n'
        'Verify and decrypt on a trusted machine with GnuPG installed:\n'
        '  sha256sum -c SHA256SUMS\n'
        '  umask 077\n'
        '  gpg --output configuration.tar.gz --decrypt configuration.tar.gz.gpg\n'
        '  mkdir recovered\n'
        '  tar --no-same-owner -xzf configuration.tar.gz -C recovered\n'
        'Wait for successful GnuPG completion before extracting or importing. Wrong-password or\n'
        'damaged-file errors mean the decrypted output must not be used.\n\n' + sql + '\n'
        'The configuration archive contains instance records, service secrets and persistent\n'
        'runtime files, including checkpoint drafts. Game/mod/map binaries, runtime logs, Docker\n'
        'volumes/images, host OS/SSH settings, host alert settings and external source SSH keys are\n'
        'not included. Copy usermaps/mod assets separately using the migration workflow; obtain\n'
        'stock game files with SteamCMD. Keep provider/SSH/sudo access in your password manager.\n'
        'SQL is transaction-consistent; runtime files are copied separately while gameplay may\n'
        'continue, so they are not an atomic game+database snapshot. Use cutover for an exact move.\n\n'
        'Rebuild a missing machine with the documented setup using the original compatible release\n'
        '(' + settings['release'] + '). Treat recovered configuration as a reference: do not copy\n'
        'installation.json or Compose identities blindly onto another installation. Re-enter the\n'
        'operator settings/tokens, restore SQL on its owner and copy the recovered checkpoints\n'
        'into the new runtime while the target game is stopped. Assign its new service UID/GID.\n'
        'Keep player IDs aligned with draft filenames. Run the setup check and verify gameplay.\n'
        'This export verifies encryption by full decryption; it does not perform a SQL restore test.\n'
        'Retain scheduled SQL backups too. Refresh this export after configuration/credential changes.\n')


@contextmanager
def database_for_export(instance, settings):
    """Temporarily start only an existing stopped database, restoring its prior state on exit."""
    from install import compose, server_is_running, wait_for_database
    identifier = compose(instance, settings, 'ps', '--all', '--quiet', 'db')
    if not identifier or '\n' in identifier:
        raise RuntimeError('Expected one existing owned database container for recovery')
    record = instance / 'recovery-database.json'
    was_stopped = not inspect_container(identifier)['State']['Running']
    if record.exists():
        if read_json(record).get('container') != identifier or server_is_running(instance, settings):
            raise RuntimeError('Interrupted recovery database state changed; preserve it for operator review')
        was_stopped = True
    if was_stopped:
        save_json(record, {'container': identifier, 'restore_stopped': True})
    try:
        if was_stopped:
            run(['docker', 'start', identifier])
        wait_for_database(instance, settings)
        yield
    finally:
        if was_stopped:
            run(['docker', 'stop', '--time', '30', identifier], timeout=60)
            record.unlink()


def export_recovery(instance, settings, destination, passphrase):
    """Publish one new directory only after both encrypted streams verify; never overwrite an export."""
    validate_passphrase(passphrase)
    files = collect_files(instance)
    fingerprint = configuration_fingerprint(instance, files)
    destination = destination.expanduser().absolute()
    if destination.exists() or destination.is_symlink():
        raise ValueError('Recovery destination exists; choose a new directory')
    if not destination.parent.is_dir():
        raise ValueError('Recovery destination parent must already exist')
    includes_database = settings['database']['mode'] == 'new'
    destination.mkdir(mode=0o700)
    complete = False
    try:
        with encryption_session(passphrase) as gpg:
            with tempfile.TemporaryDirectory(prefix='.inventory-', dir=destination) as temporary:
                inventory = Path(temporary) / 'files.json'
                save_json(inventory, files)
                command = [sys.executable, '-B', str(Path(__file__).resolve()), '_pack',
                           '--instance-dir', str(instance), '--inventory', str(inventory)]
                encrypt_stream([command], destination / 'configuration.tar.gz.gpg', passphrase, gpg)
            if includes_database:
                with database_for_export(instance, settings):
                    from maintenance import prepare_database_dump
                    command, cleanup = prepare_database_dump(instance, settings)
                    try:
                        encrypt_stream([command, ['gzip', '-c']], destination / 'database.sql.gz.gpg', passphrase, gpg)
                    finally:
                        cleanup()
        if configuration_fingerprint(instance, collect_files(instance)) != fingerprint:
            raise RuntimeError('Configuration changed during export; retry with the current settings')
        encrypted = sorted(destination.glob('*.gpg'))
        write_private(destination / 'SHA256SUMS', ''.join(sha256_file(path) + '  ' + path.name + '\n'
                                                       for path in encrypted))
        write_private(destination / 'README.txt', recovery_instructions(settings, includes_database))
        write_private(destination / 'PASSWORD-MANAGER.txt', password_manager_guide(instance, settings))
        save_json(destination / 'COMPLETE.json', {
            'format': 1, 'name': settings['name'], 'database': settings['database']['name'],
            'includes_database': includes_database, 'configuration_fingerprint': fingerprint,
            'encrypted_files': [path.name for path in encrypted], 'decryption_verified': True,
            'created_utc': datetime.now(timezone.utc).isoformat(),
        })
        complete = True
    finally:
        if not complete:
            # Only this invocation's newly created directory is owned here.
            shutil.rmtree(destination)
    return fingerprint


def read_recovery_password(name, purpose, explanation):
    if not sys.stdin.isatty():
        raise ValueError(purpose + ' needs an interactive SSH terminal for its hidden password prompt')
    ui.subheading(purpose + ' password')
    ui.note(explanation)
    ui.note(f'In your password manager, create “OpenCJ {name} — {purpose.lower()}”. '
            'Generate a random password of at least 20 characters. Enter it twice below to confirm.')
    with warnings.catch_warnings():
        warnings.simplefilter('error', getpass.GetPassWarning)
        password = getpass.getpass(purpose + ' password (hidden): ')
        validate_passphrase(password)
        if getpass.getpass('Repeat ' + purpose.lower() + ' password (hidden): ') != password:
            raise ValueError(purpose + ' password entries did not match')
    return password


def default_destination(instance):
    directory = instance / 'recovery-exports'
    directory.mkdir(mode=0o700, exist_ok=True)
    timestamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')
    return directory / (instance.name + '-' + timestamp)


def run_export(instance, settings, destination=None):
    password = read_recovery_password(
        settings['name'], 'Recovery export',
        'This password opens this copy of your server configuration, credentials and any included database. '
        'Generate a fresh password for this export, separate from the nightly backup key password. '
        'Keep the password for each older export you still have.')
    if destination is None:
        destination = default_destination(instance)
    fingerprint = export_recovery(instance, settings, destination, password)
    save_json(instance / 'recovery-handoff.json', {
        'configuration_fingerprint': fingerprint, 'export': str(destination),
        'state': 'exported', 'off_machine_copy_confirmed': False,
    })
    ui.success('Recovery export verified.')
    show_export_download(destination, settings['name'])


def show_export_download(destination, name):
    ui.subheading('Download your encrypted recovery export')
    ui.note('In a second SSH terminal on this server, sign in as your regular administrator. '
            'Paste these lines together to make one private download in your home directory.')
    command = shlex.join(['sudo', 'tar', '-C', str(destination), '-cf', '-', '.'])
    ui.command(f'copy=$(mktemp --suffix=.tar "$HOME/opencj-{name}-XXXXXXXX") &&\n'
               f'  {command} > "$copy" &&\n'
               '  printf "Download this file: %s\\n" "$copy"')
    ui.note('\nOn your computer, open SFTP with the same SSH host, port, user and key. '
            'Download the file at the printed path. Save its location beside the recovery export '
            'password in your vault. The .tar contains the encrypted files and their restore instructions.')


def show_saved_download(receipt, name, instance):
    destination = Path(receipt['export']) if receipt.get('export') else None
    if destination and (destination / 'COMPLETE.json').is_file():
        show_export_download(destination, name)
    else:
        ui.note('To create an encrypted export, run')
        ui.command(shlex.join(['sudo', 'opencj', 'recovery', name, '--instance-dir', str(instance)]))


def offer_recovery(instance, settings):
    """Run once per configuration; a declined/failed step can be retried without reinstalling."""
    show_password_manager_guide(instance, settings)
    migration = settings.get('migration', {})
    if migration.get('ssh', {}).get('read_only_export'):
        from migration_share import source_command
        ui.heading('Revoke the migration reader key', context='IMPORTANT', important=True)
        ui.note(f"On the SOURCE SERVER ({migration['ssh']['host']}), run this command in your "
                "administrator terminal. Until revoked, the reader can download the migration snapshot.")
        ui.command(source_command(migration, 'revoke', multiline=True))
        ui.note('\nLook for “Read access revoked”. If you already saw that message for this reader, '
                'this step is complete. Scheduled backups use a separate upload key.')
    ui.subheading('Recovery export on this server')
    command = ('sudo opencj recovery ' + settings['name'] +
               ' --instance-dir ' + shlex.quote(str(instance)))
    fingerprint = configuration_fingerprint(instance, collect_files(instance))
    receipt = instance / 'recovery-handoff.json'
    previous = read_json(receipt) if receipt.is_file() else {}
    if previous.get('configuration_fingerprint') == fingerprint:
        if previous.get('state') == 'exported':
            show_saved_download(previous, settings['name'], instance)
        else:
            ui.note('Recovery export deferred. To return to it, run')
            ui.command(command)
        return
    if not sys.stdin.isatty():
        ui.note('Recovery export pending. In an interactive SSH terminal, run')
        ui.command(command)
        return
    ui.note('This export saves the server configuration and credentials for recovery. '
            'You will create a separate password that opens this export.')
    if not ask_yes_no('Create an encrypted recovery export for ' + settings['name'] + ' now?', True):
        previous.update(configuration_fingerprint=fingerprint, state='deferred')
        save_json(receipt, previous)
        ui.note('Recovery export deferred. To return to it, run')
        ui.command(command)
        return
    try:
        run_export(instance, settings)
    except (ValueError, RuntimeError, OSError, subprocess.TimeoutExpired, getpass.GetPassWarning) as error:
        print('Installation is ready, but recovery export is pending: ' + str(error))
        ui.note('To retry the recovery export, run')
        ui.command(command)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('name', help='Installed instance name')
    parser.add_argument('--host-dir', type=Path, default=Path('/srv/opencj'))
    parser.add_argument('--instance-dir', type=Path, help='Explicit installation directory instead of host-dir/name')
    parser.add_argument('--inventory', type=Path, help=argparse.SUPPRESS)
    action = parser.add_mutually_exclusive_group()
    action.add_argument('--guide', action='store_true',
                        help='Show vault instructions and how to download the last completed export')
    action.add_argument('--output', type=Path, help='New export directory; existing paths are never replaced')
    args = parser.parse_args()
    if args.name == '_pack':
        pack_files(args.instance_dir, read_json(args.inventory), sys.stdout.buffer)
        return
    if os.geteuid() != 0:
        parser.error('Run with sudo to read this installation\'s protected secrets')
    os.umask(0o077)
    validate_instance_name(args.name)
    instance = (args.instance_dir or args.host_dir / args.name).expanduser().resolve()
    from install import load_installation, verify_managed_files
    from service_control import require_available
    with operation_lock(instance / '.setup.lock'):
        settings = load_installation(instance, allow_other_release=True)
        if settings['name'] != args.name:
            raise ValueError('Instance name differs from the selected installation')
        if settings['state'] != 'ready':
            raise ValueError('Finish setup before exporting recovery files')
        if args.guide:
            show_password_manager_guide(instance, settings)
            receipt = instance / 'recovery-handoff.json'
            show_saved_download(read_json(receipt) if receipt.is_file() else {}, settings['name'], instance)
            return
        require_available(instance)
        verify_managed_files(instance, settings)
        show_password_manager_guide(instance, settings)
        run_export(instance, settings, args.output)


if __name__ == '__main__':
    try:
        main()
    except (ValueError, RuntimeError, OSError, subprocess.TimeoutExpired, getpass.GetPassWarning) as error:
        print('Recovery export failed: ' + str(error), file=sys.stderr)
        sys.exit(1)
