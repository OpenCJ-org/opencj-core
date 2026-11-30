"""Choose source administration privileges with read-only checks before migration."""

import shlex
import subprocess

from migration import ssh_arguments
from operations import save_json

# Run against the source's existing export helper, so it need not implement a new
# command. Inspect Docker and filesystem access only: never stop, copy or freeze.
ACCESS_PROBE = r"""
import os
from pathlib import Path
import sys

sys.path.insert(0, str(Path(sys.argv[1]) / 'dev-tools/setup'))
from source import select_source

selected = select_source(Path(sys.argv[2]))

def require_readable(path):
    if path.is_symlink():
        return
    if not path.is_file() or not os.access(path, os.R_OK):
        raise RuntimeError('Source file is not readable: ' + str(path))

def reject_walk_error(error):
    raise error

roots = [(Path(selected['runtime']), 'runtime'), (Path(selected['usermaps']), 'maps')]
if sys.argv[4] == 'copy':
    game = Path(selected['game'])
    for name in ('steam_api.so', 'steamclient.so'):
        require_readable(game / name)
    roots.extend([(game / 'main', 'iwd'), (game / 'zone', 'ff')])
mod = Path(selected['mod'])
require_readable(mod / 'mod.ff')
for path in mod.glob('*.iwd'):
    require_readable(path)
for root, kind in roots:
    if not root.is_dir() or not os.access(root, os.R_OK | os.X_OK):
        raise RuntimeError('Source ' + kind + ' directory is not readable')
    for directory, folders, files in os.walk(root, onerror=reject_walk_error):
        if not os.access(directory, os.R_OK | os.X_OK):
            raise RuntimeError('Source directory is not readable: ' + directory)
        relative = Path(directory).relative_to(root)
        if kind == 'runtime' and relative.parts == ('mods', 'opencj'):
            folders[:] = [name for name in folders if name not in ('opencj', 'maps')]
        for name in files:
            path = Path(directory) / name
            suffix = path.suffix.lower()
            if kind == 'runtime' and suffix in ('.iwd', '.ff', '.so', '.log'):
                continue
            if kind == 'maps' and suffix not in ('.iwd', '.ff'):
                continue
            if kind in ('iwd', 'ff') and suffix != '.' + kind:
                continue
            require_readable(path)
lock = Path(selected['directory']) / '.setup.lock'
lock_target = lock if lock.exists() else lock.parent
if not os.access(lock_target, os.W_OK):
    raise RuntimeError('Source setup lock is not writable')
bundle = Path(sys.argv[3])
while not bundle.exists():
    bundle = bundle.parent
if not bundle.is_dir() or not os.access(bundle, os.W_OK | os.X_OK):
    raise RuntimeError('Source export directory is not writable')
"""


def detect_source_privileges(instance, settings):
    """Persist one privilege choice before any export; explicit older choices remain valid."""
    migration = settings.get('migration', {})
    if migration.get('ssh', {}).get('read_only_export'):
        return
    if migration.get('transport') != 'ssh' or 'sudo' in migration:
        return
    ssh = migration['ssh']
    choices = (False,) if ssh['user'] == 'root' else (True, False)
    arguments = ['python3', '-B', '-c', ACCESS_PROBE, migration['source_root'],
                 migration['source_instance'], migration['source_bundle'], migration.get('game_source', 'copy')]
    log_path = instance / 'source-access.log'
    for use_sudo in choices:
        remote = ['sudo', '-n', *arguments] if use_sudo else arguments
        command = [*ssh_arguments(migration), ssh['user'] + '@' + ssh['host'], shlex.join(remote)]
        with log_path.open('ab') as log:
            result = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=log,
                                    stderr=subprocess.STDOUT, timeout=180)
        if result.returncode == 255:
            raise RuntimeError('Source SSH connection failed. Verify the selected public key is authorized for '
                               + ssh['user'] + ' on the source and check the address and host fingerprint. '
                               'Details: ' + str(log_path))
        if result.returncode == 0:
            migration['sudo'] = use_sudo
            save_json(instance / 'installation.json', settings)
            method = 'passwordless sudo' if use_sudo else 'the SSH account directly'
            print('Source administration verified using ' + method + '.', flush=True)
            return
    raise RuntimeError('Cannot administer the selected source with passwordless sudo or directly. '
                       'The source account needs Docker access, read access to its configuration/assets/runtime, '
                       'and write access to its setup lock/export directory. Check the source paths too. '
                       'No source service was stopped; details: ' + str(log_path))
