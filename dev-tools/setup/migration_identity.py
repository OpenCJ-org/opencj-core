"""Use OpenSSH's own terminal prompts and keep migration identities scoped to the installation."""
from contextlib import contextmanager
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import time

from configuration import ask_yes_no
from operations import save_json, write_private


def loaded_fingerprints():
    status = subprocess.run(['ssh-add', '-l'], capture_output=True, text=True, timeout=10)
    if status.returncode == 1:
        return set()
    if status.returncode != 0:
        return None
    return {fields[1] for line in status.stdout.splitlines() if len(fields := line.split()) >= 2}


@contextmanager
def temporary_agent():
    previous = os.environ.get('SSH_AUTH_SOCK')
    with tempfile.TemporaryDirectory(prefix='opencj-agent-') as directory:
        socket = str(Path(directory) / 'agent')
        # In command mode OpenSSH retires its agent when the child exits. EOF on
        # this private pipe releases the child even if the installer is killed.
        process = subprocess.Popen(['ssh-agent', '-a', socket, '/bin/cat'], stdin=subprocess.PIPE,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            os.environ['SSH_AUTH_SOCK'] = socket
            deadline = time.monotonic() + 5
            while loaded_fingerprints() is None:
                if process.poll() is not None or time.monotonic() >= deadline:
                    raise RuntimeError('The temporary SSH agent did not start')
                time.sleep(0.05)
            yield
        finally:
            if previous is None:
                os.environ.pop('SSH_AUTH_SOCK', None)
            else:
                os.environ['SSH_AUTH_SOCK'] = previous
            process.stdin.close()
            process.wait(timeout=10)


def unlock_key(key):
    print('Unlock the migration key when ssh-add prompts in this terminal. OpenCJ does not read the passphrase.',
          flush=True)
    if subprocess.run(['ssh-add', str(key)]).returncode:
        raise RuntimeError('ssh-add did not unlock the selected key. Rerun install to try again.')


@contextmanager
def use_key(key, *, require_passphrase=False):
    key = Path(key)
    # With an explicit empty passphrase ssh-keygen never asks for input.
    clear = subprocess.run(['ssh-keygen', '-y', '-P', '', '-f', str(key)], capture_output=True, timeout=10)
    if clear.returncode == 0:
        if require_passphrase:
            instruction = 'Protect the dedicated key, then rerun install: ssh-keygen -p -f ' + shlex.quote(str(key))
            print(instruction, file=sys.stderr, flush=True)
            raise ValueError(instruction)
        yield
        return
    identity = subprocess.run(['ssh-keygen', '-lf', str(key)], capture_output=True, text=True, timeout=10)
    fields = identity.stdout.split()
    fingerprints = loaded_fingerprints()
    if fingerprints is not None and identity.returncode == 0 and len(fields) >= 2 and fields[1] in fingerprints:
        yield
        return
    if not sys.stdin.isatty():
        raise RuntimeError('Unlock the selected key with ssh-add and pass SSH_AUTH_SOCK to setup, or rerun interactively')
    if fingerprints is None or identity.returncode or len(fields) < 2:
        with temporary_agent():
            unlock_key(key)
            yield
    else:
        unlock_key(key)
        try:
            yield
        finally:
            subprocess.run(['ssh-add', '-d', str(key)], capture_output=True, timeout=10)


@contextmanager
def for_installation(instance, settings):
    migration = settings.get('migration', {})
    needs_source = (settings['state'] == 'configured' and not migration.get('verified')) or (
        migration.get('intent') == 'cutover' and not migration.get('source_accepted'))
    if migration.get('transport') != 'ssh' or not needs_source:
        yield
        return
    ssh = migration['ssh']
    if ('read_only_export' not in ssh and 'sudo' not in migration and not migration.get('assets_transferred')
            and settings['state'] == 'configured' and sys.stdin.isatty()):
        ssh['read_only_export'] = ask_yes_no(
            'Use a dedicated read-only export key and run the snapshot yourself on the source?', True)
        save_json(instance / 'installation.json', settings)
    if ssh.get('read_only_export'):
        from migration_share import reader_name
        key = instance / 'migration-reader-key'
        ssh['user'] = reader_name(settings['project'])
        ssh['key'] = str(key)
        if not key.is_file():
            if not sys.stdin.isatty() or key.with_suffix('.pub').exists():
                raise RuntimeError('A dedicated key pair is needed. Inspect the migration-reader-key files '
                                   'and run setup interactively.')
            print('Creating this installation’s dedicated migration key. Choose a passphrase at the two '
                  'ssh-keygen prompts and save it in your password manager.', flush=True)
            if subprocess.run(['ssh-keygen', '-t', 'ed25519', '-C', ssh['user'], '-f', str(key)]).returncode:
                raise RuntimeError('Migration key creation was interrupted. Rerun setup to continue.')
        save_json(instance / 'installation.json', settings)
    with use_key(ssh['key'], require_passphrase=ssh.get('read_only_export', False)):
        if ssh.get('read_only_export') and not key.with_suffix('.pub').is_file():
            # ssh-keygen may have written the private half immediately before interruption.
            # It reads any passphrase directly from the controlling terminal.
            result = subprocess.run(['ssh-keygen', '-y', '-f', str(key)], stdout=subprocess.PIPE, text=True)
            if result.returncode:
                raise RuntimeError('Could not recover the public half of the dedicated migration key')
            write_private(key.with_suffix('.pub'), result.stdout)
        yield
