"""Persist explicitly verified SSH host keys for setup connections and retries."""

import base64
import binascii
from pathlib import Path

from operations import write_private


def validate_host_keys(host, port, contents):
    """Allow known_hosts comments but require Ed25519 key entries for this endpoint."""
    if not isinstance(contents, str):
        raise ValueError('Verified SSH host keys are missing')
    endpoint = host if port == 22 else f'[{host}]:{port}'
    found_key = False
    for line in contents.splitlines():
        line = line.strip()
        # OpenSSH 9.8 and later send ssh-keyscan's banner comments to stdout.
        if not line or line.startswith('#'):
            continue
        fields = line.split()
        if len(fields) != 3 or fields[1] != 'ssh-ed25519':
            raise ValueError('Expected an Ed25519 SSH host key for ' + endpoint)
        if fields[0].lower() != endpoint.lower():
            raise ValueError('Verified SSH host key does not match the selected host and port: ' + endpoint)
        try:
            base64.b64decode(fields[2], validate=True)
        except (ValueError, binascii.Error) as error:
            raise ValueError('Invalid verified SSH host key encoding') from error
        found_key = True
    if not found_key:
        raise ValueError('Verified SSH host keys are missing for ' + endpoint)
    return contents


def prepare_host_keys(path, ssh):
    """Write confirmed trust once; retain explicit known_hosts paths from older plans."""
    if 'verified_host_keys' not in ssh:
        return
    contents = validate_host_keys(ssh['host'], ssh['port'], ssh['verified_host_keys'])
    path = Path(path)
    if path.is_symlink():
        raise ValueError('SSH host-key file is a link; preserved without following it')
    if path.exists():
        if path.read_text() != contents:
            raise ValueError('Stored SSH host key differs from the confirmed key; preserved')
    else:
        write_private(path, contents)
    ssh['known_hosts'] = str(path)
