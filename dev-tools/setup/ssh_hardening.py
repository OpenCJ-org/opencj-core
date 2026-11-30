"""Harden the administrator's SSH access without any risk of locking them out.

Password logins are always switched off. If the administrator has no SSH key yet,
setup explains how to add one and waits until a login with that key has been seen,
so switching passwords off can never lock them out. fail2ban bans addresses that
keep failing. A port change is optional and done in two phases: SSH first listens on
both ports, and the old port closes only after a real login on the new port.

When setup runs as root, it offers a personal administrator account instead: the
account is created, its password is typed into `passwd` (setup never sees it), it
gets an SSH key, and root login is switched off only after a key login and a
successful `sudo` by that account have both been seen.
"""

from datetime import datetime
import os
from pathlib import Path
import pwd
import re
import subprocess
import sys

import terminal_ui as ui
from configuration import ask, ask_int, ask_port, ask_yes_no, prompt
from operations import run, write_private
import sshd

# How far back a key login in the journal counts as proof that the key works.
KEY_LOGIN_LOOKBACK = '-30d'

MARKER = '# Managed by OpenCJ setup\n'
SSHD_DROP_IN = Path('/etc/ssh/sshd_config.d/00-opencj-hardening.conf')
SSHD_PORT_DROP_IN = Path('/etc/ssh/sshd_config.d/01-opencj-port.conf')
SOCKET_DROP_IN = Path('/etc/systemd/system/ssh.socket.d/opencj-port.conf')
FAIL2BAN_JAIL = Path('/etc/fail2ban/jail.d/opencj-sshd.conf')
IDLE_SHELL_PROFILE = Path('/etc/profile.d/opencj-ssh-idle.sh')
DEFAULT_IDLE_MINUTES = 60
MAX_IDLE_MINUTES = 24 * 60
# Ports below 1024 are often used by other services; above 49151 are ephemeral client ports.
MIN_SSH_PORT = 1024
MAX_SSH_PORT = 49151
ADMIN_NAME_PATTERN = r'[a-z][a-z0-9_-]{0,31}'
# Accounts below this ID belong to the system and services.
FIRST_PERSONAL_UID = 1000
PASSWORD_ATTEMPTS = 3


def administrator():
    """The account that ran sudo (root when setup runs as root); it must keep SSH access."""
    return pwd.getpwnam(os.environ.get('SUDO_USER') or 'root')


def has_authorized_key(account):
    keys = Path(account.pw_dir) / '.ssh/authorized_keys'
    if not keys.is_file():
        return False
    return any(re.match(r'\s*(ssh-|ecdsa-|sk-)', line) for line in keys.read_text(errors='replace').splitlines())


def current_ssh_ports():
    from firewall import ssh_ports
    return ssh_ports()


def key_login_seen(account, since):
    """True when the journal shows a login with an SSH key for this account since `since`."""
    result = subprocess.run(['journalctl', '--since', since, '--no-pager', '-o', 'cat',
                             '-t', 'sshd', '-t', 'sshd-session'],
                            capture_output=True, text=True, timeout=60)
    marker = 'Accepted publickey for ' + account.pw_name + ' '
    return any(line.startswith(marker) for line in result.stdout.splitlines())


def ssh_example_host(plan=None):
    from dns_guide import public_addresses
    addresses = public_addresses(plan)
    hosts = addresses['A'] or addresses['AAAA']
    return hosts[0] if hosts else 'SERVER_HOST'


def client_login_example(port, target):
    return f'ssh -i "$HOME/.ssh/id_ed25519" -p {port} {target}'


def key_instructions(account):
    port = current_ssh_ports()[0]
    target = account.pw_name + '@' + ssh_example_host()
    keys = Path(account.pw_dir) / '.ssh/authorized_keys'
    return ('\nSetup switches SSH password logins off: they are the main target of attacks. First add your'
            ' SSH key for ' + account.pw_name + ' (it goes into ' + str(keys) + '):\n'
            '  1. On your own computer, create a key if you have none:\n'
            '       ssh-keygen -t ed25519\n'
            '  2. On your computer, use your chosen key filename in these examples. SERVER_HOST means the host you use for SSH:\n'
            '       Linux or macOS:  ssh-copy-id -i "$HOME/.ssh/id_ed25519.pub" -p ' + str(port) + ' ' + target + '\n'
            '       Windows PowerShell:\n'
            '         Get-Content -LiteralPath "$env:USERPROFILE\\.ssh\\id_ed25519.pub" | ' + client_login_example(port, target)
            + ' "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600'
            ' ~/.ssh/authorized_keys"\n'
            '  3. Keep THIS session open. In a NEW terminal, log in with the matching private key (without .pub):\n'
            '       ' + client_login_example(port, target) + '\n'
            '     Your SSH client can prompt for the private key passphrase on your computer.\n'
            '     To unlock once on your computer, use ssh-add "$HOME/.ssh/id_ed25519" with your chosen key.\n'
            '     Agent startup for Linux, macOS and PowerShell is in docs/setup/server.md.\n'
            '     The login must succeed without asking for the server account password.')


