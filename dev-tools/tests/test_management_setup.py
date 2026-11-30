"""SSH hardening, settings changes and switched-off features: paths that must never lock out an operator."""

from pathlib import Path
import sys
import os
import subprocess
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'setup'))
import host_plan
import manage
import ssh_hardening


class PortMoveTests(unittest.TestCase):
    """The old SSH port may close only after a real login on the new port was seen."""

    def run_move(self, *, login_seen, ipv4=(), ipv6=()):
        plan = {'ssh_hardening': {'new_port': 2222}}
        listened = []
        firewall_calls = []
        ports = {'value': [22]}

        def listen_on(new_ports):
            listened.append(list(new_ports))
            ports['value'] = list(new_ports)

        with patch.object(ssh_hardening, 'current_ssh_ports', lambda: ports['value']), \
                patch.object(ssh_hardening, 'listen_on', listen_on), \
                patch.object(ssh_hardening, 'listening_ssh_ports', lambda: set(ports['value'])), \
                patch.object(ssh_hardening, 'established_on', lambda port: login_seen), \
                patch.object(ssh_hardening, 'prompt', return_value='') as confirmation, \
                patch.object(ssh_hardening, 'administrator', lambda: None), \
                patch('dns_guide.public_addresses', return_value={'A': ipv4, 'AAAA': ipv6}), \
                patch('builtins.print') as output:
            ssh_hardening.move_port(plan, 2222,
                                    lambda extra_ssh_ports=(): firewall_calls.append(list(extra_ssh_ports)))
        confirmation.assert_called_once_with('Press Enter here once that new login works')
        return plan['ssh_hardening'], listened, firewall_calls, output

    def test_old_port_stays_open_without_a_verified_login(self):
        hardening, listened, firewall_calls, _ = self.run_move(login_seen=False)
        self.assertEqual(listened, [[22, 2222]], 'SSH must keep listening on the old port')
        self.assertEqual(hardening['ports'], [22, 2222])
        self.assertFalse(hardening.get('port_moved'))
        self.assertEqual(firewall_calls, [[2222]], 'The new port must be opened before SSH uses it')

    def test_old_port_closes_after_a_verified_login(self):
        hardening, listened, firewall_calls, _ = self.run_move(login_seen=True)
        self.assertEqual(listened, [[22, 2222], [2222]])
        self.assertTrue(hardening['port_moved'])
        self.assertEqual(firewall_calls[0], [2222], 'The new port opens first')

    def test_login_example_uses_a_known_ip_or_explains_the_placeholder(self):
        for ipv4, ipv6, expected in ((['192.0.2.10'], ['2001:db8::10'], '192.0.2.10'),
                                     ([], ['2001:db8::10'], '2001:db8::10'),
                                     ([], [], 'SERVER_HOST')):
            with self.subTest(host=expected):
                _, _, _, output = self.run_move(login_seen=False, ipv4=ipv4, ipv6=ipv6)
                messages = ' '.join(call.args[0] for call in output.call_args_list)
                self.assertIn(f'ssh -i "$HOME/.ssh/id_ed25519" -p 2222 root@{expected}', messages)
                if expected == 'SERVER_HOST':
                    self.assertIn('hostname or IP you already use for SSH', messages)

    def test_finished_move_is_not_repeated(self):
        plan = {'ssh_hardening': {'new_port': 2222, 'port_moved': True}}
        with patch.object(ssh_hardening, 'listen_on') as listen_on, \
                patch.object(ssh_hardening, 'current_ssh_ports', lambda: [2222]):
            ssh_hardening.move_port(plan, 2222, lambda extra_ssh_ports=(): None)
        listen_on.assert_not_called()

    def test_key_only_needs_an_installed_key(self):
        with patch.object(ssh_hardening, 'administrator', lambda: None), \
                patch.object(ssh_hardening, 'managed') as managed:
            with self.assertRaisesRegex(RuntimeError, 'nothing was changed'):
                ssh_hardening.apply_key_only({'key_only': True})
        managed.assert_not_called()


