"""Distribution-specific security origins and the scheduled reboot condition."""

import argparse
import os
from pathlib import Path
import platform
import re
import subprocess
import sys

REBOOT_MARKER = Path('/run/reboot-required')
# needrestart's documented batch protocol distinguishes failed detection from no update.
KERNEL_CURRENT = 1
KERNEL_ABI_UPGRADE = 2
KERNEL_VERSION_UPGRADE = 3
CONDITION_FAILED = 255


def host_distribution():
    release = platform.freedesktop_os_release()
    identity = (release.get('ID'), release.get('VERSION_ID'))
    if identity not in (('ubuntu', '24.04'), ('debian', '13')):
        raise RuntimeError('Security updates support Ubuntu 24.04 LTS and Debian 13 only')
    return identity[0]


def security_origins(distribution):
    """Select security repositories without allowing Debian base or third-party updates."""
    if distribution == 'debian':
        return ('Unattended-Upgrade::Origins-Pattern {\n'
                '  "origin=Debian,codename=${distro_codename},label=Debian-Security";\n'
                '  "origin=Debian,codename=${distro_codename}-security,label=Debian-Security";\n'
                '};\n')
    if distribution == 'ubuntu':
        return ('Unattended-Upgrade::Allowed-Origins {\n'
                '  "${distro_id}:${distro_codename}-security";\n'
                '  "${distro_id}ESMApps:${distro_codename}-apps-security";\n'
                '  "${distro_id}ESM:${distro_codename}-infra-security";\n'
                '};\n')
    raise ValueError('Unsupported security update distribution')


def reboot_required():
    """Check the usual marker and, on Debian, pending kernel upgrades without restarting services."""
    distribution = host_distribution()
    if REBOOT_MARKER.exists():
        return True
    if distribution == 'ubuntu':
        return False
    result = subprocess.run(['/usr/sbin/needrestart', '-b', '-k'], check=True,
                            capture_output=True, text=True, timeout=120,
                            env={**os.environ, 'LC_ALL': 'C'})
    states = re.findall(r'^NEEDRESTART-KSTA: ([0-3])$', result.stdout, re.MULTILINE)
    if len(states) != 1 or int(states[0]) == 0:
        raise RuntimeError('needrestart could not determine whether the kernel needs a reboot')
    kernel_state = int(states[0])
    if kernel_state == KERNEL_CURRENT:
        return False
    return kernel_state in (KERNEL_ABI_UPGRADE, KERNEL_VERSION_UPGRADE)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reboot-required', action='store_true', required=True)
    parser.parse_args()
    try:
        return 0 if reboot_required() else 1
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        print('Reboot requirement check failed: ' + str(error), file=sys.stderr)
        # ExecCondition treats 1 as a clean skip, but 255 makes the unit visibly fail.
        return CONDITION_FAILED


if __name__ == '__main__':
    sys.exit(main())