def wait_for_key_login(account):
    """Return only once a login with an SSH key for this account has been seen.

    A key that is merely present could still be wrong (other key, bad file
    permissions); only a real key login proves passwords can go.
    """
    if has_authorized_key(account) and key_login_seen(account, KEY_LOGIN_LOOKBACK):
        print('A login with your SSH key for ' + account.pw_name + ' was seen; password logins will be switched'
              ' off.', flush=True)
        return
    if not sys.stdin.isatty():
        raise RuntimeError('No SSH key login for ' + account.pw_name + ' has been seen, so passwords cannot be'
                           ' switched off safely.' + key_instructions(account))
    started = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
    print(key_instructions(account), flush=True)
    while True:
        prompt('Press Enter here once that key login works')
        if not has_authorized_key(account):
            print('No key is in ' + str(Path(account.pw_dir) / '.ssh/authorized_keys') + ' yet. Repeat step 2.',
                  flush=True)
            continue
        if key_login_seen(account, started):
            print('Key login seen. Password logins will be switched off.', flush=True)
            return
        print('The key is there, but no login with it was seen since ' + started + '. Do step 3; if it still asks'
              ' for a password, check that ~/.ssh is 700 and authorized_keys is 600, owned by '
              + account.pw_name + '.', flush=True)


def validate_admin_name(name):
    if not re.fullmatch(ADMIN_NAME_PATTERN, name) or name == 'root':
        raise ValueError('use lowercase letters, digits, - and _, starting with a letter (not root)')
    try:
        entry = pwd.getpwnam(name)
    except KeyError:
        return name
    if entry.pw_uid < FIRST_PERSONAL_UID:
        raise ValueError(name + ' is a system account; choose another name')
    return name


def sudo_seen(name, since):
    """True when the journal shows this account running a command with sudo (password accepted) since `since`."""
    result = subprocess.run(['journalctl', '--since', since, '--no-pager', '-o', 'cat', '-t', 'sudo'],
                            capture_output=True, text=True, timeout=60)
    return any(sudo_success(line, name) for line in result.stdout.splitlines())


def sudo_success(line, name):
    """A sudo journal line for a command that ran: 'NAME : TTY=... ; COMMAND=...'.

    Refusals put their reason right after the name ('NAME : a password is required ;',
    '3 incorrect password attempts', 'user NOT in sudoers'), so they never match.
    """
    return bool(re.match(r'\s*' + re.escape(name) + r' : (TTY|PWD)=', line)) and 'COMMAND=' in line


def set_password(name):
    """passwd reads the password itself (hidden, typed twice); setup never sees or stores it."""
    for attempt in range(PASSWORD_ATTEMPTS):
        print('Choose a password for ' + name + ' (needed for sudo, never for SSH logins):', flush=True)
        if subprocess.run(['passwd', name], timeout=600).returncode == 0:
            return
    raise RuntimeError('No password was set for ' + name + '; nothing else was changed. Run setup again.')


def copy_root_keys(account):
    """Give the new account root's SSH keys, owned by the account, with the permissions sshd requires."""
    source = Path('/root/.ssh/authorized_keys')
    directory = Path(account.pw_dir) / '.ssh'
    directory.mkdir(mode=0o700, exist_ok=True)
    target = directory / 'authorized_keys'
    existing = target.read_text() if target.exists() else ''
    lines = existing.splitlines() + [line for line in source.read_text().splitlines()
                                     if line.strip() and line not in existing.splitlines()]
    write_private(target, '\n'.join(lines) + '\n', owner=(account.pw_uid, account.pw_gid))
    os.chown(directory, account.pw_uid, account.pw_gid)
    directory.chmod(0o700)
    target.chmod(0o600)