class KeyLoginTests(unittest.TestCase):
    """Password logins go only after a real login with the administrator's key was seen."""
    account = type('Account', (), {'pw_name': 'admin', 'pw_dir': '/home/admin'})()

    def wait(self, *, key_present, logins, interactive=True, answers=3):
        presses = iter([''] * answers)
        printed = []
        with patch.object(ssh_hardening, 'has_authorized_key', lambda account: key_present()), \
                patch.object(ssh_hardening, 'key_login_seen', lambda account, since: logins()), \
                patch.object(ssh_hardening, 'key_instructions', lambda account: 'how to add a key'), \
                patch.object(ssh_hardening.sys.stdin, 'isatty', lambda: interactive), \
                patch.object(ssh_hardening, 'prompt', lambda label, default='': next(presses)), \
                patch('builtins.print', lambda *parts, **options: printed.append(' '.join(map(str, parts)))):
            ssh_hardening.wait_for_key_login(self.account)
        return printed

    def test_key_copy_examples_name_one_public_key_file(self):
        with patch.object(ssh_hardening, 'current_ssh_ports', return_value=[2222]), \
                patch('dns_guide.public_addresses', return_value={'A': ['192.0.2.10']}):
            hints = ssh_hardening.key_instructions(self.account)
        self.assertIn('ssh-copy-id -i "$HOME/.ssh/id_ed25519.pub" -p 2222 admin@192.0.2.10', hints)
        self.assertIn('ssh -i "$HOME/.ssh/id_ed25519" -p 2222 admin@192.0.2.10', hints)
        self.assertIn(r'Get-Content -LiteralPath "$env:USERPROFILE\.ssh\id_ed25519.pub" | ssh ', hints)

    def test_earlier_key_login_needs_no_waiting(self):
        printed = self.wait(key_present=lambda: True, logins=lambda: True, answers=0)
        self.assertIn('was seen', printed[0])

    def test_waits_until_the_key_is_added_and_used(self):
        state = {'checks': 0}

        def logins():
            state['checks'] += 1
            # Not seen before the instructions, nor after the first Enter; seen after the second.
            return state['checks'] >= 3
        printed = self.wait(key_present=lambda: True, logins=logins)
        self.assertIn('how to add a key', printed)
        self.assertTrue(any('no login with it was seen' in line for line in printed))
        self.assertIn('Key login seen. Password logins will be switched off.', printed)

    def test_unattended_run_without_key_login_stops(self):
        with self.assertRaisesRegex(RuntimeError, 'cannot be switched off safely'):
            self.wait(key_present=lambda: False, logins=lambda: False, interactive=False)

    def test_plan_cannot_keep_passwords(self):
        with self.assertRaisesRegex(ValueError, 'key_only must be true'):
            ssh_hardening.validate_ssh_hardening({'key_only': False})
        self.assertTrue(ssh_hardening.validate_ssh_hardening({'fail2ban': True})['key_only'])


