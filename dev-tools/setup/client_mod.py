"""Install a compiled client mod (mod.ff and z_opencj.iwd) for every server on this host.

`opencj upgrade` never builds or replaces these two files: they are built with the
Windows CoD4 Mod Tools (docs/operations/client-assets.md). This command puts one
build into the host's shared mod folder, keeps the previous pair beside it, and
fully restarts each running server, because a server keeps offering the old
mod.ff size to players until its process restarts.
"""

import argparse
from datetime import datetime, timezone
import os
from pathlib import Path
import re
import shutil
import sys
import zipfile

from assets import sha256_file
import install
from operations import operation_lock, read_json
import source

FASTFILE_NAME = 'mod.ff'
IWD_NAME = 'z_opencj.iwd'
# The server lists the fastfiles players must have in sv_referencedFFNames and, at
# the same positions, their sizes in sv_referencedFFCheckSums. The OpenCJ mod's
# entry is its path without the .ff suffix.
FASTFILE_NAMES_DVAR = 'sv_referencedFFNames'
FASTFILE_SIZES_DVAR = 'sv_referencedFFCheckSums'
MOD_FASTFILE_REFERENCE = 'mods/opencj/mod'
BACKUP_PREFIX = 'mod-before-'


def host_mod_dir(host):
    """The shared mod folder every installation in this host plan reads."""
    plan = read_json(host / 'host-setup.json')
    mod_dirs = set()
    for name in plan.get('completed', []):
        settings = read_json(host / name / 'installation.json')
        mod_dirs.add(settings['mod_dir'])
    if len(mod_dirs) != 1:
        raise RuntimeError('Expected all installations to share one mod folder; found ' + str(len(mod_dirs)))
    return Path(mod_dirs.pop())


def console_dvar(text, dvar):
    """The value in a console reply such as: "dvar" is: "value" default: ..."""
    plain = re.sub(r'\^[0-9]', '', text)
    match = re.search('"' + re.escape(dvar) + r'" is: ?"([^"]*)"', plain)
    if match is None:
        raise RuntimeError('The game console did not report ' + dvar)
    return match.group(1)


def offered_fastfile_bytes(fastfile_names, fastfile_sizes):
    """The mod.ff size a server offers, from its two referenced-fastfile lists."""
    names = fastfile_names.split()
    sizes = fastfile_sizes.split()
    if len(names) != len(sizes):
        raise RuntimeError('The server lists ' + str(len(names)) + ' fastfiles but ' + str(len(sizes)) + ' sizes')
    if MOD_FASTFILE_REFERENCE not in names:
        raise RuntimeError('The server does not offer ' + MOD_FASTFILE_REFERENCE)
    size_text = sizes[names.index(MOD_FASTFILE_REFERENCE)]
    if not size_text.isdigit():
        raise RuntimeError('Unexpected mod.ff size from the server: ' + size_text)
    return int(size_text)


def advertised_mod_bytes(container):
    """Ask a running game server which mod.ff size it offers to connecting players."""
    names = console_dvar(source.console_output(container, FASTFILE_NAMES_DVAR), FASTFILE_NAMES_DVAR)
    sizes = console_dvar(source.console_output(container, FASTFILE_SIZES_DVAR), FASTFILE_SIZES_DVAR)
    return offered_fastfile_bytes(names, sizes)


def check_build(mod_ff, iwd):
    """Refuse missing files and an IWD that is not a readable archive, before anything changes."""
    for path in (mod_ff, iwd):
        if not path.is_file() or path.stat().st_size == 0:
            raise ValueError('Missing or empty build output: ' + str(path))
    try:
        with zipfile.ZipFile(iwd) as archive:
            damaged_entry = archive.testzip()
    except zipfile.BadZipFile as error:
        raise ValueError(str(iwd) + ' is not an IWD (zip) archive') from error
    if damaged_entry is not None:
        raise ValueError(str(iwd) + ' has a damaged entry: ' + damaged_entry)


def back_up(mod_dir):
    """Copy the live pair into a new mod-before-<UTC time> folder beside the mod folder."""
    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')
    backup = mod_dir.parent / (BACKUP_PREFIX + stamp)
    backup.mkdir(mode=0o755)
    for name in (FASTFILE_NAME, IWD_NAME):
        live = mod_dir / name
        if live.exists():
            shutil.copy2(live, backup / name)
    return backup