def create_admin_account():
    """Create (or reuse) the personal administrator: sudo group, password, SSH key; proven by real logins."""
    name = ask('Name of your personal administrator account', parse=validate_admin_name)
    try:
        account = pwd.getpwnam(name)
    except KeyError:
        run(['adduser', '--disabled-password', '--comment', '', name])
        account = pwd.getpwnam(name)
        set_password(name)
    else:
        status = run(['passwd', '--status', name]).split()
        if len(status) < 2 or status[1] != 'P':
            set_password(name)
    run(['usermod', '--append', '--groups', 'sudo', name])
    if has_authorized_key(pwd.getpwnam('root')) and ask_yes_no('Authorize root\'s existing SSH PUBLIC login key(s) for ' + name + ' too?', True):
        copy_root_keys(account)
    started = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
    wait_for_key_login(account)
    port = current_ssh_ports()[0]
    print('\nNow prove that ' + name + ' can administer this server. In a terminal logged in as ' + name
          + ' (' + client_login_example(port, name + '@SERVER_HOST') + '), run:\n  sudo true\nand type ' + name
          + '\'s password.', flush=True)
    while True:
        prompt('Press Enter here once sudo worked')
        if sudo_seen(name, started):
            print('sudo works for ' + name + '. Root login will be switched off; from now on log in as ' + name
                  + ' and use sudo (sudo opencj ...).', flush=True)
            return name
        print('No successful sudo by ' + name + ' was seen yet. Log in again if you were logged in before the'
              ' account joined the sudo group, then run sudo true.', flush=True)


def collect_ssh_hardening():
    print('\nSSH access: key-only login and fail2ban stop password guessing; a different port mainly'
          ' reduces log noise from scanners.', flush=True)
    result = {'key_only': True}
    account = administrator()
    if account.pw_name == 'root' and sys.stdin.isatty():
        print('You are logged in as root. A personal administrator account that uses sudo is safer: a stolen'
              ' key alone is not enough for root, and every command is logged under your name.', flush=True)
        if ask_yes_no('Create a personal administrator account and switch root login off?', True):
            result['admin_account'] = create_admin_account()
            result['root_login'] = False
    if 'admin_account' not in result:
        wait_for_key_login(account)
    if account.pw_name != 'root' and ask_yes_no(
            'Switch root SSH login off and keep using ' + account.pw_name + ' with sudo?', False):
        # Record the existing administrator too: apply_key_only rechecks key login and sudo
        # before changing sshd, including after an interrupted installation is resumed.
        problem = admin_ready(account.pw_name)
        if problem:
            raise RuntimeError('Root login stays on: ' + problem + '. Log in with your SSH key, '
                               'run sudo true, then rerun setup.')
        result['admin_account'] = account.pw_name
        result['root_login'] = False
    result['idle_minutes'] = ask_int(
        'Log out idle SSH Bash prompts after this many minutes (0 disables; running commands continue)',
        DEFAULT_IDLE_MINUTES, 0, MAX_IDLE_MINUTES)
    result['fail2ban'] = ask_yes_no('Ban addresses that keep failing to log in (fail2ban)?', True)
    ports = current_ssh_ports()
    if ask_yes_no('Move SSH from port ' + '/'.join(map(str, ports)) + ' to another port?', False):
        result['new_port'] = ask_port('New SSH port (' + str(MIN_SSH_PORT) + '-' + str(MAX_SSH_PORT) + ')', 2222)
        if not MIN_SSH_PORT <= result['new_port'] <= MAX_SSH_PORT:
            raise ValueError('Use an SSH port from ' + str(MIN_SSH_PORT) + ' to ' + str(MAX_SSH_PORT))
    return result


def validate_ssh_hardening(hardening):
    """Check an unattended plan's SSH choices before anything changes."""
    if not isinstance(hardening, dict):
        raise ValueError('ssh_hardening must be an object')
    if not hardening:
        return {}
    result = dict(hardening)
    result.setdefault('key_only', True)
    result.setdefault('fail2ban', False)
    for field in ('key_only', 'fail2ban'):
        if type(result[field]) is not bool:
            raise ValueError('ssh_hardening.' + field + ' must be a Boolean')
    if not result['key_only']:
        raise ValueError('ssh_hardening.key_only must be true: password logins are not left enabled')
    result.setdefault('idle_minutes', DEFAULT_IDLE_MINUTES)
    if type(result['idle_minutes']) is not int or not 0 <= result['idle_minutes'] <= MAX_IDLE_MINUTES:
        raise ValueError('ssh_hardening.idle_minutes must be 0-' + str(MAX_IDLE_MINUTES))
    result.setdefault('root_login', True)
    if type(result['root_login']) is not bool:
        raise ValueError('ssh_hardening.root_login must be a Boolean')
    if not result['root_login']:
        if not isinstance(result.get('admin_account'), str):
            raise ValueError('Switching root login off needs ssh_hardening.admin_account, the personal'
                             ' administrator who keeps access')
        validate_admin_name(result['admin_account'])
    if 'new_port' in result:
        port = result['new_port']
        if type(port) is not int or not MIN_SSH_PORT <= port <= MAX_SSH_PORT:
            raise ValueError('ssh_hardening.new_port must be ' + str(MIN_SSH_PORT) + '-' + str(MAX_SSH_PORT))
    return result