class AdminAccountTests(unittest.TestCase):
    """Root login goes off only after the personal administrator logged in with a key and used sudo."""

    def test_sudo_success_is_recognised_and_refusals_are_not(self):
        ok = 'rick : TTY=pts/1 ; PWD=/home/rick ; USER=root ; COMMAND=/usr/bin/true'
        self.assertTrue(ssh_hardening.sudo_success(ok, 'rick'))
        for line in ('rick : 3 incorrect password attempts ; TTY=pts/1 ; USER=root ; COMMAND=/usr/bin/true',
                     'rick : user NOT in sudoers ; TTY=pts/1 ; USER=root ; COMMAND=/usr/bin/true',
                     'ricky : TTY=pts/1 ; USER=root ; COMMAND=/usr/bin/true',
                     'rick : a password is required ; PWD=/home/rick ; USER=root ; COMMAND=/usr/bin/true',
                     'pam_unix(sudo:session): session opened for user root by rick(uid=1000)'):
            with self.subTest(line=line):
                self.assertFalse(ssh_hardening.sudo_success(line, 'rick'))

    def test_names_are_checked(self):
        for name in ('root', 'Rick', '1admin', 'a b', 'daemon'):
            with self.subTest(name=name), self.assertRaises(ValueError):
                ssh_hardening.validate_admin_name(name)
        self.assertEqual(ssh_hardening.validate_admin_name('opencj-admin'), 'opencj-admin')

    def test_plan_switching_root_off_needs_an_administrator(self):
        with self.assertRaisesRegex(ValueError, 'admin_account'):
            ssh_hardening.validate_ssh_hardening({'root_login': False})
        self.assertTrue(ssh_hardening.validate_ssh_hardening({'fail2ban': True})['root_login'])

    def drop_in(self, problem):
        account = type('Account', (), {'pw_name': 'rick', 'pw_dir': '/home/rick'})()
        written = []
        with patch.object(ssh_hardening, 'ssh_account', lambda hardening: account), \
                patch.object(ssh_hardening, 'has_authorized_key', lambda account: True), \
                patch.object(ssh_hardening, 'admin_ready', lambda name: problem), \
                patch.object(ssh_hardening, 'managed', lambda path, contents: written.append(contents)), \
                patch.object(ssh_hardening.sshd, 'sshd'), patch.object(ssh_hardening.sshd, 'reload'):
            ssh_hardening.apply_key_only({'key_only': True, 'root_login': False, 'admin_account': 'rick'})
        return written

    def test_root_login_goes_off_only_when_the_administrator_is_proven(self):
        self.assertIn('PermitRootLogin no\n', self.drop_in('')[0])
        with self.assertRaisesRegex(RuntimeError, 'Root login stays on: no successful sudo'):
            self.drop_in('no successful sudo by rick was seen')


class SudoAdministratorWizardTests(unittest.TestCase):
    account = type('Account', (), {'pw_name': 'operator', 'pw_dir': '/home/operator'})()

    def collect(self, answers, problem=''):
        with patch.object(ssh_hardening, 'administrator', return_value=self.account), \
                patch.object(ssh_hardening, 'wait_for_key_login') as key_login, \
                patch.object(ssh_hardening, 'admin_ready', return_value=problem), \
                patch.object(ssh_hardening, 'create_admin_account') as create, \
                patch.object(ssh_hardening, 'ask_yes_no', side_effect=answers) as questions, \
                patch.object(ssh_hardening, 'ask_int', return_value=60), \
                patch.object(ssh_hardening, 'current_ssh_ports', return_value=[22]), \
                patch('builtins.print'):
            result = ssh_hardening.collect_ssh_hardening()
        key_login.assert_called_once_with(self.account)
        create.assert_not_called()
        self.assertFalse(questions.call_args_list[0].args[1], 'Sudo-user root hardening defaults off')
        return result

    def test_existing_sudo_administrator_can_disable_root_login(self):
        result = self.collect([True, True, False])
        self.assertEqual(result, {'key_only': True, 'admin_account': 'operator',
                                  'root_login': False, 'fail2ban': True, 'idle_minutes': 60})
        self.assertEqual(ssh_hardening.validate_ssh_hardening(result), result)

    def test_operator_can_keep_root_key_login(self):
        result = self.collect([False, True, False])
        self.assertNotIn('admin_account', result)
        self.assertTrue(ssh_hardening.validate_ssh_hardening(result)['root_login'])

    def test_missing_sudo_or_key_login_proof_does_not_disable_root(self):
        for problem in ('no successful sudo by operator was seen', 'no SSH key login by operator was seen'):
            with self.subTest(problem=problem), self.assertRaisesRegex(RuntimeError, 'Root login stays on'):
                self.collect([True], problem=problem)

    def test_direct_root_invocation_keeps_default_on(self):
        root = type('Account', (), {'pw_name': 'root'})()
        with patch.object(ssh_hardening, 'administrator', return_value=root), \
                patch.object(ssh_hardening.sys.stdin, 'isatty', return_value=True), \
                patch.object(ssh_hardening, 'create_admin_account', return_value='operator') as create, \
                patch.object(ssh_hardening, 'ask_yes_no', side_effect=[True, False, False]) as questions, \
                patch.object(ssh_hardening, 'ask_int', return_value=60), \
                patch.object(ssh_hardening, 'current_ssh_ports', return_value=[22]), \
                patch('builtins.print'):
            policy = ssh_hardening.collect_ssh_hardening()
        self.assertTrue(questions.call_args_list[0].args[1], 'Direct-root hardening defaults on')
        self.assertFalse(policy['root_login'])
        self.assertEqual(policy['admin_account'], 'operator')
        create.assert_called_once()

    def test_administrator_is_taken_from_sudo_environment(self):
        with patch.dict(ssh_hardening.os.environ, {'SUDO_USER': 'operator'}), \
                patch.object(ssh_hardening.pwd, 'getpwnam', return_value=self.account) as lookup:
            self.assertEqual(ssh_hardening.administrator(), self.account)
        lookup.assert_called_once_with('operator')