def replace_file(new_file, target):
    """Rename a complete copy over the live file, so a server never reads half a file."""
    temporary = target.with_name('.' + target.name + '.next')
    shutil.copyfile(new_file, temporary)
    temporary.chmod(0o644)
    os.replace(temporary, target)


def print_files(label, mod_dir):
    print(label)
    for name in (FASTFILE_NAME, IWD_NAME):
        path = mod_dir / name
        if path.exists():
            print(f'  {name:14} {path.stat().st_size:>10} bytes  sha256 {sha256_file(path)}')


def other_iwds(mod_dir):
    """Every *.iwd in the mod folder reaches players, so a leftover one is worth a warning."""
    return sorted(path.name for path in mod_dir.glob('*.iwd') if path.name != IWD_NAME)


def restart_running_servers(host, mod_dir, *, assume_yes):
    """Restart every running server and confirm it offers the new mod.ff; return those left behind."""
    import manage

    expected_bytes = (mod_dir / FASTFILE_NAME).stat().st_size
    left_behind = []
    for name in read_json(host / 'host-setup.json').get('completed', []):
        instance = host / name
        settings = install.load_installation(instance)
        if not install.server_is_running(instance, settings):
            print(name + ' is not running; it uses the new files when it next starts.')
            continue
        try:
            manage.restart_instance(host, name, assume_yes=assume_yes)
        except (RuntimeError, SystemExit) as error:
            print(name + ' was not restarted: ' + str(error), flush=True)
            left_behind.append(name)
            continue
        container = install.compose(instance, settings, 'ps', '--quiet', 'server')
        offered_bytes = advertised_mod_bytes(container)
        if offered_bytes != expected_bytes:
            raise RuntimeError(name + ' offers a mod.ff of ' + str(offered_bytes) + ' bytes after its restart, not '
                               + str(expected_bytes))
        print(name + ' offers the new mod.ff (' + str(offered_bytes) + ' bytes).')
    return left_behind


def install_client_mod(host, mod_ff, iwd, *, assume_yes):
    """Back up the live pair, install the new one and restart running servers to offer it."""
    check_build(mod_ff, iwd)
    mod_dir = host_mod_dir(host)
    with operation_lock(host / '.host-setup.lock'):
        print_files('Before:', mod_dir)
        backup = back_up(mod_dir)
        replace_file(mod_ff, mod_dir / FASTFILE_NAME)
        replace_file(iwd, mod_dir / IWD_NAME)
        print_files('Installed:', mod_dir)
        print('Previous files: ' + str(backup))
        for name in other_iwds(mod_dir):
            print('Warning: ' + name + ' in ' + str(mod_dir) + ' is also sent to players.')
        left_behind = restart_running_servers(host, mod_dir, assume_yes=assume_yes)
    if left_behind:
        for name in left_behind:
            print('Restart it when nobody is playing: sudo opencj restart ' + name)
        return 1
    print('Rollback: copy both files from ' + str(backup) + ' back and run sudo opencj restart NAME.')
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('command', choices=['client-mod'])
    parser.add_argument('--host-dir', type=Path, default=Path('/srv/opencj'))
    actions = parser.add_subparsers(dest='action', required=True)
    install_parser = actions.add_parser('install', help='Install one build and restart running servers')
    install_parser.add_argument('--mod-ff', type=Path, required=True)
    install_parser.add_argument('--iwd', type=Path, required=True, help='the build\'s z_opencj.iwd')
    install_parser.add_argument('--yes', action='store_true', help='Restart even when players are connected')
    args = parser.parse_args()
    if os.geteuid() != 0:
        parser.error('Run with sudo')
    os.umask(0o022)
    host = args.host_dir.expanduser().resolve()
    return install_client_mod(host, args.mod_ff.resolve(), args.iwd.resolve(), assume_yes=args.yes)


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (ValueError, RuntimeError) as error:
        print('Error: ' + str(error), file=sys.stderr)
        sys.exit(1)
