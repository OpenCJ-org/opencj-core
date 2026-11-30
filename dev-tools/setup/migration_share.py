"""Publish one source-operated migration snapshot to a read-only SSH account."""
import argparse
import grp
import os
from pathlib import Path
import pwd
import re
import shlex
import subprocess
import sys
import tempfile

import terminal_ui as ui

from assets import sha256_file
from operations import operation_lock, read_json, save_json

BASE = Path('/var/lib/opencj-migration')
HELPER = 'dev-tools/setup/migration_share.py'


def reader_name(project):
    suffix = project.rsplit('-', 1)[-1]
    if not re.fullmatch('[a-f0-9]{8}', suffix):
        raise ValueError('Invalid migration project identifier')
    return 'ocjm-' + suffix


def source_command(migration, action, *, multiline=False):
    ssh = migration['ssh']
    groups = [['sudo', 'python3', '-B', migration['source_root'].rstrip('/') + '/' + HELPER, action],
              ['--reader', ssh['user']]]
    if action == 'publish':
        public = Path(ssh['key'] + '.pub').read_text().strip().split()
        if len(public) < 2 or public[0] != 'ssh-ed25519':
            raise ValueError('Expected the dedicated migration reader’s Ed25519 public key')
        groups.extend([['--source-instance', migration['source_instance']], ['--intent', migration['intent']]])
        if migration.get('allowed_player'):
            groups.append(['--allow-player', migration['allowed_player']])
        if migration.get('game_source') == 'steamcmd':
            groups.append(['--without-base-game'])
        groups.append(['--public-key', ' '.join(public[:2])])
    separator = ' \\\n    ' if multiline else ' '
    return separator.join(shlex.join(group) for group in groups)


def reader_permissions(path, gid, mode):
    os.chown(path, 0, gid)
    path.chmod(mode)


def publish_files(bundle, target, gid, source_directory, intent):
    """Publish only manifest payloads. Hard links keep the snapshot's disk usage bounded."""
    manifest = read_json(bundle / 'manifest.json')
    manifest['files'] = {name: info for name, info in manifest['files'].items()
                         if name == 'database.sql' or name.startswith(('game/', 'mod/', 'runtime/'))}
    manifest['source_export'] = {'instance': str(source_directory), 'intent': intent,
                                 'reader': target.parent.name}
    if target.exists():
        if read_json(target / 'manifest.json') != manifest:
            raise ValueError('Published snapshot differs. Existing data was preserved.')
        reader_permissions(target, gid, 0o750)
        return
    with tempfile.TemporaryDirectory(dir=target.parent) as scratch:
        stage = Path(scratch) / 'files'
        stage.mkdir()
        for name in ('game/usermaps', 'mod', 'runtime'):
            (stage / name).mkdir(parents=True, exist_ok=True)
        for name in manifest['files']:
            relative = Path(name)
            if relative.is_absolute() or '..' in relative.parts or not relative.parts:
                raise ValueError('Unsafe snapshot filename')
            source = bundle / relative
            if source.resolve() != source or not source.is_file():
                raise ValueError('Expected a regular snapshot file')
            dest = stage / relative
            dest.parent.mkdir(parents=True, exist_ok=True)
            os.link(source, dest)
            reader_permissions(dest, gid, 0o640)
        save_json(stage / 'manifest.json', manifest)
        reader_permissions(stage / 'manifest.json', gid, 0o640)
        for directory, _, _ in os.walk(stage):
            reader_permissions(Path(directory), gid, 0o750)
        stage.rename(target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest='action', required=True)
    publish = actions.add_parser('publish')
    publish.add_argument('--source-instance', type=Path, required=True)
    publish.add_argument('--public-key', required=True)
    publish.add_argument('--intent', choices=('cutover', 'rehearsal'), required=True)
    publish.add_argument('--allow-player', default='')
    publish.add_argument('--without-base-game', action='store_true')
    for action in (publish, actions.add_parser('accept'), actions.add_parser('revoke')):
        action.add_argument('--reader', required=True)
    args = parser.parse_args()
    if os.geteuid() or not re.fullmatch(r'ocjm-[a-f0-9]{8}', args.reader):
        parser.error('Run with sudo and the reader name printed by the destination installer')
    os.umask(0o077)
    from offsite import KEY_DIRECTORY, ensure_transfer_account, restrict_receiver_ssh
    home = BASE / args.reader
    bundle = home / 'private'
    target = home / 'download'
    marker = 'OpenCJ migration export ' + args.reader
    if args.action == 'publish':
        if not re.fullmatch(r'ssh-ed25519 [A-Za-z0-9+/]{68}', args.public_key):
            parser.error('Expected the single Ed25519 public key printed by the installer')
        BASE.mkdir(exist_ok=True)
    if BASE.is_symlink() or BASE.stat().st_uid != 0 or BASE.stat().st_mode & 0o022:
        raise RuntimeError('Unsafe migration export parent; preserved')
    if args.action == 'publish':
        BASE.chmod(0o711)
        home.mkdir(exist_ok=True)
    if home.is_symlink() or home.stat().st_uid != 0 or home.stat().st_mode & 0o022:
        raise RuntimeError('Unsafe migration export directory; preserved')
    with operation_lock(home / '.share.lock'):
        if args.action == 'publish':
            from source import export_source
            entry = ensure_transfer_account(args.reader, home, marker)
            group = grp.getgrgid(entry.pw_gid)
            if group.gr_name != args.reader or set(group.gr_mem) - {args.reader}:
                raise RuntimeError('The export reader needs its own private primary group')
            reader_permissions(home, entry.pw_gid, 0o710)
            restrict_receiver_ssh(args.reader, target, args.public_key, read_only=True)
            ui.heading('Prepare the ' + args.intent + ' snapshot', context='SOURCE SERVER')
            export_source(args.source_instance, bundle, intent=args.intent, allowed_player=args.allow_player,
                          without_base_game=args.without_base_game, allow_offline=True)
            with ui.activity('Publishing the verified files for the destination reader'):
                publish_files(bundle, target, entry.pw_gid, args.source_instance, args.intent)
            print('Snapshot available for read-only download. Continue in the destination installer.')
            return
        entry = pwd.getpwnam(args.reader)
        if entry.pw_gecos != marker or entry.pw_dir != str(home):
            raise ValueError('Unrelated Linux account; preserved')
        if args.action == 'revoke':
            (KEY_DIRECTORY / args.reader).unlink(missing_ok=True)
            if target.is_dir():
                target.chmod(0o700)
            print('Read access revoked. The source snapshot is preserved in ' + str(home))
            return
        digest = sha256_file(target / 'manifest.json')
        subprocess.run([sys.executable, '-B', str(Path(__file__).with_name('migration.py')),
                        'accept-cutover', '--bundle', str(bundle)], check=True)
        receipt = target / 'cutover-accepted.json'
        save_json(receipt, {'manifest_sha256': digest})
        reader_permissions(receipt, entry.pw_gid, 0o640)
        print('Cutover accepted. Continue in the destination installer.')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        raise SystemExit('Source operation stopped. ' + str(error)) from None
