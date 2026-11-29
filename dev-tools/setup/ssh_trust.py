"""Persist explicitly verified SSH host keys for setup connections and retries."""

import base64
import binascii
from pathlib import Path

from operations import write_private


def validate_host_keys(ssh):
    """Accept ssh-keyscan's Ed25519 entries for exactly the selected host and port."""
    contents = ssh.get('verified_host_keys')
    if not isinstance(contents, str) or not contents.strip():
        raise ValueError('Verified SSH host keys are missing')
    endpoint = ssh['host']
    if ssh['port'] != 22:
        endpoint = '[' + endpoint + ']:' + str(ssh['port'])
    for line in contents.splitlines():
        if not line.strip():
            continue
        fields = line.split()
        if len(fields) != 3 or fields[0] != endpoint or fields[1] != 'ssh-ed25519':
            raise ValueError('Verified SSH host key does not match the selected host and port')
        try:
            base64.b64decode(fields[2], validate=True)
        except (ValueError, binascii.Error) as error:
            raise ValueError('Invalid verified SSH host key encoding') from error
    return contents


def prepare_host_keys(path, ssh):
    """Write confirmed trust once; retain explicit known_hosts paths from older plans."""
    if 'verified_host_keys' not in ssh:
        return
    contents = validate_host_keys(ssh)
    path = Path(path)
    if path.is_symlink():
        raise ValueError('SSH host-key file is a link; preserved without following it')
    if path.exists():
        if path.read_text() != contents:
            raise ValueError('Stored SSH host key differs from the confirmed key; preserved')
    else:
        write_private(path, contents)
    ssh['known_hosts'] = str(path)