class IdleShellTests(unittest.TestCase):
    def test_defaults_validation_and_disable(self):
        self.assertEqual(ssh_hardening.validate_ssh_hardening({'key_only': True})['idle_minutes'], 60)
        self.assertEqual(ssh_hardening.validate_ssh_hardening({'idle_minutes': 0})['idle_minutes'], 0)
        for value in (-1, 1441, True, '60', 0.5):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, 'idle_minutes'):
                ssh_hardening.validate_ssh_hardening({'idle_minutes': value})

    def test_profile_is_limited_to_interactive_ssh_and_does_not_reach_scripts(self):
        with tempfile.TemporaryDirectory() as directory:
            profile = Path(directory) / 'idle.sh'
            with patch.object(ssh_hardening, 'IDLE_SHELL_PROFILE', profile):
                ssh_hardening.configure_idle_shell({'idle_minutes': 60})
                ssh_hardening.configure_idle_shell({'idle_minutes': 60})
                command = """source "$1"
printf '%s\\n' "${TMOUT-unset}"
bash --noprofile --norc -c 'printf "%s\\n" "${TMOUT-unset}"'
"""
                environment = dict(os.environ, SSH_CONNECTION='127.0.0.1 12345 127.0.0.1 22')
                environment.pop('TMOUT', None)
                completed = subprocess.run(['bash', '--noprofile', '--norc', '-ic', command, '_', str(profile)],
                                           env=environment, capture_output=True, text=True, timeout=10, check=True)
                self.assertEqual(completed.stdout.splitlines(), ['3600', 'unset'])
                completed = subprocess.run(['bash', '--noprofile', '--norc', '-c', command, '_', str(profile)],
                                           env=environment, capture_output=True, text=True, timeout=10, check=True)
                self.assertEqual(completed.stdout.splitlines(), ['unset', 'unset'])
                environment.pop('SSH_CONNECTION')
                completed = subprocess.run(['bash', '--noprofile', '--norc', '-ic', command, '_', str(profile)],
                                           env=environment, capture_output=True, text=True, timeout=10, check=True)
                self.assertEqual(completed.stdout.splitlines(), ['unset', 'unset'])
                ssh_hardening.configure_idle_shell({'idle_minutes': 0})
                self.assertFalse(profile.exists())
                profile.write_text('# Other administrator configuration\n')
                with self.assertRaisesRegex(RuntimeError, 'preserved'):
                    ssh_hardening.configure_idle_shell({'idle_minutes': 0})
                self.assertEqual(profile.read_text(), '# Other administrator configuration\n')

    def test_real_idle_shell_logs_out_after_foreground_command_finishes(self):
        with tempfile.TemporaryDirectory() as directory:
            profile = Path(directory) / 'idle.sh'
            # Same generator as the 3600-second policy, with a short timer for the real Bash check.
            profile.write_text(ssh_hardening.idle_shell_profile(1))
            master, slave = os.openpty()
            environment = dict(os.environ, SSH_CONNECTION='127.0.0.1 12345 127.0.0.1 22', LC_ALL='C')
            process = subprocess.Popen(['bash', '--noprofile', '--rcfile', str(profile), '-i'],
                                       stdin=slave, stdout=slave, stderr=slave, env=environment)
            os.close(slave)
            try:
                os.write(master, b"sleep 2\nprintf 'FOREGROUND-DONE\\n'\n")
                process.wait(timeout=8)
                output = b''
                while True:
                    try:
                        chunk = os.read(master, 4096)
                    except OSError:
                        break
                    if not chunk:
                        break
                    output += chunk
                self.assertIn(b'\r\nFOREGROUND-DONE\r\n', output)
                self.assertIn(b'timed out waiting for input', output)
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait(timeout=5)
                os.close(master)