def managed(path, contents):
    if path.exists() and not path.read_text().startswith(MARKER):
        raise RuntimeError('Existing configuration preserved: ' + str(path))
    path.parent.mkdir(parents=True, exist_ok=True)
    write_private(path, MARKER + contents)
    path.chmod(0o644)


def socket_activated():
    """Ubuntu 24.04 starts sshd through ssh.socket; its ports are set there, not in sshd_config."""
    result = subprocess.run(['systemctl', 'is-enabled', 'ssh.socket'], capture_output=True, text=True, timeout=30)
    return result.stdout.strip() == 'enabled'


def socket_listen_lines(ports):
    """IPv4 and IPv6 sockets for every port, like Ubuntu's own ssh.socket.

    Ubuntu's unit sets BindIPv6Only=ipv6-only, so a bare `ListenStream=22` would
    listen on IPv6 only and silently lock out every IPv4 client.
    """
    lines = '[Socket]\nListenStream=\nBindIPv6Only=ipv6-only\n'
    for port in ports:
        lines += 'ListenStream=0.0.0.0:' + str(port) + '\nListenStream=[::]:' + str(port) + '\n'
    return lines


def apply_listen_configuration():
    if socket_activated():
        run(['systemctl', 'daemon-reload'])
        run(['systemctl', 'restart', 'ssh.socket'])
    else:
        sshd.reload()


def listen_on(ports):
    """Make SSH listen on exactly these ports, then prove it with real connections.

    Existing sessions are not interrupted. If SSH does not answer on every port over
    IPv4 and IPv6 afterwards, the previous configuration is restored at once.
    """
    drop_ins = [SSHD_PORT_DROP_IN, SOCKET_DROP_IN]
    previous = {path: (path.read_text() if path.exists() else None) for path in drop_ins}
    try:
        managed(SSHD_PORT_DROP_IN, ''.join('Port ' + str(port) + '\n' for port in ports))
        sshd.sshd('-t')
        if socket_activated():
            managed(SOCKET_DROP_IN, socket_listen_lines(ports))
        apply_listen_configuration()
        if current_ssh_ports() != sorted(ports):
            raise RuntimeError('Another SSH setting (for example a Port line in /etc/ssh/sshd_config) keeps'
                               ' other ports')
        for port in ports:
            if not sshd.answers_on(port):
                raise RuntimeError('SSH does not answer on port ' + str(port) + ' over IPv4 and IPv6')
    except Exception:
        for path, contents in previous.items():
            if contents is None:
                path.unlink(missing_ok=True)
            else:
                write_private(path, contents)
                path.chmod(0o644)
        apply_listen_configuration()
        raise


def listening_ssh_ports():
    output = run(['ss', '-Hltn'])
    return {int(match.group(1)) for match in re.finditer(r'[:\]](\d+)\s', output)}


def established_on(port):
    """True when some client is logged in through this port right now."""
    output = run(['ss', '-Htn', 'state', 'established', '( sport = :' + str(port) + ' )'])
    return bool(output.strip())


def admin_ready(name):
    """The personal administrator can log in with a key and use sudo; checked before root is locked out."""
    try:
        account = pwd.getpwnam(name)
    except KeyError:
        return 'the account ' + name + ' does not exist'
    if 'sudo' not in run(['id', '-nG', name]).split():
        return name + ' is not in the sudo group'
    if not has_authorized_key(account) or not key_login_seen(account, KEY_LOGIN_LOOKBACK):
        return 'no SSH key login by ' + name + ' was seen'
    if not sudo_seen(name, KEY_LOGIN_LOOKBACK):
        return 'no successful sudo by ' + name + ' was seen'
    return ''


def ssh_account(hardening):
    """The account that must keep SSH access: the personal administrator when there is one."""
    if hardening.get('admin_account'):
        return pwd.getpwnam(hardening['admin_account'])
    return administrator()


