"""Stream standard GnuPG recovery encryption without plaintext staging or saved passwords."""

from contextlib import contextmanager
import os
from pathlib import Path
import selectors
import shutil
import subprocess
import tempfile
import time

CHUNK_BYTES = 64 * 1024
EXPORT_TIMEOUT_SECONDS = 1800
EXPORT_MAX_BYTES = 50 * 1024 ** 3
FREE_RESERVE_BYTES = 2 * 1024 ** 3
# OpenPGP's maximum iterated-and-salted S2K count; also require a strong vault password.
S2K_COUNT = 65011712


def validate_passphrase(passphrase):
    # Even four-byte UTF-8 plus a newline fits in a minimum-size pipe before its reader starts.
    if not 20 <= len(passphrase) <= 512 or any(c in passphrase for c in '\r\n\0'):
        raise ValueError('Use a password-manager-generated password of 20–512 characters, without newlines')


@contextmanager
def gpg_session():
    """Isolate GnuPG state and remove its agents and keyring after every operation."""
    if not shutil.which('gpg') or not shutil.which('gpgconf'):
        raise RuntimeError('Install gnupg first: sudo apt-get install gnupg')
    # GnuPG agent sockets must fit Linux's short Unix-socket path limit, even for deep installs.
    # TemporaryDirectory is owner-only; systemd also isolates /tmp for scheduled jobs.
    with tempfile.TemporaryDirectory(prefix='ocj-gpg-', dir='/tmp') as directory:
        command = ['gpg', '--no-options', '--homedir', directory, '--batch', '--no-tty',
                   '--pinentry-mode', 'loopback', '--no-symkey-cache']
        try:
            yield command
        finally:
            subprocess.run(['gpgconf', '--homedir', directory, '--kill', 'gpg-agent'],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15, check=True)


@contextmanager
def encryption_session(passphrase):
    validate_passphrase(passphrase)
    with gpg_session() as command:
        yield command


@contextmanager
def password_descriptor(passphrase):
    # A pipe avoids exposing the password in argv, environment variables or a file.
    descriptor, writer = os.pipe()
    try:
        with os.fdopen(writer, 'wb') as output:
            output.write(passphrase.encode() + b'\n')
        yield descriptor
    finally:
        os.close(descriptor)


def stop_process(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)


def stream_commands(commands, output, *, password_fd=None, target_directory,
                    byte_limit=EXPORT_MAX_BYTES, timeout=EXPORT_TIMEOUT_SECONDS,
                    reserve_bytes=FREE_RESERVE_BYTES):
    """Bound an owned pipeline, checking every exit code and reaping it on any failure."""
    processes = []
    previous = None
    deadline = time.monotonic() + timeout
    total = 0
    try:
        for index, command in enumerate(commands):
            process = subprocess.Popen(
                command, stdin=previous if previous is not None else subprocess.DEVNULL,
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                pass_fds=(password_fd,) if password_fd is not None and index == len(commands) - 1 else ())
            processes.append(process)
            if previous is not None:
                previous.close()
            previous = process.stdout
        with selectors.DefaultSelector() as selector:
            selector.register(previous, selectors.EVENT_READ)
            while True:
                if time.monotonic() >= deadline:
                    raise RuntimeError('Recovery export exceeded its time budget')
                if not selector.select(timeout=1):
                    continue
                chunk = os.read(previous.fileno(), CHUNK_BYTES)
                if not chunk:
                    break
                total += len(chunk)
                if total > byte_limit:
                    raise RuntimeError('Recovery export exceeded its size limit')
                if output is not None:
                    if shutil.disk_usage(target_directory).free - len(chunk) < reserve_bytes:
                        raise RuntimeError('Recovery export would consume the free-space reserve')
                    output.write(chunk)
        for index, process in enumerate(processes):
            if process.wait(timeout=max(0.1, min(10, deadline - time.monotonic()))) != 0:
                raise RuntimeError('Recovery pipeline failed in ' + Path(commands[index][0]).name +
                                   '; no complete export was published')
        if total == 0:
            raise RuntimeError('Recovery pipeline returned no data')
        if output is not None:
            output.flush()
            os.fsync(output.fileno())
        return total
    finally:
        for process in reversed(processes):
            stop_process(process)
            if process.stdout is not None:
                process.stdout.close()


def encrypt_stream(commands, target, passphrase, gpg):
    with password_descriptor(passphrase) as descriptor:
        encryption = [*gpg, '--passphrase-fd', str(descriptor), '--cipher-algo', 'AES256',
                      '--s2k-mode', '3', '--s2k-digest-algo', 'SHA512', '--s2k-count', str(S2K_COUNT),
                      '--compress-algo', 'none', '--symmetric', '--output', '-']
        with target.open('xb') as output:
            os.chmod(target, 0o600)
            stream_commands([*commands, encryption], output, password_fd=descriptor,
                            target_directory=target.parent)
    verify_encrypted(target, passphrase, gpg)


def verify_encrypted(target, passphrase, gpg):
    """Decrypt the whole stream to discard; a wrong password or damaged trailer must fail."""
    with password_descriptor(passphrase) as descriptor:
        command = [*gpg, '--passphrase-fd', str(descriptor), '--decrypt', str(target)]
        stream_commands([command], None, password_fd=descriptor, target_directory=target.parent)