class ListenTests(unittest.TestCase):
    """SSH must keep answering over IPv4 and IPv6; a failed change is undone."""

    def test_socket_configuration_lists_ipv4_and_ipv6_for_every_port(self):
        lines = ssh_hardening.socket_listen_lines([22, 2222]).splitlines()
        for port in (22, 2222):
            self.assertIn('ListenStream=0.0.0.0:' + str(port), lines, 'IPv4 clients would be locked out')
            self.assertIn('ListenStream=[::]:' + str(port), lines)
        self.assertNotIn('ListenStream=22', lines, 'A bare port is IPv6-only with Ubuntu\'s BindIPv6Only')

    def test_failed_change_restores_the_previous_files(self):
        with tempfile.TemporaryDirectory() as temporary:
            port_file = Path(temporary) / 'port.conf'
            socket_file = Path(temporary) / 'socket.conf'
            port_file.write_text(ssh_hardening.MARKER + 'Port 22\n')
            with patch.object(ssh_hardening, 'SSHD_PORT_DROP_IN', port_file), \
                    patch.object(ssh_hardening, 'SOCKET_DROP_IN', socket_file), \
                    patch.object(ssh_hardening, 'socket_activated', lambda: True), \
                    patch.object(ssh_hardening, 'run'), \
                    patch.object(ssh_hardening.sshd, 'sshd'), \
                    patch.object(ssh_hardening.sshd, 'reload'), \
                    patch.object(ssh_hardening, 'current_ssh_ports', lambda: [2222]), \
                    patch.object(ssh_hardening.sshd, 'answers_on', lambda port: False):
                with self.assertRaisesRegex(RuntimeError, 'does not answer'):
                    ssh_hardening.listen_on([2222])
            self.assertEqual(port_file.read_text(), ssh_hardening.MARKER + 'Port 22\n')
            self.assertFalse(socket_file.exists(), 'The new socket file must be removed again')


class RemoteDatabaseTests(unittest.TestCase):
    """Sharing a database with another machine stays switched off until it has been tested."""

    def test_wizard_does_not_offer_remote_databases(self):
        self.assertFalse(host_plan.REMOTE_DATABASE_ENABLED)
        self.assertNotIn('owner', host_plan.DATABASE_CHOICES)
        self.assertNotIn('existing', host_plan.DATABASE_CHOICES)

    def test_plan_with_a_remote_database_is_refused(self):
        for database in ({'mode': 'existing'}, {'mode': 'owner'}, {'mode': 'new', 'publish_port': 3306}):
            plan = {'instances': [{'name': 'main-us', 'port': 28960, 'database': database}]}
            with self.subTest(database=database), self.assertRaisesRegex(ValueError, 'switched off'):
                host_plan.validate_plan(plan)