def apply_key_only(hardening):
    """Switch password logins (and, when chosen, root login) off; refuses while the administrator could be locked out."""
    if not hardening.get('key_only'):
        return
    account = ssh_account(hardening)
    if not account or not has_authorized_key(account):
        raise RuntimeError('No authorized SSH key found for ' + (account.pw_name if account else 'the administrator')
                           + '. Add one (sudo opencj install explains how) and run setup again; nothing was changed.')
    root_login = 'prohibit-password'
    if not hardening.get('root_login', True):
        problem = admin_ready(hardening['admin_account'])
        if problem:
            raise RuntimeError('Root login stays on: ' + problem + '. Log in as ' + hardening['admin_account']
                               + ' with your key, run sudo true, then run setup again.')
        root_login = 'no'
    # 00- sorts first: sshd uses the first value it reads for each option.
    managed(SSHD_DROP_IN, 'PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin '
            + root_login + '\n')
    sshd.sshd('-t')
    sshd.reload()


def configure_idle_shell(hardening):
    """Limit unattended SSH login prompts, without exporting a timer into foreground scripts."""
    minutes = hardening.get('idle_minutes', DEFAULT_IDLE_MINUTES)
    if minutes == 0:
        if IDLE_SHELL_PROFILE.exists():
            if not IDLE_SHELL_PROFILE.read_text().startswith(MARKER):
                raise RuntimeError('Existing configuration preserved: ' + str(IDLE_SHELL_PROFILE))
            IDLE_SHELL_PROFILE.unlink()
        return
    managed(IDLE_SHELL_PROFILE, idle_shell_profile(minutes * 60))


def idle_shell_profile(seconds):
    """Bash login profile text; seconds also permits short real-shell regression checks."""
    return (
        '# Bash applies TMOUT while waiting at its prompt, not while a foreground command runs.\n'
        '# Keep it out of child environments: exported TMOUT also changes shell-script read timeouts.\n'
        'if [ -n "${BASH_VERSION:-}" ] && [ -n "${SSH_CONNECTION:-}" ]; then\n'
        '    case "$-" in\n'
        '        *i*)\n'
        '            TMOUT=' + str(seconds) + '\n'
        '            readonly TMOUT\n'
        '            export -n TMOUT\n'
        '            ;;\n'
        '    esac\n'
        'fi\n'
    )


def apply_fail2ban(enabled, ports):
    if not enabled:
        return
    run(['apt-get', 'install', '-y', 'fail2ban'], timeout=900)
    managed(FAIL2BAN_JAIL, '[sshd]\nenabled = true\nport = ' + ','.join(map(str, ports)) + '\n'
            'backend = systemd\nmaxretry = 5\nfindtime = 10m\nbantime = 1h\n')
    run(['systemctl', 'enable', 'fail2ban'])
    run(['systemctl', 'restart', 'fail2ban'])


def move_port(plan, new_port, open_firewall):
    """Two-phase move: listen on both ports, verify a real login on the new one, then close the old."""
    old_ports = [port for port in current_ssh_ports() if port != new_port]
    hardening = plan['ssh_hardening']
    if hardening.get('port_moved'):
        return
    # Open the firewall for the new port before SSH starts using it.
    hardening['ports'] = sorted({*old_ports, new_port})
    open_firewall(extra_ssh_ports=[new_port])
    listen_on(hardening['ports'])
    if new_port not in listening_ssh_ports():
        raise RuntimeError('SSH does not listen on port ' + str(new_port) + '; the old port stays open')
    host = ssh_example_host(plan)
    if host == 'SERVER_HOST':
        print('Replace SERVER_HOST in the example with the hostname or IP you already use for SSH.', flush=True)
    account = ssh_account(hardening)
    user = account.pw_name if account else 'root'
    command = client_login_example(new_port, user + '@' + host)
    ui.heading('Test the new SSH port', context='YOUR COMPUTER')
    ui.note('Keep this session open. In a new terminal, use your own private-key path and stay logged in.')
    ui.command(command)
    prompt('Press Enter here once that new login works')
    if not established_on(new_port):
        print('No login on port ' + str(new_port) + ' was seen. SSH keeps listening on both ports '
              + '/'.join(map(str, hardening['ports'])) + '; rerun setup to try again.', flush=True)
        return
    listen_on([new_port])
    hardening['ports'] = [new_port]
    hardening['port_moved'] = True
    open_firewall(extra_ssh_ports=[])
    ui.subheading(f'SSH is ready on port {new_port}')
    ui.command(command)


def apply_ssh_hardening(plan, open_firewall):
    """Apply the chosen hardening; open_firewall re-applies firewall rules for the current SSH ports."""
    hardening = plan.get('ssh_hardening', {})
    if not hardening:
        return
    apply_key_only(hardening)
    configure_idle_shell(hardening)
    if hardening.get('new_port'):
        move_port(plan, hardening['new_port'], open_firewall)
    apply_fail2ban(hardening.get('fail2ban', False), current_ssh_ports() + hardening.get('ports', []))