class ConfigureTests(unittest.TestCase):
    settings = {'name': 'map-test', 'hostname': 'OpenCJ map-test', 'port': 28962, 'address': '', 'slots': 32,
                'public': False, 'map': 'mp_killhouse', 'downloads': {'mode': 'in-game'}, 'discord': {'enabled': False},
                'join_password': 'abc123', 'rcon_password': 'rconpass1',
                # A server sharing another database: no backup/pruning questions, no website.
                'database': {'mode': 'existing'}}

    def collect(self, answers):
        replies = iter(answers)
        with patch('builtins.input', lambda label: next(replies)), patch('builtins.print'), \
                patch.object(manage.getpass, 'getpass', lambda label: next(replies)), \
                patch.object(manage, 'collect_auth_token', return_value=''):
            return manage.collect_changes(dict(self.settings), other_ports={28960, 28961})

    def test_keeping_every_default_changes_nothing(self):
        # name, port, address, slots, public, map, downloads?, Discord?, join password, rcon password,
        # on demand
        self.assertEqual(self.collect([''] * 11), self.settings)

    def test_managed_defaults_keep_key_and_password_change_rotates_it(self):
        self.settings = {**self.settings, 'bind_ip': '127.0.0.1', 'browser_host': '127.0.0.1',
                         'downloads': {'mode': 'managed', 'port': 8081, 'key': '0' * 64,
                                       'base_url': 'http://127.0.0.1:8081'}}
        self.assertEqual(self.collect([''] * 10), self.settings)
        # The obsolete download-mode question is absent for managed installations.
        changed = self.collect(['', '', '', '', '', '', '', 'UpdatedJoinPassword', '', ''])
        self.assertNotEqual(changed['downloads']['key'], self.settings['downloads']['key'])
        self.assertEqual(self.settings['downloads']['key'], '0' * 64, 'Saved settings were mutated in memory')
        self.assertEqual(changed['join_password'], 'UpdatedJoinPassword')
        changed = self.collect(['', '8081', '28963'] + [''] * 8)
        self.assertEqual(changed['port'], 28963, 'The HTTP port was not rejected and re-prompted')


    def test_port_of_another_server_is_refused_and_asked_again(self):
        changed = self.collect(['', '28960', '28963', '', '', '', '', '', '', '', '', ''])
        self.assertEqual(changed['port'], 28963)

    def test_address_can_be_set_and_cleared(self):
        changed = self.collect(['', '', 'test.opencj.org', '', '', '', '', '', '', '', ''])
        self.assertEqual(changed['address'], 'test.opencj.org')
        self.settings = {**self.settings, 'address': 'test.opencj.org'}
        self.assertEqual(self.collect(['', '', 'none', '', '', '', '', '', '', '', ''])['address'], '')

    def test_going_public_removes_the_join_password(self):
        # A public server has no join password, so that question is skipped.
        changed = self.collect(['', '', '', '', 'yes', '', 'no', 'no', '', ''])
        self.assertTrue(changed['public'])
        self.assertEqual(changed['join_password'], '')

    def test_passwords_can_be_typed_regenerated_or_kept(self):
        changed = self.collect(['', '', '', '', '', '', 'no', 'no', 'short', 'MyJoinPass', 'new', ''])
        self.assertEqual(changed['join_password'], 'MyJoinPass', 'A too-short password must be asked again')
        self.assertNotEqual(changed['rcon_password'], 'rconpass1')
        self.assertGreaterEqual(len(changed['rcon_password']), 16)

    def test_rcon_password_fits_the_client_login_limit(self):
        self.settings = {**self.settings, 'rcon_password': 'f' * 48}
        answers = ['', '', '', '', '', '', 'no', 'no', '', 'keep', 'x' * 29, 'y' * 28, '']
        changed = self.collect(answers)
        self.assertEqual(changed['rcon_password'], 'y' * 28,
                         'A kept or typed password longer than 28 characters must be asked again')
        self.settings = {**self.settings, 'rcon_password': 'f' * 48}
        changed = self.collect(['', '', '', '', '', '', 'no', 'no', '', 'new', ''])
        self.assertLessEqual(len(changed['rcon_password']), 28)

    def test_on_demand_can_be_switched_unless_others_need_the_server(self):
        changed = self.collect([''] * 10 + ['yes'])
        self.assertTrue(changed['on_demand'])
        replies = iter([''] * 10)
        with patch('builtins.input', lambda label: next(replies)), patch('builtins.print'), \
                patch.object(manage.getpass, 'getpass', lambda label: next(replies)):
            changed = manage.collect_changes(dict(self.settings), other_ports=set(), can_be_on_demand=False)
        self.assertNotIn('on_demand', changed, 'The question is skipped when the server must always run')


if __name__ == '__main__':
    unittest.main()


class SameReleaseRebuildTests(unittest.TestCase):
    """`opencj.sh upgrade` rebuilds a newer commit of the installed release without a version bump."""

    def run_upgrade(self, installations, checkout_revision):
        """Run upgrade_host over fixture records; return the names rebuilt and the revision passed."""
        upgraded = []
        activated = []

        class FakeMaintenance:
            def __init__(self, owner, purpose, *, assume_yes=False):
                self.owner = owner

            def __enter__(self):
                return self

            def __exit__(self, *exc):
                return False

            def resume(self, start):
                activated.append(self.owner.name)

        with tempfile.TemporaryDirectory() as directory:
            host = Path(directory)
            for name in installations:
                (host / name).mkdir()
                (host / name / 'installation.json').write_text('{}')
            records = {}
            for name, settings in installations.items():
                record = dict(settings)
                owner = record.get('database', {}).get('owner_instance')
                if owner:
                    # Records name their database owner by its installation directory.
                    record['database'] = {'owner_instance': str(host / owner)}
                records[host / name] = record
            with patch.object(manage, 'host_plan', return_value={'completed': list(installations)}), \
                    patch.object(manage.install, 'load_installation',
                                 side_effect=lambda instance, **options: records[instance]), \
                    patch.object(manage.install, 'checkout_revision', return_value=checkout_revision), \
                    patch.object(manage, 'DatabaseMaintenance', FakeMaintenance), \
                    patch.object(manage, 'upgrade_instance',
                                 lambda instance, settings, *, source_revision=None:
                                 upgraded.append((instance.name, source_revision))), \
                    patch.object(manage.install, 'save_installation'), \
                    patch.object(manage.maintenance, 'configure_instance_jobs'), \
                    patch.object(manage.maintenance, 'install_command_link'), \
                    patch('builtins.print'):
                manage.upgrade_host(host)
        return upgraded, activated

    def record(self, revision, release=manage.RELEASE, **extra):
        return {'release': release, 'source_revision': revision, 'database': {}, **extra}

    def test_a_server_on_the_checkout_commit_is_left_alone(self):
        upgraded, activated = self.run_upgrade({'main-de': self.record('a' * 40)}, 'a' * 40)
        self.assertEqual(upgraded, [])
        self.assertEqual(activated, [], 'An up-to-date server must not be stopped')

    def test_a_newer_commit_of_the_same_release_is_rebuilt(self):
        upgraded, activated = self.run_upgrade({'main-de': self.record('a' * 40)}, 'b' * 40)
        self.assertEqual(upgraded, [('main-de', 'b' * 40)])
        self.assertEqual(activated, ['main-de'])

    def test_a_different_release_and_an_unfinished_upgrade_still_upgrade(self):
        installations = {'main-de': self.record('b' * 40, release='beta-0.0.9'),
                         'map-test': self.record('b' * 40, upgrade={'stage': 'built'})}
        upgraded, activated = self.run_upgrade(installations, 'b' * 40)
        self.assertEqual(sorted(name for name, revision in upgraded), ['main-de', 'map-test'])

    def test_only_out_of_date_members_of_a_database_group_are_rebuilt(self):
        installations = {'main-de': self.record('b' * 40),
                         'acceptance': self.record('a' * 40, database={'owner_instance': 'main-de'})}
        upgraded, activated = self.run_upgrade(installations, 'b' * 40)
        self.assertEqual([name for name, revision in upgraded], ['acceptance'])
        self.assertEqual(activated, ['main-de'], 'The group resumes once, through its owner')

    def test_needs_upgrade_treats_a_missing_revision_as_out_of_date(self):
        self.assertTrue(manage.member_needs_upgrade({'release': manage.RELEASE}, 'b' * 40))
        self.assertFalse(manage.member_needs_upgrade(self.record('b' * 40), 'b' * 40))
